import 'dart:typed_data';

class CloudBackupBlockedException implements Exception {
  final String code;
  final String message;

  const CloudBackupBlockedException({required this.code, required this.message});

  @override
  String toString() => message;
}

class CloudBackupUploadReceipt {
  final String providerName;
  final String objectKey;
  final String sha256Hex;
  final int byteSize;

  const CloudBackupUploadReceipt({
    required this.providerName,
    required this.objectKey,
    required this.sha256Hex,
    required this.byteSize,
  });
}

abstract class CloudBackupProvider {
  String get providerName;
  bool get isConfigured;

  Future<CloudBackupUploadReceipt> uploadCiphertext({
    required String ownerId,
    required String backupId,
    required Uint8List encryptedEnvelopeBytes,
  });

  Future<Uint8List> downloadCiphertext({
    required String ownerId,
    required String objectKey,
  });

  Future<void> deleteCiphertext({
    required String ownerId,
    required String objectKey,
  });
}

/// Fail-closed cloud backup provider when no cloud bucket or credentials are configured.
class UnconfiguredCloudBackupProvider implements CloudBackupProvider {
  const UnconfiguredCloudBackupProvider();

  @override
  String get providerName => 'unconfigured';

  @override
  bool get isConfigured => false;

  @override
  Future<CloudBackupUploadReceipt> uploadCiphertext({
    required String ownerId,
    required String backupId,
    required Uint8List encryptedEnvelopeBytes,
  }) async {
    throw const CloudBackupBlockedException(
      code: 'CLOUD_BACKUP_PROVIDER_NOT_CONFIGURED',
      message:
          'Live cloud backup upload is BLOCKED: no external cloud storage provider '
          'or credentials are configured. Your backup remains encrypted locally.',
    );
  }

  @override
  Future<Uint8List> downloadCiphertext({
    required String ownerId,
    required String objectKey,
  }) async {
    throw const CloudBackupBlockedException(
      code: 'CLOUD_BACKUP_PROVIDER_NOT_CONFIGURED',
      message:
          'Live cloud backup download is BLOCKED: no cloud storage provider is configured.',
    );
  }

  @override
  Future<void> deleteCiphertext({
    required String ownerId,
    required String objectKey,
  }) async {
    throw const CloudBackupBlockedException(
      code: 'CLOUD_BACKUP_PROVIDER_NOT_CONFIGURED',
      message:
          'Live cloud backup deletion is BLOCKED: no cloud storage provider is configured.',
    );
  }
}
