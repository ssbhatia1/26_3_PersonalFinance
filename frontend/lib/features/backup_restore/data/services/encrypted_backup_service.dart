import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

/// Encrypts backups using authenticated AES-256-GCM envelope encryption (v2):
/// - A fresh random 256-bit DEK encrypts the backup payload.
/// - A PBKDF2-HMAC-SHA256 KEK (600,000 iterations) wraps the DEK with a unique nonce & AAD.
/// - Preserves full decryption compatibility with legacy v1 envelopes.
///
/// Passwords and derived keys are never persisted.
class EncryptedBackupService {
  const EncryptedBackupService() : _iterations = pbkdf2Iterations;

  @visibleForTesting
  const EncryptedBackupService.testing({required this._iterations});

  final int _iterations;

  static const formatName = 'personal-finance-encrypted-backup';
  static const formatVersion = 2;
  static const legacyFormatVersion = 1;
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
    final dekBytes = List<int>.generate(
      keyBits ~/ 8,
      (_) => random.nextInt(256),
      growable: false,
    );
    final dek = SecretKey(dekBytes);
    final kek = await _kdf().deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );

    try {
      final dataNonce = cipher.newNonce();
      final dekNonce = cipher.newNonce();
      final kdfHeader = <String, dynamic>{
        'algorithm': kdfName,
        'iterations': _iterations,
        'keyBits': keyBits,
        'salt': base64Encode(salt),
      };

      final dekAad = _dekHeaderAad(kdfHeader, dekNonce);
      final wrappedDekBox = await cipher.encrypt(
        dekBytes,
        secretKey: kek,
        nonce: dekNonce,
        aad: dekAad,
      );

      final payloadAad = _payloadHeaderAad(formatVersion, kdfHeader, dataNonce);
      final payloadBox = await cipher.encrypt(
        plaintextBytes,
        secretKey: dek,
        nonce: dataNonce,
        aad: payloadAad,
      );

      return jsonEncode({
        'format': formatName,
        'version': formatVersion,
        'contentType': _contentType,
        'cipher': cipherName,
        'kdf': kdfHeader,
        'wrappedDek': base64Encode(wrappedDekBox.cipherText),
        'dekNonce': base64Encode(wrappedDekBox.nonce),
        'dekTag': base64Encode(wrappedDekBox.mac.bytes),
        'nonce': base64Encode(payloadBox.nonce),
        'ciphertext': base64Encode(payloadBox.cipherText),
        'tag': base64Encode(payloadBox.mac.bytes),
      });
    } finally {
      dekBytes.fillRange(0, dekBytes.length, 0);
      kek.destroy();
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
    final cipher = AesGcm.with256bits();
    final kek = await _kdf().deriveKeyFromPassword(
      password: passphrase,
      nonce: header.salt,
    );

    try {
      final List<int> plaintext;
      if (header.version == legacyFormatVersion) {
        final box = SecretBox(
          header.ciphertext,
          nonce: header.nonce,
          mac: Mac(header.tag),
        );
        plaintext = await cipher.decrypt(
          box,
          secretKey: kek,
          aad: _payloadHeaderAad(
            legacyFormatVersion,
            header.kdfHeader,
            header.nonce,
          ),
        );
      } else {
        final dekBox = SecretBox(
          header.wrappedDek!,
          nonce: header.dekNonce!,
          mac: Mac(header.dekTag!),
        );
        final unwrappedDekBytes = await cipher.decrypt(
          dekBox,
          secretKey: kek,
          aad: _dekHeaderAad(header.kdfHeader, header.dekNonce!),
        );
        final dek = SecretKey(unwrappedDekBytes);
        try {
          final payloadBox = SecretBox(
            header.ciphertext,
            nonce: header.nonce,
            mac: Mac(header.tag),
          );
          plaintext = await cipher.decrypt(
            payloadBox,
            secretKey: dek,
            aad: _payloadHeaderAad(
              formatVersion,
              header.kdfHeader,
              header.nonce,
            ),
          );
        } finally {
          unwrappedDekBytes.fillRange(0, unwrappedDekBytes.length, 0);
        }
      }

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
      kek.destroy();
    }
  }

  /// Rotates passphrase by decrypting and producing a fresh v2 envelope with a new random DEK and salt.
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

  List<int> _dekHeaderAad(Map<String, dynamic> kdf, List<int> dekNonce) =>
      utf8.encode(
        jsonEncode({
          'format': formatName,
          'version': formatVersion,
          'cipher': cipherName,
          'kdf': kdf,
          'dekNonce': base64Encode(dekNonce),
        }),
      );

  List<int> _payloadHeaderAad(
    int version,
    Map<String, dynamic> kdf,
    List<int> nonce,
  ) => utf8.encode(
    jsonEncode({
      'format': formatName,
      'version': version,
      'contentType': _contentType,
      'cipher': cipherName,
      'kdf': kdf,
      'nonce': base64Encode(nonce),
    }),
  );

  _ValidatedEnvelope _validateEnvelope(Map<String, dynamic> json) {
    final version = json['version'];
    if (json['format'] != formatName ||
        (version != legacyFormatVersion && version != formatVersion)) {
      throw const FormatException('Unsupported encrypted backup format.');
    }

    const allowedV1 = {
      'format',
      'version',
      'contentType',
      'cipher',
      'kdf',
      'nonce',
      'ciphertext',
      'tag',
    };
    const allowedV2 = {
      ...allowedV1,
      'wrappedDek',
      'dekNonce',
      'dekTag',
    };
    final allowed = version == legacyFormatVersion ? allowedV1 : allowedV2;
    if (json.keys.any((key) => !allowed.contains(key))) {
      throw const FormatException('Encrypted backup contains unknown metadata.');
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

      List<int>? wrappedDek;
      List<int>? dekNonce;
      List<int>? dekTag;
      if (version == formatVersion) {
        wrappedDek = base64Decode(_stringField(json, 'wrappedDek'));
        dekNonce = base64Decode(_stringField(json, 'dekNonce'));
        dekTag = base64Decode(_stringField(json, 'dekTag'));
        if (wrappedDek.length != (keyBits ~/ 8) ||
            dekNonce.length != nonceLengthBytes ||
            dekTag.length != tagLengthBytes) {
          throw const FormatException('Encrypted DEK metadata has invalid sizes.');
        }
      }

      return _ValidatedEnvelope(
        version: version as int,
        kdfHeader: kdf,
        salt: salt,
        nonce: nonce,
        ciphertext: ciphertext,
        tag: tag,
        wrappedDek: wrappedDek,
        dekNonce: dekNonce,
        dekTag: dekTag,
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
    required this.version,
    required this.kdfHeader,
    required this.salt,
    required this.nonce,
    required this.ciphertext,
    required this.tag,
    this.wrappedDek,
    this.dekNonce,
    this.dekTag,
  });

  final int version;
  final Map<String, dynamic> kdfHeader;
  final List<int> salt;
  final List<int> nonce;
  final List<int> ciphertext;
  final List<int> tag;
  final List<int>? wrappedDek;
  final List<int>? dekNonce;
  final List<int>? dekTag;
}
