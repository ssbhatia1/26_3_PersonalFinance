import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../models/attachment.dart';

class AttachmentRepository {
  static const int maxAttachmentSizeBytes = 10 * 1024 * 1024;
  static const int maxPreviewTextSizeBytes = 1024 * 1024;
  static const Set<String> supportedExtensions = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'bmp',
    'pdf',
    'txt',
    'csv',
    'json',
    'doc',
    'docx',
    'xls',
    'xlsx',
  };

  final AppDatabase _dbManager;
  final _uuid = const Uuid();
  final Directory? _customStorageDir;

  AttachmentRepository([AppDatabase? dbManager, Directory? customStorageDir])
    : _dbManager = dbManager ?? AppDatabase.instance,
      _customStorageDir = customStorageDir;

  /// Returns the root attachments directory inside app storage
  Future<Directory> getAttachmentsDirectory() async {
    if (kIsWeb) {
      throw UnsupportedError('Web attachments are stored in the local database.');
    }
    if (_customStorageDir != null) {
      if (!await _customStorageDir.exists()) {
        await _customStorageDir.create(recursive: true);
      }
      return _customStorageDir;
    }

    final dbPath = await _dbManager.databasePath;
    final dbDir = p.dirname(dbPath);
    final dir = Directory(p.join(dbDir, 'attachments'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Get all attachments for a specific transaction
  Future<List<AttachmentModel>> getAttachmentsByTransaction(
    String transactionId,
  ) async {
    final db = await _dbManager.database;
    final rows = await db.query(
      DatabaseTables.attachments,
      where: 'transaction_id = ?',
      whereArgs: [transactionId],
      orderBy: 'uploaded_at ASC',
    );

    if (kIsWeb) return rows.map(AttachmentModel.fromMap).toList();
    final attachmentsDir = await getAttachmentsDirectory();
    return rows.map((r) {
      final model = AttachmentModel.fromMap(r);
      if (model.fileData != null) return model;
      // Ensure file_path is resolved properly
      final fullPath = _resolveFullPath(model.filePath, attachmentsDir.path);
      return model.copyWith(filePath: fullPath);
    }).toList();
  }

  /// Gets all locally stored attachments for the attachment-management screen.
  Future<List<AttachmentModel>> getAllAttachments() async {
    final db = await _dbManager.database;
    final rows = await db.query(
      DatabaseTables.attachments,
      orderBy: 'uploaded_at DESC',
    );
    if (kIsWeb) return rows.map(AttachmentModel.fromMap).toList();
    final attachmentsDir = await getAttachmentsDirectory();
    return rows.map((r) {
      final model = AttachmentModel.fromMap(r);
      if (model.fileData != null) return model;
      return model.copyWith(
        filePath: _resolveFullPath(model.filePath, attachmentsDir.path),
      );
    }).toList();
  }

  /// Get attachment by ID
  Future<AttachmentModel?> getAttachmentById(String id) async {
    final db = await _dbManager.database;
    final rows = await db.query(
      DatabaseTables.attachments,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    if (kIsWeb) return AttachmentModel.fromMap(rows.first);
    final attachmentsDir = await getAttachmentsDirectory();
    final model = AttachmentModel.fromMap(rows.first);
    if (model.fileData != null) return model;
    return model.copyWith(
      filePath: _resolveFullPath(model.filePath, attachmentsDir.path),
    );
  }

  /// Insert an attachment record into SQLite
  Future<AttachmentModel> addAttachment(AttachmentModel attachment) async {
    if ((attachment.transactionId == null ||
            attachment.transactionId!.trim().isEmpty) &&
        (attachment.accountId == null ||
            attachment.accountId!.trim().isEmpty)) {
      throw ArgumentError(
        'An attachment must belong to a transaction or account.',
      );
    }
    if (attachment.fileData != null) {
      _validateFileBytes(
        fileName: attachment.fileName,
        bytes: attachment.fileData!,
      );
      final db = await _dbManager.database;
      final storedAttachment = attachment.copyWith(
        filePath: 'web:${attachment.id}',
        fileSize: attachment.fileData!.length,
      );
      await db.insert(
        DatabaseTables.attachments,
        storedAttachment.toMap(),
        conflictAlgorithm: ConflictAlgorithm.fail,
      );
      return storedAttachment;
    }
    if (kIsWeb) {
      throw ArgumentError('Attachment bytes are required on the web.');
    }
    final attachmentsDir = await getAttachmentsDirectory();
    final fullPath = _managedPath(attachment.filePath, attachmentsDir.path);
    if (fullPath == null) {
      throw ArgumentError(
        'Attachment files must be stored in app-owned storage.',
      );
    }
    final managedFile = File(fullPath);
    if (!await managedFile.exists()) {
      throw FileSystemException(
        'Managed attachment file was not found.',
        fullPath,
      );
    }
    final size = await managedFile.length();
    if (size <= 0 || size > maxAttachmentSizeBytes) {
      throw ArgumentError('Managed attachment file size is invalid.');
    }
    final db = await _dbManager.database;
    final storedAttachment = attachment.copyWith(
      filePath: p.relative(fullPath, from: p.normalize(attachmentsDir.path)),
    );
    await db.insert(
      DatabaseTables.attachments,
      storedAttachment.toMap(),
      conflictAlgorithm: ConflictAlgorithm.fail,
    );
    return attachment.copyWith(filePath: fullPath);
  }

  Future<void> validateSourceFile({
    required String sourcePath,
    required String fileName,
  }) async {
    if (sourcePath.trim().isEmpty) {
      throw ArgumentError('A local file path is required.');
    }
    final extension = p.extension(fileName).replaceFirst('.', '').toLowerCase();
    if (!supportedExtensions.contains(extension)) {
      throw ArgumentError('This file type is not supported.');
    }
    final file = File(sourcePath);
    if (!await file.exists()) {
      throw FileSystemException(
        'Selected attachment was not found.',
        sourcePath,
      );
    }
    final size = await file.length();
    if (size <= 0) throw ArgumentError('Empty files cannot be attached.');
    if (size > maxAttachmentSizeBytes) {
      throw ArgumentError('Attachments must be no larger than 10 MB.');
    }
  }

  void validateFileBytes({
    required Uint8List bytes,
    required String fileName,
  }) {
    _validateFileBytes(fileName: fileName, bytes: bytes);
  }

  Future<AttachmentModel> saveAttachmentBytes({
    required String transactionId,
    required String fileName,
    required Uint8List bytes,
    String? fileType,
  }) async {
    _validateFileBytes(fileName: fileName, bytes: bytes);
    if (transactionId.trim().isEmpty) {
      throw ArgumentError('A transaction is required for this attachment.');
    }
    final db = await _dbManager.database;
    final transactionRows = await db.query(
      DatabaseTables.transactions,
      columns: ['id'],
      where: 'id = ? AND is_deleted = 0',
      whereArgs: [transactionId],
      limit: 1,
    );
    if (transactionRows.isEmpty) {
      throw StateError('Transaction not found for this attachment.');
    }
    final cleanFileName = _sanitizeFileName(fileName);
    final detectedType = _detectMimeType(cleanFileName);
    if (fileType != null &&
        fileType.trim().isNotEmpty &&
        fileType != detectedType) {
      throw ArgumentError('Attachment type does not match its file extension.');
    }
    final attachment = AttachmentModel(
      id: _uuid.v4(),
      transactionId: transactionId,
      fileName: cleanFileName,
      filePath: 'web:pending',
      fileType: detectedType,
      fileSize: bytes.length,
      uploadedAt: DateTime.now(),
      fileData: bytes,
    );
    return addAttachment(attachment);
  }

  /// Copies an external file into the app's persistent attachments folder and records it in SQLite
  Future<AttachmentModel> copyAndSaveAttachment({
    required String transactionId,
    String? sourcePath,
    Uint8List? fileBytes,
    required String fileName,
    int? fileSize,
    String? fileType,
  }) async {
    if (fileBytes != null) {
      return saveAttachmentBytes(
        transactionId: transactionId,
        fileName: fileName,
        bytes: fileBytes,
        fileType: fileType,
      );
    }
    if (kIsWeb || sourcePath == null) {
      throw ArgumentError('Attachment bytes are required on the web.');
    }
    await validateSourceFile(sourcePath: sourcePath, fileName: fileName);
    if (transactionId.trim().isEmpty) {
      throw ArgumentError('A transaction is required for this attachment.');
    }
    final db = await _dbManager.database;
    final transactionRows = await db.query(
      DatabaseTables.transactions,
      columns: ['id'],
      where: 'id = ? AND is_deleted = 0',
      whereArgs: [transactionId],
      limit: 1,
    );
    if (transactionRows.isEmpty) {
      throw StateError('Transaction not found for this attachment.');
    }

    final sourceFile = File(sourcePath);
    final attachmentsDir = await getAttachmentsDirectory();
    final cleanFileName = _sanitizeFileName(fileName);
    final ext = p.extension(cleanFileName);
    final detectedType = _detectMimeType(cleanFileName);
    if (detectedType == 'application/octet-stream') {
      throw ArgumentError('This file type is not supported.');
    }
    if (fileType != null &&
        fileType.trim().isNotEmpty &&
        fileType != detectedType) {
      throw ArgumentError('Attachment type does not match its file extension.');
    }
    final id = _uuid.v4();
    final destPath = p.join(attachmentsDir.path, '$id$ext');
    final temporaryPath = p.join(attachmentsDir.path, '.$id.tmp');
    final actualSize = await sourceFile.length();
    final attachment = AttachmentModel(
      id: id,
      transactionId: transactionId,
      fileName: cleanFileName,
      filePath: p.basename(destPath),
      fileType: detectedType,
      fileSize: actualSize,
      uploadedAt: DateTime.now(),
    );

    try {
      await sourceFile.copy(temporaryPath);
      await File(temporaryPath).rename(destPath);
      return await addAttachment(attachment);
    } catch (_) {
      final temporaryFile = File(temporaryPath);
      if (await temporaryFile.exists()) await temporaryFile.delete();
      final destinationFile = File(destPath);
      if (await destinationFile.exists()) await destinationFile.delete();
      rethrow;
    }
  }

  /// Delete an attachment record and remove the file from storage
  Future<void> deleteAttachment(String attachmentId) async {
    final db = await _dbManager.database;
    final rows = await db.query(
      DatabaseTables.attachments,
      where: 'id = ?',
      whereArgs: [attachmentId],
      limit: 1,
    );

    if (rows.isEmpty) return;
    final model = AttachmentModel.fromMap(rows.first);
    if (kIsWeb || model.fileData != null) {
      await db.delete(
        DatabaseTables.attachments,
        where: 'id = ?',
        whereArgs: [attachmentId],
      );
      return;
    }
    final attachmentsDir = await getAttachmentsDirectory();
    final fullPath = _managedPath(model.filePath, attachmentsDir.path);
    final sharedRows = fullPath == null
        ? const <Map<String, Object?>>[]
        : await db.query(
            DatabaseTables.attachments,
            columns: ['id'],
            where: 'file_path = ? AND id != ?',
            whereArgs: [model.filePath, attachmentId],
            limit: 1,
          );
    final file = fullPath == null || sharedRows.isNotEmpty
        ? null
        : File(fullPath);
    final tombstonePath = file == null
        ? null
        : p.join(attachmentsDir.path, '.${_uuid.v4()}.deleting');
    if (file != null && await file.exists()) {
      await file.rename(tombstonePath!);
    }

    try {
      await db.delete(
        DatabaseTables.attachments,
        where: 'id = ?',
        whereArgs: [attachmentId],
      );
    } catch (_) {
      final tombstone = tombstonePath == null ? null : File(tombstonePath);
      if (tombstone != null && await tombstone.exists()) {
        await tombstone.rename(fullPath!);
      }
      rethrow;
    }
    final tombstone = tombstonePath == null ? null : File(tombstonePath);
    if (tombstone != null && await tombstone.exists()) {
      await tombstone.delete();
    }
  }

  /// Delete all attachments and files for a transaction
  Future<void> deleteAllForTransaction(String transactionId) async {
    final attachments = await getAttachmentsByTransaction(transactionId);
    for (final attachment in attachments) {
      await deleteAttachment(attachment.id);
    }
  }

  /// Exports an attachment by copying it to the given destination path
  Future<bool> exportAttachment({
    required AttachmentModel attachment,
    required String destinationPath,
  }) async {
    if (kIsWeb || attachment.fileData != null) {
      throw UnsupportedError(
        'Use the attachment preview to download this attachment.',
      );
    }
    final source = File(attachment.filePath);
    if (!await source.exists()) {
      throw FileSystemException(
        'Attachment file was not found.',
        attachment.filePath,
      );
    }
    final destination = File(destinationPath);
    if (p.equals(
      p.normalize(p.absolute(source.path)),
      p.normalize(p.absolute(destination.path)),
    )) {
      throw ArgumentError('Choose a different export location.');
    }
    await destination.parent.create(recursive: true);
    await destination.create(exclusive: true);
    try {
      final sink = destination.openWrite(mode: FileMode.writeOnlyAppend);
      await sink.addStream(source.openRead());
      await sink.flush();
      await sink.close();
      return true;
    } catch (_) {
      if (await destination.exists()) await destination.delete();
      rethrow;
    }
  }

  /// Computes the SHA-256 checksum of an attachment file
  Future<String?> getSha256Checksum(AttachmentModel attachment) async {
    if (attachment.fileData != null) {
      if (attachment.fileData!.length > maxAttachmentSizeBytes) {
        throw ArgumentError('Attachment is too large to checksum safely.');
      }
      return sha256.convert(attachment.fileData!).toString();
    }
    if (kIsWeb) {
      throw FileSystemException(
        'Attachment file is unavailable.',
        attachment.filePath,
      );
    }
    final file = File(attachment.filePath);
    if (!await file.exists()) {
      throw FileSystemException(
        'Attachment file was not found.',
        attachment.filePath,
      );
    }
    final size = await file.length();
    if (size > maxAttachmentSizeBytes) {
      throw ArgumentError('Attachment is too large to checksum safely.');
    }
    return sha256.convert(await file.readAsBytes()).toString();
  }

  void _validateFileBytes({
    required String fileName,
    required Uint8List bytes,
  }) {
    _sanitizeFileName(fileName);
    final extension = p.extension(fileName).replaceFirst('.', '').toLowerCase();
    if (!supportedExtensions.contains(extension)) {
      throw ArgumentError('This file type is not supported.');
    }
    if (bytes.isEmpty) throw ArgumentError('Empty files cannot be attached.');
    if (bytes.length > maxAttachmentSizeBytes) {
      throw ArgumentError('Attachments must be no larger than 10 MB.');
    }
  }

  String _resolveFullPath(String storedPath, String rootPath) {
    return _managedPath(storedPath, rootPath) ?? '';
  }

  String? _managedPath(String storedPath, String rootPath) {
    if (storedPath.trim().isEmpty) return null;
    final normalizedRoot = p.normalize(p.absolute(rootPath));
    final segments = p.split(storedPath);
    final candidate = p.isAbsolute(storedPath)
        ? p.normalize(storedPath)
        : p.normalize(
            segments.isNotEmpty && segments.first == 'attachments'
                ? p.join(p.dirname(normalizedRoot), storedPath)
                : p.join(normalizedRoot, storedPath),
          );
    if (!p.isWithin(normalizedRoot, candidate)) return null;
    return candidate;
  }

  String _sanitizeFileName(String fileName) {
    final baseName = p.basename(fileName.replaceAll('\\', '/')).trim();
    final sanitized = baseName
        .replaceAll(RegExp(r'[\x00-\x1F<>:"/\\|?*]'), '_')
        .trim();
    if (sanitized.isEmpty || sanitized == '.' || sanitized == '..') {
      throw ArgumentError('Attachment file name is invalid.');
    }
    return sanitized;
  }

  /// Detect basic MIME type from file extension
  String _detectMimeType(String fileName) {
    final ext = p.extension(fileName).toLowerCase();
    switch (ext) {
      case '.jpg':
      case '.jpeg':
        return 'image/jpeg';
      case '.png':
        return 'image/png';
      case '.webp':
        return 'image/webp';
      case '.gif':
        return 'image/gif';
      case '.bmp':
        return 'image/bmp';
      case '.pdf':
        return 'application/pdf';
      case '.txt':
        return 'text/plain';
      case '.csv':
        return 'text/csv';
      case '.json':
        return 'application/json';
      case '.doc':
        return 'application/msword';
      case '.docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case '.xls':
        return 'application/vnd.ms-excel';
      case '.xlsx':
        return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      default:
        return 'application/octet-stream';
    }
  }
}
