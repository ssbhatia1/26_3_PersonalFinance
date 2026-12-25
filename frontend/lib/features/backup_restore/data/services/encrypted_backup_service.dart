import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

/// Encrypts the existing JSON backup as a portable authenticated envelope.
///
/// Passwords and derived keys are never persisted. The caller owns the
/// passphrase lifetime; Dart strings themselves cannot be reliably zeroized.
class EncryptedBackupService {
  const EncryptedBackupService() : _iterations = pbkdf2Iterations;

  @visibleForTesting
  const EncryptedBackupService.testing({required int iterations})
    : _iterations = iterations;

  final int _iterations;

  static const formatName = 'personal-finance-encrypted-backup';
  static const formatVersion = 1;
  static const cipherName = 'AES-256-GCM';
  static const kdfName = 'PBKDF2-HMAC-SHA256';
  static const pbkdf2Iterations = 600000;
  static const keyBits = 256;
  static const saltLengthBytes = 16;
  static const nonceLengthBytes = 12;
  static const tagLengthBytes = 16;
  static const minimumPassphraseLength = 12;
  static const maximumPlaintextBytes = 512 * 1024 * 1024;
  static const maximumEnvelopeBytes = 700 * 1024 * 1024;

  static const _contentType = 'application/json';

  bool isEncryptedEnvelope(String content) {
    try {
      final decoded = jsonDecode(content);
      return decoded is Map && decoded['format'] == formatName;
    } on FormatException {
      return false;
    }
  }

  Future<String> encrypt(String plaintext, String passphrase) async {
    if (passphrase.length < minimumPassphraseLength) {
      throw const FormatException(
        'Use a backup passphrase with at least 12 characters.',
      );
    }
    final plaintextBytes = utf8.encode(plaintext);
    if (plaintextBytes.isEmpty ||
        plaintextBytes.length > maximumPlaintextBytes) {
      throw const FormatException('Backup content has an invalid size.');
    }

    final cipher = AesGcm.with256bits();
    final random = Random.secure();
    final salt = List<int>.generate(
      saltLengthBytes,
      (_) => random.nextInt(256),
      growable: false,
    );
    final nonce = await cipher.newNonce();
    final key = await _kdf().deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
    try {
      final kdfHeader = <String, dynamic>{
        'algorithm': kdfName,
        'iterations': _iterations,
        'keyBits': keyBits,
        'salt': base64Encode(salt),
      };
      final aad = _authenticatedHeader(kdfHeader, nonce);
      final box = await cipher.encrypt(
        plaintextBytes,
        secretKey: key,
        nonce: nonce,
        aad: aad,
      );
      return jsonEncode({
        'format': formatName,
        'version': formatVersion,
        'contentType': _contentType,
        'cipher': cipherName,
        'kdf': kdfHeader,
        'nonce': base64Encode(box.nonce),
        'ciphertext': base64Encode(box.cipherText),
        'tag': base64Encode(box.mac.bytes),
      });
    } finally {
      key.destroy();
    }
  }

  Future<String> decrypt(String envelope, String passphrase) async {
    if (utf8.encode(envelope).length > maximumEnvelopeBytes) {
      throw const FormatException('Encrypted backup file is too large.');
    }
    if (passphrase.isEmpty) {
      throw const FormatException('Enter the backup passphrase.');
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(envelope);
    } on FormatException {
      throw const FormatException('Encrypted backup is not valid JSON.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid encrypted backup envelope.');
    }
    final header = _validateEnvelope(decoded);
    final kdfHeader = header.kdfHeader;

    final key = await _kdf().deriveKeyFromPassword(
      password: passphrase,
      nonce: header.salt,
    );
    try {
      final box = SecretBox(
        header.ciphertext,
        nonce: header.nonce,
        mac: Mac(header.tag),
      );
      final plaintext = await AesGcm.with256bits().decrypt(
        box,
        secretKey: key,
        aad: _authenticatedHeader(kdfHeader, header.nonce),
      );
      if (plaintext.isEmpty || plaintext.length > maximumPlaintextBytes) {
        throw const FormatException('Decrypted backup has an invalid size.');
      }
      try {
        return utf8.decode(plaintext);
      } on FormatException {
        throw const FormatException('Decrypted backup is not valid UTF-8.');
      }
    } on SecretBoxAuthenticationError {
      throw const FormatException(
        'Could not authenticate backup. The passphrase may be wrong or the file was altered.',
      );
    } finally {
      key.destroy();
    }
  }

  /// Re-encrypts a portable backup under a new passphrase without touching the
  /// local database. Callers should save the returned envelope as a new file.
  Future<String> rotatePassphrase(
    String envelope, {
    required String oldPassphrase,
    required String newPassphrase,
  }) async {
    final plaintext = await decrypt(envelope, oldPassphrase);
    return encrypt(plaintext, newPassphrase);
  }

  Pbkdf2 _kdf() => Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: _iterations,
    bits: keyBits,
  );

  List<int> _authenticatedHeader(Map<String, dynamic> kdf, List<int> nonce) =>
      utf8.encode(
        jsonEncode({
          'format': formatName,
          'version': formatVersion,
          'contentType': _contentType,
          'cipher': cipherName,
          'kdf': kdf,
          'nonce': base64Encode(nonce),
        }),
      );

  _ValidatedEnvelope _validateEnvelope(Map<String, dynamic> json) {
    const allowedFields = {
      'format',
      'version',
      'contentType',
      'cipher',
      'kdf',
      'nonce',
      'ciphertext',
      'tag',
    };
    if (json.keys.any((key) => !allowedFields.contains(key))) {
      throw const FormatException('Encrypted backup contains unknown metadata.');
    }
    if (json['format'] != formatName || json['version'] != formatVersion) {
      throw const FormatException('Unsupported encrypted backup format.');
    }
    if (json['contentType'] != _contentType || json['cipher'] != cipherName) {
      throw const FormatException('Unsupported encrypted backup algorithms.');
    }
    final rawKdf = json['kdf'];
    if (rawKdf is! Map) {
      throw const FormatException('Encrypted backup KDF metadata is invalid.');
    }
    final kdf = Map<String, dynamic>.from(rawKdf);
    const allowedKdfFields = {'algorithm', 'iterations', 'keyBits', 'salt'};
    if (kdf.keys.any((key) => !allowedKdfFields.contains(key))) {
      throw const FormatException('Encrypted backup contains unknown KDF metadata.');
    }
    if (kdf['algorithm'] != kdfName ||
        kdf['iterations'] != _iterations ||
        kdf['keyBits'] != keyBits ||
        kdf['salt'] is! String) {
      throw const FormatException('Unsupported encrypted backup KDF settings.');
    }

    try {
      final salt = base64Decode(kdf['salt'] as String);
      final nonce = base64Decode(_stringField(json, 'nonce'));
      final ciphertext = base64Decode(_stringField(json, 'ciphertext'));
      final tag = base64Decode(_stringField(json, 'tag'));
      if (salt.length != saltLengthBytes ||
          nonce.length != nonceLengthBytes ||
          tag.length != tagLengthBytes ||
          ciphertext.isEmpty ||
          ciphertext.length > maximumPlaintextBytes) {
        throw const FormatException(
          'Encrypted backup has invalid field sizes.',
        );
      }
      return _ValidatedEnvelope(
        kdfHeader: kdf,
        salt: salt,
        nonce: nonce,
        ciphertext: ciphertext,
        tag: tag,
      );
    } on FormatException {
      rethrow;
    } on Object {
      throw const FormatException('Encrypted backup encoding is invalid.');
    }
  }

  String _stringField(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! String || value.isEmpty) {
      throw FormatException('Encrypted backup $key is missing.');
    }
    return value;
  }
}

class _ValidatedEnvelope {
  const _ValidatedEnvelope({
    required this.kdfHeader,
    required this.salt,
    required this.nonce,
    required this.ciphertext,
    required this.tag,
  });

  final Map<String, dynamic> kdfHeader;
  final List<int> salt;
  final List<int> nonce;
  final List<int> ciphertext;
  final List<int> tag;
}
