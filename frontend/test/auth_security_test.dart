import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/core/services/crypto_utils.dart';
import 'package:personal_finance/features/accounts/data/models/account.dart';
import 'package:personal_finance/features/accounts/data/repositories/account_repository.dart';
import 'package:personal_finance/features/authentication/data/repositories/auth_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/memory_session_token_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase testDbManager;
  late AuthRepository authRepo;
  late MemorySessionTokenStorage sessionTokenStorage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    testDbManager = AppDatabase.inMemory();
    sessionTokenStorage = MemorySessionTokenStorage();
    authRepo = AuthRepository(
      testDbManager,
      sessionTokenStorage: sessionTokenStorage,
      passwordHashIterations: 10000,
    );
  });

  tearDown(() async {
    await testDbManager.close();
  });

  group('CryptoUtils Security & Tokenization', () {
    test('generateSalt returns cryptographically unique random salts', () {
      final salt1 = CryptoUtils.generateSalt();
      final salt2 = CryptoUtils.generateSalt();

      expect(salt1.isNotEmpty, isTrue);
      expect(salt2.isNotEmpty, isTrue);
      expect(salt1, isNot(equals(salt2)));
    });

    test('hashPassword produces a versioned PBKDF2 hash', () async {
      const password = 'Secur3Password!2026';
      const salt = 'random_salt_12345';

      final hash1 = await CryptoUtils.hashPassword(
        password,
        salt,
        iterations: 10000,
      );
      final hash2 = await CryptoUtils.hashPassword(
        password,
        salt,
        iterations: 10000,
      );

      expect(hash1, equals(hash2));
      expect(hash1, startsWith('pbkdf2_sha256\$10000\$'));
      expect(hash1.split(r'$').last.length, equals(64));
    });

    test(
      'verifyPassword confirms valid credentials and rejects incorrect ones',
      () async {
        const password = 'MySuperSecretPassword';
        final salt = CryptoUtils.generateSalt();
        final hash = await CryptoUtils.hashPassword(
          password,
          salt,
          iterations: 10000,
        );

        expect(await CryptoUtils.verifyPassword(password, salt, hash), isTrue);
        expect(
          await CryptoUtils.verifyPassword('WrongPassword', salt, hash),
          isFalse,
        );
      },
    );

    test(
      'verifyPassword accepts legacy hashes for login-time upgrade',
      () async {
        const password = 'LegacyPassword123';
        const salt = 'old-salt';
        const legacyHash =
            '80caf85353db05104415990fba2b9c7fbea892ab22518d1c0cddd63742b8d711';

        expect(
          await CryptoUtils.verifyPassword(password, salt, legacyHash),
          isTrue,
        );
      },
    );

    test('generateSessionToken produces 256-bit hexadecimal string', () {
      final token = CryptoUtils.generateSessionToken();
      expect(token.length, equals(64));
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(token), isTrue);
    });

    test('generateResetToken generates 6-digit numeric string', () {
      final code = CryptoUtils.generateResetToken();
      expect(code.length, equals(64 < 6 ? 64 : 6));
      expect(int.tryParse(code), isNotNull);
      expect(int.parse(code), inInclusiveRange(100000, 999999));
    });

    test('tokenizeSensitiveReference masks and generates surrogate token', () {
      const rawCard = '4111 2222 3333 9876';
      final tokenResult = CryptoUtils.tokenizeSensitiveReference(rawCard);

      expect(tokenResult['maskedDisplay'], equals('•••• 9876'));
      expect(tokenResult['surrogateToken']!.startsWith('tok_'), isTrue);
    });
  });

  group('AuthRepository Registration & Authentication', () {
    test('register successfully creates a new user and session', () async {
      final user = await authRepo.register(
        email: 'alice@example.com',
        username: 'alice_invest',
        password: 'Password123!',
        fullName: 'Alice Smith',
      );

      expect(user.id.isNotEmpty, isTrue);
      expect(user.email, equals('alice@example.com'));
      expect(user.username, equals('alice_invest'));
      expect(user.fullName, equals('Alice Smith'));

      // Verify password stored is hashed, not plain text
      expect(user.passwordHash, isNot(contains('Password123!')));
      expect(
        await CryptoUtils.verifyPassword(
          'Password123!',
          user.salt,
          user.passwordHash,
        ),
        isTrue,
      );
    });

    test(
      'profile update persists locally and password change verifies current password',
      () async {
        final user = await authRepo.register(
          email: 'profile-local@example.com',
          username: 'profile_local',
          password: 'local-password-123',
          fullName: 'Local Profile',
        );
        final updated = await authRepo.updateProfile(
          userId: user.id,
          fullName: 'Updated Local Profile',
          email: 'updated-local@example.com',
          username: 'updated_local',
        );
        expect(updated.fullName, 'Updated Local Profile');
        expect(updated.email, 'updated-local@example.com');
        expect(updated.username, 'updated_local');
        expect(
          await authRepo.verifyCurrentPassword(
            userId: user.id,
            password: 'local-password-123',
          ),
          isTrue,
        );
        expect(
          await authRepo.verifyCurrentPassword(
            userId: user.id,
            password: 'wrong-password-123',
          ),
          isFalse,
        );
        final changed = await authRepo.changePassword(
          userId: user.id,
          currentPassword: 'local-password-123',
          newPassword: 'updated-local-password-456',
        );
        expect(
          await authRepo.verifyCurrentPassword(
            userId: user.id,
            password: 'updated-local-password-456',
          ),
          isTrue,
        );
        expect(changed.passwordHash, isNot('updated-local-password-456'));
      },
    );

    test(
      'backend-confirmed password change replaces a stale local password hash',
      () async {
        final user = await authRepo.register(
          email: 'stale-password@example.com',
          username: 'stale_password',
          password: 'old-local-password-123',
          fullName: 'Stale Password',
        );

        final updated = await authRepo.storePasswordAfterBackendConfirmation(
          userId: user.id,
          newPassword: 'new-backend-password-456',
        );

        expect(
          await authRepo.verifyCurrentPassword(
            userId: user.id,
            password: 'old-local-password-123',
          ),
          isFalse,
        );
        expect(
          await authRepo.verifyCurrentPassword(
            userId: user.id,
            password: 'new-backend-password-456',
          ),
          isTrue,
        );
        expect(updated.passwordHash, isNot('new-backend-password-456'));
      },
    );

    test(
      'local-only password change still rejects an incorrect current password',
      () async {
        final user = await authRepo.register(
          email: 'local-password@example.com',
          username: 'local_password',
          password: 'local-current-password-123',
          fullName: 'Local Password',
        );

        await expectLater(
          authRepo.changePassword(
            userId: user.id,
            currentPassword: 'stale-or-wrong-password',
            newPassword: 'local-new-password-456',
          ),
          throwsA(isA<Exception>()),
        );
        expect(
          await authRepo.verifyCurrentPassword(
            userId: user.id,
            password: 'local-current-password-123',
          ),
          isTrue,
        );
      },
    );

    test('register rejects duplicate email address', () async {
      await authRepo.register(
        email: 'bob@example.com',
        username: 'bob1',
        password: 'Password123!',
        fullName: 'Bob Brown',
      );

      expect(
        () => authRepo.register(
          email: 'bob@example.com',
          username: 'bob2',
          password: 'Password456!',
          fullName: 'Bob Brown Junior',
        ),
        throwsA(predicate((e) => e.toString().contains('already exists'))),
      );
    });

    test('register rejects duplicate username', () async {
      await authRepo.register(
        email: 'charlie1@example.com',
        username: 'charlie',
        password: 'Password123!',
        fullName: 'Charlie One',
      );

      expect(
        () => authRepo.register(
          email: 'charlie2@example.com',
          username: 'charlie',
          password: 'Password456!',
          fullName: 'Charlie Two',
        ),
        throwsA(predicate((e) => e.toString().contains('already taken'))),
      );
    });

    test('login succeeds with email or username', () async {
      await authRepo.register(
        email: 'dan@example.com',
        username: 'dan_trader',
        password: 'TradePassword!2026',
        fullName: 'Dan Trader',
      );

      // Login using email
      final userByEmail = await authRepo.login(
        usernameOrEmail: 'dan@example.com',
        password: 'TradePassword!2026',
      );
      expect(userByEmail.id.isNotEmpty, isTrue);

      // Login using username
      final userByUsername = await authRepo.login(
        usernameOrEmail: 'dan_trader',
        password: 'TradePassword!2026',
      );
      expect(userByUsername.id, equals(userByEmail.id));
      expect(userByEmail.passwordHash, startsWith('pbkdf2_sha256\$'));
    });

    test(
      'login upgrades a legacy password hash without changing credentials',
      () async {
        await authRepo.register(
          email: 'legacy-password@example.com',
          username: 'legacy_password',
          password: 'LegacyPassword123',
          fullName: 'Legacy Password',
        );
        final db = await testDbManager.database;
        const legacySalt = 'old-salt';
        await db.update(
          DatabaseTables.users,
          {
            'salt': legacySalt,
            'password_hash':
                '80caf85353db05104415990fba2b9c7fbea892ab22518d1c0cddd63742b8d711',
          },
          where: 'email = ?',
          whereArgs: ['legacy-password@example.com'],
        );

        final user = await authRepo.login(
          usernameOrEmail: 'legacy-password@example.com',
          password: 'LegacyPassword123',
        );

        expect(user.passwordHash, startsWith('pbkdf2_sha256\$'));
        expect(
          await CryptoUtils.verifyPassword(
            'LegacyPassword123',
            user.salt,
            user.passwordHash,
          ),
          isTrue,
        );
      },
    );

    test('login fails with wrong password or unknown user', () async {
      await authRepo.register(
        email: 'eve@example.com',
        username: 'eve_saver',
        password: 'EveSecretPassword',
        fullName: 'Eve Adams',
      );

      expect(
        () => authRepo.login(
          usernameOrEmail: 'eve@example.com',
          password: 'WrongPassword!',
        ),
        throwsA(predicate((e) => e.toString().contains('Incorrect password'))),
      );

      expect(
        () => authRepo.login(
          usernameOrEmail: 'nonexistent@example.com',
          password: 'Password123',
        ),
        throwsA(predicate((e) => e.toString().contains('Account not found'))),
      );
    });

    test(
      'password reset request generates verification code and updates password',
      () async {
        await authRepo.register(
          email: 'frank@example.com',
          username: 'frank_h',
          password: 'OldPassword123',
          fullName: 'Frank Herbert',
        );

        // Request reset
        final code = await authRepo.requestPasswordReset('frank@example.com');
        expect(code.length, equals(6));

        // Reset with valid code
        await authRepo.resetPassword(
          email: 'frank@example.com',
          token: code,
          newPassword: 'BrandNewPassword456!',
        );

        // Verify login with new password succeeds
        final user = await authRepo.login(
          usernameOrEmail: 'frank@example.com',
          password: 'BrandNewPassword456!',
        );
        expect(user.id.isNotEmpty, isTrue);

        // Verify login with old password fails
        expect(
          () => authRepo.login(
            usernameOrEmail: 'frank@example.com',
            password: 'OldPassword123',
          ),
          throwsA(isA<Exception>()),
        );
      },
    );

    test(
      'tokenizeSensitiveData securely stores surrogate and masked representation',
      () async {
        final user = await authRepo.register(
          email: 'grace@example.com',
          username: 'grace_hopper',
          password: 'GracePassword123!',
          fullName: 'Grace Hopper',
        );

        final tokenResult = await authRepo.tokenizeSensitiveData(
          userId: user.id,
          sensitiveRawString: '9876 5432 1098 7654',
        );

        expect(tokenResult['maskedDisplay'], equals('•••• 7654'));
        expect(tokenResult['surrogateToken']!.startsWith('tok_'), isTrue);
      },
    );

    test('logout clears session from database and preferences', () async {
      final user = await authRepo.register(
        email: 'helen@example.com',
        username: 'helen_k',
        password: 'HelenPassword123!',
        fullName: 'Helen Keller',
      );

      final restoredBefore = await authRepo.restoreSession();
      expect(restoredBefore?.id, equals(user.id));

      await authRepo.logout();

      final restoredAfter = await authRepo.restoreSession();
      expect(restoredAfter, isNull);
    });

    test(
      'session token is stored securely and only its hash is persisted in SQLite',
      () async {
        await authRepo.register(
          email: 'secure-session@example.com',
          username: 'secure_session',
          password: 'SecurePassword123!',
          fullName: 'Secure Session',
        );

        final token = await sessionTokenStorage.read();
        expect(token, isNotNull);
        final db = await testDbManager.database;
        final rows = await db.query(DatabaseTables.userSessions);
        expect(rows, hasLength(1));
        expect(rows.single['token'], CryptoUtils.hashSessionToken(token!));
        expect(rows.single['token'], isNot(token));
      },
    );

    test(
      'legacy SharedPreferences session is migrated to secure storage and hashed in SQLite',
      () async {
        final user = await authRepo.register(
          email: 'legacy-session@example.com',
          username: 'legacy_session',
          password: 'SecurePassword123!',
          fullName: 'Legacy Session',
        );
        final token = (await sessionTokenStorage.read())!;
        final db = await testDbManager.database;
        await db.update(
          DatabaseTables.userSessions,
          {'token': token},
          where: 'user_id = ?',
          whereArgs: [user.id],
        );
        await db.delete(
          DatabaseTables.settings,
          where: 'key = ?',
          whereArgs: ['session_tokens_hashed_v1'],
        );
        await sessionTokenStorage.delete();
        SharedPreferences.setMockInitialValues({'app_session_token': token});

        final restored = await authRepo.restoreSession();

        expect(restored?.id, user.id);
        expect(await sessionTokenStorage.read(), token);
        final rows = await db.query(
          DatabaseTables.userSessions,
          where: 'user_id = ?',
          whereArgs: [user.id],
        );
        expect(rows.single['token'], CryptoUtils.hashSessionToken(token));
        expect(
          SharedPreferences.getInstance().then(
            (prefs) => prefs.getString('app_session_token'),
          ),
          completion(isNull),
        );
      },
    );

    test(
      'login succeeds with seeded default demo credentials (demouser / demo123)',
      () async {
        final demoUser = await authRepo.login(
          usernameOrEmail: 'demouser',
          password: 'demo123',
        );
        expect(demoUser.username, equals('demouser'));
        expect(demoUser.email, equals('demo@personalfinance.local'));
      },
    );
  });

  group('Account Tokenization & Security', () {
    late AccountRepository accountRepo;

    setUp(() {
      accountRepo = AccountRepository(testDbManager);
    });

    test(
      'generateAccountToken creates valid cryptographic surrogate token',
      () {
        final token = CryptoUtils.generateAccountToken();
        expect(token.startsWith('tok_acc_'), isTrue);
        expect(CryptoUtils.isAccountTokenValid(token), isTrue);
      },
    );

    test(
      'Account model provides valid fallback token when accountToken is null',
      () {
        const account = Account(
          id: 'acc-test-12345678',
          name: 'Test Checking',
          type: 'Bank Account',
          openingBalance: 1000.0,
          currentBalance: 1000.0,
        );
        expect(account.token.startsWith('tok_acc_'), isTrue);
      },
    );

    test(
      'createAccount automatically generates surrogate token if none provided',
      () async {
        const newAcc = Account(
          id: 'acc_auto_token_test',
          name: 'Auto Token Bank',
          type: 'Savings',
          openingBalance: 25000.0,
          currentBalance: 25000.0,
          maskedReference: '1234 5678 9012 3456',
        );

        await accountRepo.createAccount(newAcc);
        final retrieved = await accountRepo.getAccountById(
          'acc_auto_token_test',
        );
        expect(retrieved, isNotNull);
        expect(retrieved!.accountToken, isNotNull);
        expect(retrieved.token.startsWith('tok_'), isTrue);

        // Verify getAccountByToken retrieves the account
        final byToken = await accountRepo.getAccountByToken(retrieved.token);
        expect(byToken, isNotNull);
        expect(byToken!.id, equals('acc_auto_token_test'));
      },
    );

    test(
      'rotateAccountToken updates account token with a new surrogate token',
      () async {
        const testAcc = Account(
          id: 'acc_rotate_test',
          name: 'Rotation Bank',
          type: 'Checking',
          openingBalance: 5000.0,
          currentBalance: 5000.0,
        );

        await accountRepo.createAccount(testAcc);
        final original = await accountRepo.getAccountById('acc_rotate_test');
        final originalToken = original!.token;

        final rotated = await accountRepo.rotateAccountToken('acc_rotate_test');
        expect(rotated.token, isNot(equals(originalToken)));
        expect(rotated.token.startsWith('tok_acc_'), isTrue);
      },
    );
  });
}
