import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';

class CryptoUtils {
  CryptoUtils._();

  static final Random _secureRandom = Random.secure();

  /// Generates a cryptographically secure random salt encoded in base64
  static String generateSalt([int length = 16]) {
    final values = List<int>.generate(
      length,
      (_) => _secureRandom.nextInt(256),
    );
    return base64Url.encode(values);
  }

  static const int passwordHashIterations = 600000;
  static const String _passwordHashPrefix = 'pbkdf2_sha256';

  /// Derives a password hash using PBKDF2-HMAC-SHA256.
  static Future<String> hashPassword(
    String password,
    String salt, {
    int iterations = passwordHashIterations,
  }) async {
    if (iterations < 10000 || iterations > 1000000) {
      throw ArgumentError.value(
        iterations,
        'iterations',
        'Must be between 10000 and 1000000.',
      );
    }

    final derivedKey = await compute<Map<String, Object>, String>(
      _derivePbkdf2Sha256,
      {'password': password, 'salt': salt, 'iterations': iterations},
      debugLabel: 'derive password hash',
    );
    return '$_passwordHashPrefix\$$iterations\$$derivedKey';
  }

  /// Verifies PBKDF2 hashes and accepts legacy SHA-256 hashes for migration.
  static Future<bool> verifyPassword(
    String password,
    String salt,
    String expectedHash,
  ) async {
    final parts = expectedHash.split(r'$');
    if (parts.length == 3 && parts.first == _passwordHashPrefix) {
      final iterations = int.tryParse(parts[1]);
      if (iterations == null || iterations < 10000 || iterations > 1000000) {
        return false;
      }

      final calculatedHash = await compute<Map<String, Object>, String>(
        _derivePbkdf2Sha256,
        {'password': password, 'salt': salt, 'iterations': iterations},
        debugLabel: 'verify password hash',
      );
      return _constantTimeEquals(calculatedHash, parts[2]);
    }

    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(expectedHash)) return false;
    return _constantTimeEquals(
      _legacyPasswordHash(password, salt),
      expectedHash,
    );
  }

  /// Generates a 256-bit secure session authentication token
  static String generateSessionToken() {
    final values = List<int>.generate(32, (_) => _secureRandom.nextInt(256));
    return values.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static String hashSessionToken(String token) {
    return sha256.convert(utf8.encode(token)).toString();
  }

  /// Generates a 6-digit verification code token for password resets
  static String generateResetToken() {
    final code = 100000 + _secureRandom.nextInt(900000);
    return code.toString();
  }

  /// Tokenizes and masks sensitive identifiers (e.g. card/bank numbers)
  /// Returns a map with 'surrogateToken' and 'maskedDisplay'
  static Map<String, String> tokenizeSensitiveReference(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'\s+'), '');
    final lastFour = cleaned.length >= 4
        ? cleaned.substring(cleaned.length - 4)
        : cleaned;
    final masked = '•••• $lastFour';

    final hash = sha256
        .convert(utf8.encode(cleaned))
        .toString()
        .substring(0, 16);
    final surrogate = 'tok_${DateTime.now().millisecondsSinceEpoch}_$hash';

    return {'surrogateToken': surrogate, 'maskedDisplay': masked};
  }

  /// Generates a cryptographically unique surrogate token for financial accounts
  static String generateAccountToken([String? prefix]) {
    final hex = generateSessionToken().substring(0, 16);
    final p = prefix ?? 'tok_acc';
    return '${p}_${DateTime.now().millisecondsSinceEpoch}_$hex';
  }

  /// Validates format of an account token
  static bool isAccountTokenValid(String? token) {
    if (token == null || token.isEmpty) return false;
    return token.startsWith('tok_') && token.length >= 10;
  }

  static String _legacyPasswordHash(String password, String salt) {
    final key = utf8.encode('$password::$salt');
    var digest = sha256.convert(key);

    for (var i = 1; i < 1000; i++) {
      digest = sha256.convert([...digest.bytes, ...key]);
    }

    return digest.toString();
  }

  static bool _constantTimeEquals(String left, String right) {
    if (left.length != right.length) return false;
    var difference = 0;
    for (var i = 0; i < left.length; i++) {
      difference |= left.codeUnitAt(i) ^ right.codeUnitAt(i);
    }
    return difference == 0;
  }
}

String _derivePbkdf2Sha256(Map<String, Object> input) {
  final password = utf8.encode(input['password']! as String);
  final salt = utf8.encode(input['salt']! as String);
  final iterations = input['iterations']! as int;
  final hmac = Hmac(sha256, password);
  final block = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
  var current = block;
  final derivedKey = List<int>.from(block);

  for (var iteration = 1; iteration < iterations; iteration++) {
    current = hmac.convert(current).bytes;
    for (var index = 0; index < derivedKey.length; index++) {
      derivedKey[index] ^= current[index];
    }
  }

  return derivedKey
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
}
