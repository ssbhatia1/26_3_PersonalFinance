import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../../core/services/crypto_utils.dart';
import '../models/user.dart';
import '../models/user_session.dart';
import '../session_token_storage.dart';

class AuthRepository {
  final AppDatabase _db;
  final SessionTokenStorage _sessionTokenStorage;
  static const String _legacyPrefSessionKey = 'app_session_token';
  static const String _sessionTokenMigrationKey = 'session_tokens_hashed_v1';
  static const _uuid = Uuid();
  final int _passwordHashIterations;

  AuthRepository(
    this._db, {
    required this._sessionTokenStorage,
    this._passwordHashIterations = CryptoUtils.passwordHashIterations,
  });

  Future<Database> get _database => _db.database;

  /// Restores a session from secure storage and SQLite, migrating legacy preferences once.
  Future<User?> restoreSession() async {
    await _db.ensureTablesAndDemoUser();
    final db = await _database;
    await _ensureSessionTokensAreHashed(db);
    final token = await _sessionTokenStorage.read();
    if (token == null || token.isEmpty) return null;

    final user = await _restoreHashedSession(
      db,
      CryptoUtils.hashSessionToken(token),
    );
    if (user != null) return user;
    await _sessionTokenStorage.delete();
    return null;
  }

  Future<void> _ensureSessionTokensAreHashed(Database db) async {
    final migration = await db.query(
      DatabaseTables.settings,
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [_sessionTokenMigrationKey],
      limit: 1,
    );
    if (migration.isNotEmpty && migration.first['value'] == 'true') {
      await _clearLegacySessionPreference();
      return;
    }

    final storedToken = await _sessionTokenStorage.read();
    final prefs = await SharedPreferences.getInstance();
    final legacyToken = prefs.getString(_legacyPrefSessionKey);
    if ((storedToken == null || storedToken.isEmpty) &&
        legacyToken != null &&
        legacyToken.isNotEmpty) {
      final legacyRows = await db.query(
        DatabaseTables.userSessions,
        where: 'token = ?',
        whereArgs: [legacyToken],
        limit: 1,
      );
      if (legacyRows.isNotEmpty) {
        final legacySession = UserSession.fromMap(legacyRows.first);
        final userRows = await db.query(
          DatabaseTables.users,
          where: 'id = ?',
          whereArgs: [legacySession.userId],
          limit: 1,
        );
        if (!legacySession.isExpired && userRows.isNotEmpty) {
          await _sessionTokenStorage.write(legacyToken);
        }
      }
    }

    await db.transaction((txn) async {
      final sessions = await txn.query(
        DatabaseTables.userSessions,
        columns: ['token'],
      );
      for (final session in sessions) {
        final token = session['token'] as String;
        await txn.update(
          DatabaseTables.userSessions,
          {'token': CryptoUtils.hashSessionToken(token)},
          where: 'token = ?',
          whereArgs: [token],
        );
      }
      await txn.insert(DatabaseTables.settings, {
        'key': _sessionTokenMigrationKey,
        'value': 'true',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
    await prefs.remove(_legacyPrefSessionKey);
  }

  Future<User?> _restoreHashedSession(Database db, String tokenHash) async {
    final sessionRows = await db.query(
      DatabaseTables.userSessions,
      where: 'token = ?',
      whereArgs: [tokenHash],
      limit: 1,
    );
    if (sessionRows.isEmpty) return null;

    final session = UserSession.fromMap(sessionRows.first);
    if (session.isExpired) {
      await db.delete(
        DatabaseTables.userSessions,
        where: 'token = ?',
        whereArgs: [tokenHash],
      );
      return null;
    }
    return _loadSessionUser(db, session.userId, tokenHash);
  }

  Future<User?> _loadSessionUser(
    Database db,
    String userId,
    String storedToken,
  ) async {
    final userRows = await db.query(
      DatabaseTables.users,
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (userRows.isEmpty) {
      await db.delete(
        DatabaseTables.userSessions,
        where: 'token = ?',
        whereArgs: [storedToken],
      );
      return null;
    }
    return User.fromMap(userRows.first);
  }

  Future<void> _clearLegacySessionPreference() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_legacyPrefSessionKey);
  }

  /// Authenticates user with username/email and password
  Future<User> login({
    required String usernameOrEmail,
    required String password,
  }) async {
    final cleanInput = usernameOrEmail.trim().toLowerCase();
    if (cleanInput.isEmpty) {
      throw Exception('Please enter your email or username.');
    }
    if (password.isEmpty) {
      throw Exception('Please enter your password.');
    }

    // Ensure users and session tables and demo seed user are present
    await _db.ensureTablesAndDemoUser();

    final db = await _database;
    await _ensureSessionTokensAreHashed(db);
    final rows = await db.query(
      DatabaseTables.users,
      where: 'LOWER(email) = ? OR LOWER(username) = ?',
      whereArgs: [cleanInput, cleanInput],
      limit: 1,
    );

    if (rows.isEmpty) {
      throw Exception(
        'Account not found. Please check your username and password or sign up.',
      );
    }

    final user = User.fromMap(rows.first);
    final isValid = await CryptoUtils.verifyPassword(
      password,
      user.salt,
      user.passwordHash,
    );
    if (!isValid) {
      throw Exception('Incorrect password. Please try again.');
    }

    var authenticatedUser = user;
    if (!user.passwordHash.startsWith('pbkdf2_sha256\$')) {
      final salt = CryptoUtils.generateSalt();
      final passwordHash = await CryptoUtils.hashPassword(
        password,
        salt,
        iterations: _passwordHashIterations,
      );
      final updatedAt = DateTime.now();
      await db.update(
        DatabaseTables.users,
        {
          'password_hash': passwordHash,
          'salt': salt,
          'updated_at': updatedAt.toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [user.id],
      );
      authenticatedUser = user.copyWith(
        passwordHash: passwordHash,
        salt: salt,
        updatedAt: updatedAt,
      );
    }

    // Generate secure session token (30 days validity)
    final token = CryptoUtils.generateSessionToken();
    final now = DateTime.now();
    final expiresAt = now.add(const Duration(days: 30));

    final session = UserSession(
      token: token,
      userId: user.id,
      createdAt: now,
      expiresAt: expiresAt,
    );

    await db.insert(
      DatabaseTables.userSessions,
      session.copyWithToken(CryptoUtils.hashSessionToken(token)).toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _sessionTokenStorage.write(token);
    await _clearLegacySessionPreference();

    return authenticatedUser;
  }

  /// Registers a new user account
  Future<User> register({
    required String email,
    required String username,
    required String password,
    required String fullName,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanUsername = username.trim().toLowerCase();
    final cleanName = fullName.trim();

    if (cleanEmail.isEmpty ||
        !cleanEmail.contains('@') ||
        !cleanEmail.contains('.')) {
      throw Exception('Please enter a valid email address.');
    }
    if (cleanUsername.isEmpty || cleanUsername.length < 3) {
      throw Exception('Username must be at least 3 characters.');
    }
    if (password.length < 6) {
      throw Exception('Password must be at least 6 characters long.');
    }
    if (cleanName.isEmpty) {
      throw Exception('Please enter your full name.');
    }

    await _db.ensureTablesAndDemoUser();
    final db = await _database;
    await _ensureSessionTokensAreHashed(db);

    // Check duplicate email
    final emailExists = await db.query(
      DatabaseTables.users,
      where: 'LOWER(email) = ?',
      whereArgs: [cleanEmail],
      limit: 1,
    );
    if (emailExists.isNotEmpty) {
      throw Exception('An account with this email address already exists.');
    }

    // Check duplicate username
    final usernameExists = await db.query(
      DatabaseTables.users,
      where: 'LOWER(username) = ?',
      whereArgs: [cleanUsername],
      limit: 1,
    );
    if (usernameExists.isNotEmpty) {
      throw Exception('This username is already taken. Please choose another.');
    }

    final salt = CryptoUtils.generateSalt();
    final passwordHash = await CryptoUtils.hashPassword(
      password,
      salt,
      iterations: _passwordHashIterations,
    );
    final now = DateTime.now();

    final newUser = User(
      id: _uuid.v4(),
      email: cleanEmail,
      username: cleanUsername,
      fullName: cleanName,
      passwordHash: passwordHash,
      salt: salt,
      createdAt: now,
      updatedAt: now,
    );

    // Automatically create a local session
    final token = CryptoUtils.generateSessionToken();
    final expiresAt = now.add(const Duration(days: 30));
    final session = UserSession(
      token: token,
      userId: newUser.id,
      createdAt: now,
      expiresAt: expiresAt,
    );
    await db.transaction((txn) async {
      await txn.insert(DatabaseTables.users, newUser.toMap());
      await txn.insert(
        DatabaseTables.userSessions,
        session.copyWithToken(CryptoUtils.hashSessionToken(token)).toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    await _sessionTokenStorage.write(token);
    await _clearLegacySessionPreference();

    return newUser;
  }

  /// Generates a 6-digit password reset token valid for 15 minutes
  Future<String> requestPasswordReset(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty) {
      throw Exception('Please enter your email address.');
    }

    await _db.ensureTablesAndDemoUser();
    final db = await _database;
    final rows = await db.query(
      DatabaseTables.users,
      where: 'LOWER(email) = ?',
      whereArgs: [cleanEmail],
      limit: 1,
    );

    if (rows.isEmpty) {
      throw Exception('No account associated with this email address.');
    }

    final resetToken = CryptoUtils.generateResetToken();
    final expiry = DateTime.now().add(const Duration(minutes: 15));

    await db.update(
      DatabaseTables.users,
      {
        'reset_token': resetToken,
        'reset_token_expiry': expiry.toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'LOWER(email) = ?',
      whereArgs: [cleanEmail],
    );

    return resetToken;
  }

  /// Verifies token and updates password
  Future<void> resetPassword({
    required String email,
    required String token,
    required String newPassword,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanToken = token.trim();

    if (newPassword.length < 12 || newPassword.length > 128) {
      throw Exception('New password must be 12 to 128 characters long.');
    }

    final db = await _database;
    final rows = await db.query(
      DatabaseTables.users,
      where: 'LOWER(email) = ?',
      whereArgs: [cleanEmail],
      limit: 1,
    );

    if (rows.isEmpty) {
      throw Exception('Account not found.');
    }

    final user = User.fromMap(rows.first);
    if (user.resetToken == null || user.resetToken != cleanToken) {
      throw Exception('Invalid verification code. Please check and try again.');
    }

    if (user.resetTokenExpiry == null ||
        DateTime.now().isAfter(user.resetTokenExpiry!)) {
      throw Exception(
        'Verification code has expired. Please request a new one.',
      );
    }

    // Update password with fresh salt
    final newSalt = CryptoUtils.generateSalt();
    final newHash = await CryptoUtils.hashPassword(
      newPassword,
      newSalt,
      iterations: _passwordHashIterations,
    );

    await db.update(
      DatabaseTables.users,
      {
        'password_hash': newHash,
        'salt': newSalt,
        'reset_token': null,
        'reset_token_expiry': null,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [user.id],
    );
  }

  /// Logs out user by clearing session
  Future<void> logout() async {
    final db = await _database;
    await _ensureSessionTokensAreHashed(db);
    final token = await _sessionTokenStorage.read();
    if (token != null) {
      await db.delete(
        DatabaseTables.userSessions,
        where: 'token = ?',
        whereArgs: [CryptoUtils.hashSessionToken(token)],
      );
    } else {
      final prefs = await SharedPreferences.getInstance();
      final legacyToken = prefs.getString(_legacyPrefSessionKey);
      if (legacyToken != null) {
        await db.delete(
          DatabaseTables.userSessions,
          where: 'token = ?',
          whereArgs: [legacyToken],
        );
      }
    }
    await _sessionTokenStorage.delete();
    await _clearLegacySessionPreference();
  }

  /// Tokenizes sensitive data and records surrogate token in database
  Future<Map<String, String>> tokenizeSensitiveData({
    required String userId,
    required String sensitiveRawString,
  }) async {
    final result = CryptoUtils.tokenizeSensitiveReference(sensitiveRawString);
    final db = await _database;
    final tokenId = _uuid.v4();

    await db.insert(DatabaseTables.sensitiveTokens, {
      'token_id': tokenId,
      'user_id': userId,
      'masked_value': result['maskedDisplay']!,
      'tokenized_surrogate': result['surrogateToken']!,
      'created_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    return result;
  }

  /// Updates user profile details (full name, email, username)
  Future<User> updateProfile({
    required String userId,
    required String fullName,
    required String email,
    required String username,
  }) async {
    final cleanName = fullName.trim();
    final cleanEmail = email.trim().toLowerCase();
    final cleanUsername = username.trim().toLowerCase();

    if (cleanName.isEmpty || cleanName.length > 200) {
      throw Exception('Full name must be 1 to 200 characters.');
    }
    if (cleanEmail.length > 320 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(cleanEmail)) {
      throw Exception('Please enter a valid email address.');
    }
    if (!RegExp(r'^[a-z0-9_.-]{3,64}$').hasMatch(cleanUsername)) {
      throw Exception(
        'Username must be 3 to 64 letters, numbers, dots, underscores, or hyphens.',
      );
    }

    final db = await _database;

    // Verify user exists
    final currentRows = await db.query(
      DatabaseTables.users,
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (currentRows.isEmpty) {
      throw Exception('User account not found.');
    }

    final currentUser = User.fromMap(currentRows.first);

    // Check email uniqueness if email changed
    if (cleanEmail != currentUser.email.toLowerCase()) {
      final duplicateEmail = await db.query(
        DatabaseTables.users,
        where: 'LOWER(email) = ? AND id != ?',
        whereArgs: [cleanEmail, userId],
        limit: 1,
      );
      if (duplicateEmail.isNotEmpty) {
        throw Exception('An account with this email address already exists.');
      }
    }

    // Check username uniqueness if username changed
    if (cleanUsername != currentUser.username.toLowerCase()) {
      final duplicateUsername = await db.query(
        DatabaseTables.users,
        where: 'LOWER(username) = ? AND id != ?',
        whereArgs: [cleanUsername, userId],
        limit: 1,
      );
      if (duplicateUsername.isNotEmpty) {
        throw Exception(
          'This username is already taken. Please choose another.',
        );
      }
    }

    final now = DateTime.now();
    await db.update(
      DatabaseTables.users,
      {
        'full_name': cleanName,
        'email': cleanEmail,
        'username': cleanUsername,
        'updated_at': now.toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [userId],
    );

    return currentUser.copyWith(
      fullName: cleanName,
      email: cleanEmail,
      username: cleanUsername,
      updatedAt: now,
    );
  }

  /// Changes user password with current password verification
  Future<bool> verifyCurrentPassword({
    required String userId,
    required String password,
  }) async {
    final db = await _database;
    final rows = await db.query(
      DatabaseTables.users,
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (rows.isEmpty) return false;
    final user = User.fromMap(rows.first);
    return CryptoUtils.verifyPassword(password, user.salt, user.passwordHash);
  }

  Future<User> changePassword({
    required String userId,
    required String currentPassword,
    required String newPassword,
  }) async {
    if (currentPassword.isEmpty) {
      throw Exception('Please enter your current password.');
    }
    if (newPassword.length < 6) {
      throw Exception('New password must be at least 6 characters long.');
    }

    final db = await _database;
    final rows = await db.query(
      DatabaseTables.users,
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );

    if (rows.isEmpty) {
      throw Exception('User account not found.');
    }

    final user = User.fromMap(rows.first);
    final isCurrentValid = await CryptoUtils.verifyPassword(
      currentPassword,
      user.salt,
      user.passwordHash,
    );
    if (!isCurrentValid) {
      throw Exception('Current password is incorrect. Please try again.');
    }

    return _storeNewPassword(db, user, newPassword);
  }

  /// Stores a password only after a linked backend accepted the password change.
  /// The backend has already verified the current password, so a local hash
  /// that is stale from another device must not veto the confirmed change.
  Future<User> storePasswordAfterBackendConfirmation({
    required String userId,
    required String newPassword,
  }) async {
    if (newPassword.length < 12 || newPassword.length > 128) {
      throw Exception('New password must be 12 to 128 characters long.');
    }
    final db = await _database;
    final rows = await db.query(
      DatabaseTables.users,
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (rows.isEmpty) throw Exception('User account not found.');
    return _storeNewPassword(db, User.fromMap(rows.first), newPassword);
  }

  Future<User> _storeNewPassword(
    Database db,
    User user,
    String newPassword,
  ) async {
    final newSalt = CryptoUtils.generateSalt();
    final newHash = await CryptoUtils.hashPassword(
      newPassword,
      newSalt,
      iterations: _passwordHashIterations,
    );
    final now = DateTime.now();
    await db.update(
      DatabaseTables.users,
      {
        'password_hash': newHash,
        'salt': newSalt,
        'updated_at': now.toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [user.id],
    );
    return user.copyWith(passwordHash: newHash, salt: newSalt, updatedAt: now);
  }
}
