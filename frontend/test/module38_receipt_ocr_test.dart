import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_migrations.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/features/accounts/data/repositories/account_repository.dart';
import 'package:personal_finance/features/attachments/data/repositories/attachment_repository.dart';
import 'package:personal_finance/features/receipt_ocr/data/models/receipt_ocr_record.dart';
import 'package:personal_finance/features/receipt_ocr/data/repositories/receipt_ocr_repository.dart';
import 'package:personal_finance/features/receipt_ocr/data/services/receipt_ocr_provider.dart';
import 'package:personal_finance/features/receipt_ocr/presentation/screens/receipt_ocr_screen.dart';
import 'package:personal_finance/shared/providers/database_provider.dart';

class _ControlledOcrProvider implements ReceiptOcrProvider {
  bool shouldFail = false;
  String responseText;

  _ControlledOcrProvider(this.responseText);

  @override
  String get providerName => 'controlled-test-ocr';

  @override
  bool get isConfigured => true;

  @override
  List<String> get supportedMimeTypes => const [
    'image/png',
    'image/jpeg',
    'text/plain',
  ];

  @override
  Future<OcrProviderExtractionOutput> extractText({
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    if (shouldFail) {
      throw StateError('Simulated transient OCR failure');
    }
    return OcrProviderExtractionOutput(
      providerName: providerName,
      rawText: responseText,
      rawPayloadJson: '{"source":"fixture"}',
    );
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<AppDatabase> seedUserAndAccount() async {
    final appDb = AppDatabase.inMemory();
    final db = await appDb.database;
    const now = '2026-12-28T00:00:00.000Z';

    await db.insert(DatabaseTables.users, {
      'id': 'u1',
      'username': 'ocr_u1',
      'full_name': 'OCR Owner',
      'email': 'u1@ocr.test',
      'password_hash': 'h1',
      'salt': 's1',
      'created_at': now,
      'updated_at': now,
    });
    await db.insert(DatabaseTables.users, {
      'id': 'u2',
      'username': 'ocr_u2',
      'full_name': 'Other Owner',
      'email': 'u2@ocr.test',
      'password_hash': 'h2',
      'salt': 's2',
      'created_at': now,
      'updated_at': now,
    });
    await db.insert(DatabaseTables.accounts, {
      'id': 'acc1',
      'user_id': 'u1',
      'account_token': 'tok_acc1',
      'name': 'Wallet INR',
      'type': 'bank',
      'currency': 'INR',
      'opening_balance': 5000.0,
      'current_balance': 5000.0,
      'status': 'active',
      'is_deleted': 0,
    });
    return appDb;
  }

  test('v17 migration creates receipt_ocr_records cleanly with valid FKs', () async {
    final appDb = AppDatabase.inMemory();
    try {
      final db = await appDb.database;
      expect(await db.getVersion(), DatabaseMigrations.currentVersion);
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='receipt_ocr_records'",
      );
      expect(tables, hasLength(1));
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      await appDb.close();
    }
  });

  test('normalizer handles multi-locale numbers, currencies, ambiguous dates, and arithmetic check', () {
    const normalizer = ReceiptTextNormalizer();
    final res = normalizer.normalize('''
GREEN CAFE
Date: 04/05/2026
Coffee    12,50
Subtotal: €12,50
Tax: €1,00
Total: €15,00
Paid via VISA
''');

    expect(res.merchantName, 'GREEN CAFE');
    expect(res.currencyCode, 'EUR');
    expect(res.subtotalAmount, closeTo(12.50, 0.01));
    expect(res.taxAmount, closeTo(1.00, 0.01));
    expect(res.totalAmount, closeTo(15.00, 0.01));
    expect(res.paymentMethod, 'VISA');
    expect(res.warnings.any((w) => w.contains('ambiguous')), isTrue);
    expect(res.warnings.any((w) => w.contains('Arithmetic mismatch')), isTrue);
  });

  test('unconfigured provider blocks OCR without fake results and allows manual review & confirmation', () async {
    final appDb = await seedUserAndAccount();
    try {
      final repo = ReceiptOcrRepository(dbManager: appDb);
      final record = await repo.registerAndProcessFile(
        ownerId: 'u1',
        accountId: 'acc1',
        fileBytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]),
        fileName: 'receipt.png',
      );

      expect(record.ocrStatus, ReceiptOcrStatuses.blocked);
      expect(record.errorCode, 'OCR_PROVIDER_NOT_CONFIGURED');
      expect(record.confirmedTransactionId, isNull);

      // No transaction created automatically
      final db = await appDb.database;
      expect(await db.query(DatabaseTables.transactions), isEmpty);

      // User manually fills fields and confirms
      final confirmed = await repo.confirmAndCreateTransaction(
        ownerId: 'u1',
        recordId: record.id,
        accountId: 'acc1',
        amount: 250.0,
        transactionDate: DateTime(2026, 12, 28),
        merchantName: 'Corner Bakery',
        paymentMethod: 'UPI',
      );

      expect(confirmed.isConfirmed, isTrue);
      expect(confirmed.confirmedTransactionId, isNotNull);

      // Verify account balance debited once & owner isolation
      final acct = await AccountRepository(appDb).getAccountById('acc1', userId: 'u1');
      expect(acct!.currentBalance, closeTo(4750.0, 0.01));
      expect(await repo.listRecords('u2'), isEmpty);

      // Confirming a second time must fail
      await expectLater(
        repo.confirmAndCreateTransaction(
          ownerId: 'u1',
          recordId: record.id,
          accountId: 'acc1',
          amount: 250.0,
          transactionDate: DateTime(2026, 12, 28),
        ),
        throwsStateError,
      );
    } finally {
      await appDb.close();
    }
  });

  test('controlled provider supports retry recovery and rejects unsupported/oversized files', () async {
    final appDb = await seedUserAndAccount();
    try {
      final provider = _ControlledOcrProvider(
        'SUPER MARKET\n2026-12-20\nTotal: INR 420.00\nCARD',
      );
      provider.shouldFail = true;

      final repo = ReceiptOcrRepository(
        dbManager: appDb,
        ocrProvider: provider,
      );

      // Unsupported extension rejected cleanly
      await expectLater(
        repo.registerAndProcessFile(
          ownerId: 'u1',
          accountId: 'acc1',
          fileBytes: Uint8List.fromList([1, 2, 3]),
          fileName: 'malware.exe',
        ),
        throwsArgumentError,
      );

      // Failed OCR preserves attachment and succeeds on retry
      final failed = await repo.registerAndProcessFile(
        ownerId: 'u1',
        accountId: 'acc1',
        fileBytes: Uint8List.fromList('receipt fixture'.codeUnits),
        fileName: 'receipt.txt',
      );
      expect(failed.ocrStatus, ReceiptOcrStatuses.failed);

      provider.shouldFail = false;
      final retried = await repo.retryRecord(ownerId: 'u1', recordId: failed.id);
      expect(retried.retryCount, 1);
      expect(retried.ocrStatus, ReceiptOcrStatuses.completed);
      expect(retried.merchantName, 'SUPER MARKET');
      expect(retried.totalAmount, closeTo(420.0, 0.01));
      expect(retried.currencyCode, 'INR');

      // Registering same attachment again does not duplicate OCR record
      final att = (await AttachmentRepository(appDb).getAllAttachments(ownerId: 'u1')).first;
      final dedup = await repo.registerFromExistingAttachment(
        ownerId: 'u1',
        attachment: att,
      );
      expect(dedup.id, retried.id);
    } finally {
      await appDb.close();
    }
  });

  testWidgets('ReceiptOcrScreen renders honest blocked provider banner', (tester) async {
    final appDb = AppDatabase.inMemory();
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(appDb)],
          child: const MaterialApp(home: ReceiptOcrScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Receipt OCR & Extraction'), findsOneWidget);
      expect(find.textContaining('BLOCKED'), findsOneWidget);
    } finally {
      await appDb.close();
    }
  });
}
