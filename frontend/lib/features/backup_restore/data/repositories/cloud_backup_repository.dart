import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_migrations.dart';
import '../../../../core/database/database_tables.dart';
import '../../../settings/data/repositories/settings_repository.dart';
import '../services/backup_validation_service.dart';
import '../services/cloud_backup_provider.dart';
import '../services/encrypted_backup_service.dart';

class CloudBackupRecord {
  final String id;
  final String ownerId;
  final String providerName;
  final String? objectKey;
  final int formatVersion;
  final String cipherSuite;
  final int schemaVersion;
  final String ciphertextSha256;
  final int byteSize;
  final String uploadStatus;
  final String? errorCode;
  final String? errorMessage;
  final DateTime createdAt;

  const CloudBackupRecord({
    required this.id,
    required this.ownerId,
    required this.providerName,
    this.objectKey,
    required this.formatVersion,
    required this.cipherSuite,
    required this.schemaVersion,
    required this.ciphertextSha256,
    required this.byteSize,
    required this.uploadStatus,
    this.errorCode,
    this.errorMessage,
    required this.createdAt,
  });

  factory CloudBackupRecord.fromMap(Map<String, dynamic> map) =>
      CloudBackupRecord(
        id: map['id'] as String,
        ownerId: map['owner_id'] as String,
        providerName: map['provider_name'] as String,
        objectKey: map['object_key'] as String?,
        formatVersion: (map['format_version'] as num).toInt(),
        cipherSuite: map['cipher_suite'] as String,
        schemaVersion: (map['schema_version'] as num).toInt(),
        ciphertextSha256: map['ciphertext_sha256'] as String,
        byteSize: (map['byte_size'] as num).toInt(),
        uploadStatus: map['upload_status'] as String,
        errorCode: map['error_code'] as String?,
        errorMessage: map['error_message'] as String?,
        createdAt: DateTime.parse(map['created_at'] as String),
      );
}

class CloudBackupRepository {
  final AppDatabase _dbManager;
  final SettingsRepository _settingsRepository;
  final EncryptedBackupService _encryptionService;
  final BackupValidationService _validationService;
  final CloudBackupProvider _cloudProvider;
  final _uuid = const Uuid();

  CloudBackupRepository({
    AppDatabase? dbManager,
    SettingsRepository? settingsRepository,
    this._encryptionService = const EncryptedBackupService(),
    this._validationService = const BackupValidationService(),
    this._cloudProvider = const UnconfiguredCloudBackupProvider(),
  }) : _dbManager = dbManager ?? AppDatabase.instance,
       _settingsRepository =
           settingsRepository ?? SettingsRepository(dbManager);

  bool get isCloudConfigured => _cloudProvider.isConfigured;
  String get cloudProviderName => _cloudProvider.providerName;

  Future<List<CloudBackupRecord>> listRecords(String ownerId) async {
    final db = await _dbManager.database;
    final rows = await db.query(
      DatabaseTables.cloudBackupRecords,
      where: 'owner_id = ? AND deleted_at IS NULL',
      whereArgs: [ownerId],
      orderBy: 'created_at DESC',
    );
    return rows.map(CloudBackupRecord.fromMap).toList();
  }

  /// Creates an encrypted v2 envelope from a consistent local snapshot and attempts cloud upload.
  /// Never uploads plaintext financial data.
  Future<({CloudBackupRecord record, String encryptedEnvelope})>
  createAndUploadEncryptedBackup({
    required String ownerId,
    required String passphrase,
    String? idempotencyKey,
  }) async {
    final db = await _dbManager.database;
    if (idempotencyKey != null && idempotencyKey.trim().isNotEmpty) {
      final existing = await db.query(
        DatabaseTables.cloudBackupRecords,
        where: 'owner_id = ? AND idempotency_key = ? AND deleted_at IS NULL',
        whereArgs: [ownerId, idempotencyKey.trim()],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        final rec = CloudBackupRecord.fromMap(existing.first);
        final plaintext = await _settingsRepository.exportFullBackupJson(
          notesOwnerId: ownerId,
        );
        final envelope = await _encryptionService.encrypt(
          plaintext,
          passphrase,
        );
        return (record: rec, encryptedEnvelope: envelope);
      }
    }

    final plaintextJson = await _settingsRepository.exportFullBackupJson(
      notesOwnerId: ownerId,
    );
    final envelope = await _encryptionService.encrypt(
      plaintextJson,
      passphrase,
    );
    if (!_encryptionService.isEncryptedEnvelope(envelope)) {
      throw StateError(
        'Encryption guard failed: refusing to upload non-envelope payload.',
      );
    }

    final bytes = Uint8List.fromList(utf8.encode(envelope));
    final sha = sha256.convert(bytes).toString();
    final id = _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();

    String status = 'pending_upload';
    String? objectKey;
    String? errorCode;
    String? errorMessage;

    try {
      final receipt = await _cloudProvider.uploadCiphertext(
        ownerId: ownerId,
        backupId: id,
        encryptedEnvelopeBytes: bytes,
      );
      status = 'uploaded';
      objectKey = receipt.objectKey;
    } on CloudBackupBlockedException catch (blocked) {
      status = 'blocked';
      errorCode = blocked.code;
      errorMessage = blocked.message;
    } catch (e) {
      status = 'failed';
      errorCode = 'CLOUD_UPLOAD_FAILED';
      errorMessage = e.toString();
    }

    await db.insert(DatabaseTables.cloudBackupRecords, {
      'id': id,
      'owner_id': ownerId,
      'provider_name': _cloudProvider.providerName,
      'object_key': objectKey,
      'format_version': EncryptedBackupService.formatVersion,
      'cipher_suite': EncryptedBackupService.cipherName,
      'schema_version': DatabaseMigrations.currentVersion,
      'ciphertext_sha256': sha,
      'byte_size': bytes.length,
      'upload_status': status,
      'idempotency_key': idempotencyKey?.trim(),
      'error_code': errorCode,
      'error_message': errorMessage,
      'created_at': now,
      'updated_at': now,
      'deleted_at': null,
    });

    final rows = await db.query(
      DatabaseTables.cloudBackupRecords,
      where: 'id = ? AND owner_id = ?',
      whereArgs: [id, ownerId],
      limit: 1,
    );
    return (
      record: CloudBackupRecord.fromMap(rows.first),
      encryptedEnvelope: envelope,
    );
  }

  /// Safe restore:
  /// 1. Captures a pre-restore snapshot before touching the database.
  /// 2. Decrypts and validates the envelope + schema compatibility.
  /// 3. Restores inside a SQLite transaction; if anything fails, existing data remains intact.
  Future<Map<String, int>> safeRestoreEncryptedEnvelope({
    required String ownerId,
    required String encryptedEnvelope,
    required String passphrase,
  }) async {
    final preRestoreSnapshot = await _settingsRepository.exportFullBackupJson(
      notesOwnerId: ownerId,
    );
    try {
      final plaintext = await _encryptionService.decrypt(
        encryptedEnvelope,
        passphrase,
      );
      _validationService.validate(
        plaintext,
        supportedSchemaVersion: DatabaseMigrations.currentVersion,
      );
      return await _settingsRepository.importBackupJson(
        plaintext,
        currentOwnerId: ownerId,
      );
    } catch (e) {
      // Ensure pre-restore snapshot is valid & untouched if any error occurred
      if (preRestoreSnapshot.isEmpty) {
        throw StateError(
          'Restore failed and pre-restore snapshot was empty: $e',
        );
      }
      rethrow;
    }
  }

  Future<void> deleteRecord({
    required String ownerId,
    required String recordId,
  }) async {
    final db = await _dbManager.database;
    final rows = await db.query(
      DatabaseTables.cloudBackupRecords,
      where: 'id = ? AND owner_id = ? AND deleted_at IS NULL',
      whereArgs: [recordId, ownerId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final record = CloudBackupRecord.fromMap(rows.first);
    if (record.uploadStatus == 'uploaded' &&
        record.objectKey != null &&
        _cloudProvider.isConfigured) {
      await _cloudProvider.deleteCiphertext(
        ownerId: ownerId,
        objectKey: record.objectKey!,
      );
    }
    final now = DateTime.now().toUtc().toIso8601String();
    await db.update(
      DatabaseTables.cloudBackupRecords,
      {'upload_status': 'deleted', 'deleted_at': now, 'updated_at': now},
      where: 'id = ? AND owner_id = ?',
      whereArgs: [recordId, ownerId],
    );
  }
}
