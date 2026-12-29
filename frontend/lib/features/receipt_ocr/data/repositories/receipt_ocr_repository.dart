import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../attachments/data/models/attachment.dart';
import '../../../attachments/data/repositories/attachment_repository.dart';
import '../../../transactions/data/models/transaction.dart';
import '../../../transactions/data/repositories/transaction_repository.dart';
import '../models/receipt_ocr_record.dart';
import '../services/receipt_ocr_provider.dart';

class ReceiptOcrRepository {
  final AppDatabase _dbManager;
  final AttachmentRepository _attachments;
  final TransactionRepository _transactions;
  final ReceiptOcrProvider _ocrProvider;
  final ReceiptTextNormalizer _normalizer;
  final _uuid = const Uuid();

  ReceiptOcrRepository({
    AppDatabase? dbManager,
    AttachmentRepository? attachmentRepository,
    TransactionRepository? transactionRepository,
    ReceiptOcrProvider? ocrProvider,
    this._normalizer = const ReceiptTextNormalizer(),
  }) : _dbManager = dbManager ?? AppDatabase.instance,
       _attachments = attachmentRepository ?? AttachmentRepository(dbManager),
       _transactions =
           transactionRepository ?? TransactionRepository(dbManager),
       _ocrProvider =
           ocrProvider ?? const UnconfiguredLocalReceiptOcrProvider();

  bool get isOcrProviderConfigured => _ocrProvider.isConfigured;
  String get ocrProviderName => _ocrProvider.providerName;

  Future<List<ReceiptOcrRecord>> listRecords(String ownerId) async {
    final db = await _dbManager.database;
    final rows = await db.query(
      DatabaseTables.receiptOcrRecords,
      where: 'owner_id = ?',
      whereArgs: [ownerId],
      orderBy: 'created_at DESC',
    );
    return rows.map(ReceiptOcrRecord.fromMap).toList();
  }

  Future<ReceiptOcrRecord?> getRecord(String ownerId, String id) async {
    final db = await _dbManager.database;
    final rows = await db.query(
      DatabaseTables.receiptOcrRecords,
      where: 'id = ? AND owner_id = ?',
      whereArgs: [id, ownerId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ReceiptOcrRecord.fromMap(rows.first);
  }

  Future<ReceiptOcrRecord> registerAndProcessFile({
    required String ownerId,
    required String accountId,
    String? sourcePath,
    Uint8List? fileBytes,
    required String fileName,
    String? fileType,
    String? idempotencyKey,
  }) async {
    final attachment = await _attachments.copyAndSaveReceiptAttachment(
      accountId: accountId,
      ownerId: ownerId,
      sourcePath: sourcePath,
      fileBytes: fileBytes,
      fileName: fileName,
      fileType: fileType,
    );
    return registerFromExistingAttachment(
      ownerId: ownerId,
      attachment: attachment,
      accountId: accountId,
      idempotencyKey: idempotencyKey,
    );
  }

  Future<ReceiptOcrRecord> registerFromExistingAttachment({
    required String ownerId,
    required AttachmentModel attachment,
    String? accountId,
    String? idempotencyKey,
  }) async {
    if (!_ocrProvider.supportedMimeTypes.contains(
      attachment.fileType.toLowerCase(),
    )) {
      throw ArgumentError(
        'Unsupported attachment type for receipt OCR: ${attachment.fileType}',
      );
    }

    final db = await _dbManager.database;
    final existing = await db.query(
      DatabaseTables.receiptOcrRecords,
      where: 'owner_id = ? AND attachment_id = ?',
      whereArgs: [ownerId, attachment.id],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      return ReceiptOcrRecord.fromMap(existing.first);
    }

    final now = DateTime.now().toUtc().toIso8601String();
    final id = _uuid.v4();
    await db.insert(DatabaseTables.receiptOcrRecords, {
      'id': id,
      'owner_id': ownerId,
      'attachment_id': attachment.id,
      'account_id': accountId ?? attachment.accountId,
      'confirmed_transaction_id': null,
      'provider_name': _ocrProvider.providerName,
      'ocr_status': ReceiptOcrStatuses.pending,
      'review_status': ReceiptReviewStatuses.unreviewed,
      'retry_count': 0,
      'idempotency_key': idempotencyKey,
      'sync_status': 'local_only',
      'created_at': now,
      'updated_at': now,
    });

    return processRecord(ownerId: ownerId, recordId: id);
  }

  Future<ReceiptOcrRecord> retryRecord({
    required String ownerId,
    required String recordId,
  }) async {
    final existing = await getRecord(ownerId, recordId);
    if (existing == null) {
      throw StateError('Receipt OCR record not found.');
    }
    if (existing.isConfirmed) {
      throw StateError('Confirmed receipts cannot be re-processed.');
    }
    final db = await _dbManager.database;
    await db.update(
      DatabaseTables.receiptOcrRecords,
      {
        'retry_count': existing.retryCount + 1,
        'ocr_status': ReceiptOcrStatuses.pending,
        'error_code': null,
        'error_message': null,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ? AND owner_id = ?',
      whereArgs: [recordId, ownerId],
    );
    return processRecord(ownerId: ownerId, recordId: recordId);
  }

  Future<ReceiptOcrRecord> processRecord({
    required String ownerId,
    required String recordId,
  }) async {
    final record = await getRecord(ownerId, recordId);
    if (record == null) {
      throw StateError('Receipt OCR record not found.');
    }
    final db = await _dbManager.database;
    await db.update(
      DatabaseTables.receiptOcrRecords,
      {
        'ocr_status': ReceiptOcrStatuses.processing,
        'provider_name': _ocrProvider.providerName,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ? AND owner_id = ?',
      whereArgs: [recordId, ownerId],
    );

    final attachment = await _attachments.getAttachmentById(
      record.attachmentId,
      ownerId: ownerId,
    );
    if (attachment == null) {
      return _markFailed(
        db,
        ownerId: ownerId,
        recordId: recordId,
        status: ReceiptOcrStatuses.failed,
        errorCode: 'ATTACHMENT_NOT_FOUND',
        errorMessage: 'Original receipt attachment is missing or inaccessible.',
      );
    }

    try {
      final bytes = await _readAttachmentBytes(attachment);
      final raw = await _ocrProvider.extractText(
        fileName: attachment.fileName,
        mimeType: attachment.fileType,
        bytes: bytes,
      );
      final normalized = _normalizer.normalize(raw.rawText);
      final now = DateTime.now().toUtc().toIso8601String();
      await db.update(
        DatabaseTables.receiptOcrRecords,
        {
          'ocr_status': ReceiptOcrStatuses.completed,
          'provider_name': raw.providerName,
          'raw_ocr_text': raw.rawText,
          'raw_provider_payload_json': raw.rawPayloadJson,
          'merchant_name': normalized.merchantName,
          'receipt_date_time': normalized.receiptDateTime,
          'currency_code': normalized.currencyCode,
          'total_amount': normalized.totalAmount,
          'subtotal_amount': normalized.subtotalAmount,
          'tax_amount': normalized.taxAmount,
          'discount_amount': normalized.discountAmount,
          'payment_method': normalized.paymentMethod,
          'line_items_json': jsonEncode(
            normalized.lineItems.map((e) => e.toJson()).toList(),
          ),
          'field_confidence_json': jsonEncode(normalized.confidence),
          'warnings_json': jsonEncode(normalized.warnings),
          'error_code': null,
          'error_message': null,
          'processed_at': now,
          'updated_at': now,
        },
        where: 'id = ? AND owner_id = ?',
        whereArgs: [recordId, ownerId],
      );
      return (await getRecord(ownerId, recordId))!;
    } on OcrProviderBlockedException catch (blocked) {
      return _markFailed(
        db,
        ownerId: ownerId,
        recordId: recordId,
        status: ReceiptOcrStatuses.blocked,
        errorCode: blocked.errorCode,
        errorMessage: blocked.message,
      );
    } catch (e) {
      return _markFailed(
        db,
        ownerId: ownerId,
        recordId: recordId,
        status: ReceiptOcrStatuses.failed,
        errorCode: 'OCR_PROCESSING_ERROR',
        errorMessage: e.toString(),
      );
    }
  }

  Future<ReceiptOcrRecord> saveReview({
    required String ownerId,
    required String recordId,
    String? accountId,
    String? merchantName,
    String? receiptDateTime,
    String? currencyCode,
    double? totalAmount,
    double? subtotalAmount,
    double? taxAmount,
    double? discountAmount,
    String? paymentMethod,
    bool reject = false,
  }) async {
    final existing = await getRecord(ownerId, recordId);
    if (existing == null) {
      throw StateError('Receipt OCR record not found.');
    }
    if (existing.isConfirmed) {
      throw StateError('Confirmed receipts cannot be edited.');
    }
    if (totalAmount != null && (totalAmount.isNaN || totalAmount < 0)) {
      throw ArgumentError('Total amount cannot be negative.');
    }

    final db = await _dbManager.database;
    await db.update(
      DatabaseTables.receiptOcrRecords,
      {
        if (accountId != null && accountId.isNotEmpty) 'account_id': accountId,
        'merchant_name': merchantName?.trim(),
        'receipt_date_time': receiptDateTime?.trim(),
        'currency_code': currencyCode?.trim().toUpperCase(),
        'total_amount': totalAmount,
        'subtotal_amount': subtotalAmount,
        'tax_amount': taxAmount,
        'discount_amount': discountAmount,
        'payment_method': paymentMethod?.trim(),
        'review_status': reject
            ? ReceiptReviewStatuses.rejected
            : ReceiptReviewStatuses.edited,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ? AND owner_id = ?',
      whereArgs: [recordId, ownerId],
    );
    return (await getRecord(ownerId, recordId))!;
  }

  /// Explicitly converts verified receipt fields into a canonical expense transaction.
  /// Atomic SQLite transaction prevents duplicate confirmation/transaction creation.
  Future<ReceiptOcrRecord> confirmAndCreateTransaction({
    required String ownerId,
    required String recordId,
    required String accountId,
    String? categoryId,
    required double amount,
    required DateTime transactionDate,
    String? merchantName,
    String? paymentMethod,
    String? description,
    String? notes,
  }) async {
    if (!amount.isFinite || amount <= 0) {
      throw ArgumentError('Transaction amount must be positive.');
    }
    final db = await _dbManager.database;
    final now = DateTime.now();

    await db.transaction((txn) async {
      final rows = await txn.query(
        DatabaseTables.receiptOcrRecords,
        where: 'id = ? AND owner_id = ?',
        whereArgs: [recordId, ownerId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('Receipt OCR record not found.');
      }
      final current = ReceiptOcrRecord.fromMap(rows.first);
      if (current.isConfirmed) {
        throw StateError(
          'This receipt has already been confirmed into transaction ${current.confirmedTransactionId}.',
        );
      }
      if (current.isRejected) {
        throw StateError(
          'Rejected receipts cannot be converted into transactions.',
        );
      }

      final txId = _uuid.v4();
      final resolvedDesc = (description?.trim().isNotEmpty == true)
          ? description!.trim()
          : ((merchantName?.trim().isNotEmpty == true)
                ? merchantName!.trim()
                : 'Receipt Expense');

      final tx = TransactionModel(
        id: txId,
        sourceAccountId: accountId,
        type: 'expense',
        categoryId: categoryId?.trim().isEmpty == true ? null : categoryId,
        amount: amount,
        date: transactionDate,
        description: resolvedDesc,
        payeePayer: merchantName?.trim().isEmpty == true
            ? null
            : merchantName?.trim(),
        paymentMethod: paymentMethod?.trim().isEmpty == true
            ? null
            : paymentMethod?.trim(),
        referenceNumber: 'OCR:$recordId',
        status: 'completed',
        notes: notes?.trim().isEmpty == true ? null : notes?.trim(),
        createdAt: now,
        updatedAt: now,
      );

      await _transactions.createTransactionInTransaction(txn, tx);

      // Link original attachment to the newly created transaction while keeping it intact
      await txn.update(
        DatabaseTables.attachments,
        {'transaction_id': txId},
        where: 'id = ?',
        whereArgs: [current.attachmentId],
      );

      await txn.update(
        DatabaseTables.receiptOcrRecords,
        {
          'account_id': accountId,
          'confirmed_transaction_id': txId,
          'review_status': ReceiptReviewStatuses.confirmed,
          'merchant_name': merchantName?.trim(),
          'total_amount': amount,
          'payment_method': paymentMethod?.trim(),
          'confirmed_at': now.toUtc().toIso8601String(),
          'updated_at': now.toUtc().toIso8601String(),
        },
        where: 'id = ? AND owner_id = ?',
        whereArgs: [recordId, ownerId],
      );
    });

    return (await getRecord(ownerId, recordId))!;
  }

  Future<Uint8List> _readAttachmentBytes(AttachmentModel attachment) async {
    if (attachment.fileData != null) {
      return attachment.fileData!;
    }
    if (kIsWeb || attachment.filePath.isEmpty) {
      throw StateError('Receipt binary content is unavailable.');
    }
    final file = File(attachment.filePath);
    if (!await file.exists()) {
      throw FileSystemException(
        'Receipt file does not exist on disk.',
        attachment.filePath,
      );
    }
    return file.readAsBytes();
  }

  Future<ReceiptOcrRecord> _markFailed(
    Database db, {
    required String ownerId,
    required String recordId,
    required String status,
    required String errorCode,
    required String errorMessage,
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await db.update(
      DatabaseTables.receiptOcrRecords,
      {
        'ocr_status': status,
        'error_code': errorCode,
        'error_message': errorMessage.length > 1000
            ? errorMessage.substring(0, 1000)
            : errorMessage,
        'sync_status': status == ReceiptOcrStatuses.blocked
            ? 'blocked'
            : 'local_only',
        'processed_at': now,
        'updated_at': now,
      },
      where: 'id = ? AND owner_id = ?',
      whereArgs: [recordId, ownerId],
    );
    return (await getRecord(ownerId, recordId))!;
  }
}
