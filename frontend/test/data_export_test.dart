// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_migrations.dart';
import 'package:personal_finance/features/accounts/data/models/account.dart';
import 'package:personal_finance/features/categories/data/models/category.dart';
import 'package:personal_finance/features/transactions/data/models/transaction.dart';
import 'package:personal_finance/features/accounts/data/repositories/account_repository.dart';
import 'package:personal_finance/features/categories/data/repositories/category_repository.dart';
import 'package:personal_finance/features/settings/data/repositories/settings_repository.dart';
import 'package:personal_finance/features/transactions/data/repositories/transaction_repository.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class FakePathProviderPlatform extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final Directory tempDir;
  FakePathProviderPlatform(this.tempDir);

  @override
  Future<String?> getApplicationDocumentsPath() async => tempDir.path;

  @override
  Future<String?> getDownloadsPath() async => tempDir.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase testDb;
  late AccountRepository accountRepo;
  late TransactionRepository txRepo;
  late CategoryRepository categoryRepo;
  late SettingsRepository settingsRepo;
  late Directory tempTestDir;

  setUp(() async {
    tempTestDir = Directory.systemTemp.createTempSync('pf_export_test_');
    PathProviderPlatform.instance = FakePathProviderPlatform(tempTestDir);

    testDb = AppDatabase.inMemory();
    accountRepo = AccountRepository(testDb);
    txRepo = TransactionRepository(testDb);
    categoryRepo = CategoryRepository(testDb);
    settingsRepo = SettingsRepository(testDb, txRepo);

    // Setup initial data
    await categoryRepo.createCategory(const Category(
      id: 'cat_groceries',
      name: 'Groceries',
      type: 'expense',
      icon: 'shopping_cart',
      color: '0xFF10B981',
    ));
    await categoryRepo.createCategory(const Category(
      id: 'cat_salary',
      name: 'Salary',
      type: 'income',
      icon: 'work',
      color: '0xFF10B981',
    ));

    await accountRepo.createAccount(const Account(
      id: 'acc_checking',
      name: 'Checking Account',
      type: 'checking',
      openingBalance: 5000.0,
      currentBalance: 5000.0,
      currency: 'INR',
    ));

    await accountRepo.createAccount(const Account(
      id: 'acc_savings',
      name: 'High Yield Savings',
      type: 'savings',
      openingBalance: 20000.0,
      currentBalance: 20000.0,
      currency: 'INR',
    ));

    // Add transactions
    await txRepo.createTransaction(TransactionModel(
      id: 'tx_1',
      sourceAccountId: 'acc_checking',
      categoryId: 'cat_groceries',
      type: 'expense',
      amount: 150.0,
      date: DateTime(2026, 3, 10, 10, 0),
      description: 'Supermarket weekly run',
      paymentMethod: 'Debit Card',
      referenceNumber: 'REF-001',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ));

    await txRepo.createTransaction(TransactionModel(
      id: 'tx_2',
      sourceAccountId: 'acc_checking',
      categoryId: 'cat_salary',
      type: 'income',
      amount: 4000.0,
      date: DateTime(2026, 3, 1, 9, 0),
      description: 'March Monthly Salary',
      paymentMethod: 'Direct Deposit',
      referenceNumber: 'REF-002',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ));

    await txRepo.createTransaction(TransactionModel(
      id: 'tx_3',
      sourceAccountId: 'acc_savings',
      type: 'income',
      amount: 250.0,
      date: DateTime(2026, 2, 15, 12, 0),
      description: 'Interest Credit',
      paymentMethod: 'Bank Credit',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ));
  });

  tearDown(() async {
    await testDb.close();
    if (tempTestDir.existsSync()) {
      tempTestDir.deleteSync(recursive: true);
    }
  });

  group('Data Export Tests', () {
    test('exportTransactionsCsv includes expected CSV headers and all records when unfiltered', () async {
      final csvString = await settingsRepo.exportTransactionsCsv();
      final rows = csv.decode(csvString);

      expect(rows.length, 4); // 1 header row + 3 data rows
      final headers = rows.first.map((e) => e.toString()).toList();
      expect(headers, contains('Date'));
      expect(headers, contains('Type'));
      expect(headers, contains('Amount'));
      expect(headers, contains('Category'));
      expect(headers, contains('Source Account'));
      expect(headers, contains('Description'));
      expect(headers, contains('Payment Method'));
      expect(headers, contains('Reference Number'));
    });

    test('exportTransactionsCsv filters properly by account ID', () async {
      final checkingCsv = await settingsRepo.exportTransactionsCsv(accountId: 'acc_checking');
      final rows = csv.decode(checkingCsv);

      expect(rows.length, 3); // 1 header + 2 checking transactions
      // Data rows should only belong to Checking Account (column index 5: Source Account)
      for (int i = 1; i < rows.length; i++) {
        expect(rows[i][5], 'Checking Account');
      }

      final savingsCsv = await settingsRepo.exportTransactionsCsv(accountId: 'acc_savings');
      final savingsRows = csv.decode(savingsCsv);
      expect(savingsRows.length, 2); // 1 header + 1 savings transaction
      expect(savingsRows[1][5], 'High Yield Savings');
    });

    test('exportTransactionsCsv filters properly by date range', () async {
      final marchCsv = await settingsRepo.exportTransactionsCsv(
        startDate: DateTime(2026, 3, 1),
        endDate: DateTime(2026, 3, 31, 23, 59),
      );
      final rows = csv.decode(marchCsv);

      // Only tx_1 and tx_2 were in March
      expect(rows.length, 3); // 1 header + 2 transactions

      final februaryCsv = await settingsRepo.exportTransactionsCsv(
        startDate: DateTime(2026, 2, 1),
        endDate: DateTime(2026, 2, 28, 23, 59),
      );
      final febRows = csv.decode(februaryCsv);
      expect(febRows.length, 2); // 1 header + tx_3
      expect(febRows[1][8], 'Interest Credit');
    });

    test('exportFullBackupJson exports all financial entities with valid structure and metadata', () async {
      final jsonString = await settingsRepo.exportFullBackupJson();
      final decoded = jsonDecode(jsonString) as Map<String, dynamic>;

      expect(decoded.containsKey('metadata'), isTrue);
      expect(decoded.containsKey('accounts'), isTrue);
      expect(decoded.containsKey('transactions'), isTrue);
      expect(decoded.containsKey('categories'), isTrue);
      expect(decoded.containsKey('budgets'), isTrue);

      final metadata = decoded['metadata'] as Map<String, dynamic>;
      expect(metadata['appName'], 'Personal Finance Ledger');
      expect(metadata['version'], 2);
      expect(metadata['format'], 'personal-finance-local-backup');
      expect(metadata['schemaVersion'], DatabaseMigrations.currentVersion);
      expect(metadata['sha256'], isA<String>());
      expect(decoded.containsKey('users'), isTrue);
      expect((decoded['accounts'] as List).first.containsKey('account_token'), isFalse);

      final counts = metadata['counts'] as Map<String, dynamic>;
      expect(counts['accounts'], 2);
      expect(counts['transactions'], 3);
      expect(counts['categories'], 2);

      final accountsList = decoded['accounts'] as List;
      expect(accountsList.length, 2);
      final transactionsList = decoded['transactions'] as List;
      expect(transactionsList.length, 3);
    });

    test('export embeds attachment content and records its checksum', () async {
      final attachmentFile = File('${tempTestDir.path}/receipt.txt');
      await attachmentFile.writeAsString('offline receipt bytes');
      final db = await testDb.database;
      await db.insert('attachments', {
        'id': 'attachment_test',
        'transaction_id': 'tx_1',
        'account_id': 'acc_checking',
        'file_name': 'receipt.txt',
        'file_path': attachmentFile.path,
        'file_data': Uint8List.fromList(utf8.encode('offline receipt bytes')),
        'file_type': 'text/plain',
        'file_size': 20,
        'uploaded_at': DateTime.now().toIso8601String(),
      });

      final backup = jsonDecode(await settingsRepo.exportFullBackupJson()) as Map<String, dynamic>;
      final attachment = (backup['attachments'] as List).single as Map<String, dynamic>;
      expect(utf8.decode(base64Decode(attachment['backupContentBase64'] as String)), 'offline receipt bytes');
      expect(attachment['backupContentSha256'], isA<String>());
      expect((attachment['file_path'] as String).startsWith('attachments/'), isTrue);

      await settingsRepo.importBackupJson(jsonEncode(backup));
      final restored = (await db.query('attachments', where: 'id = ?', whereArgs: ['attachment_test'])).single;
      final restoredFile = File(restored['file_path'] as String);
      expect(await restoredFile.readAsString(), 'offline receipt bytes');
    });

    test('corrupt backup is rejected before database rows change', () async {
      final decoded = jsonDecode(await settingsRepo.exportFullBackupJson()) as Map<String, dynamic>;
      (decoded['accounts'] as List).first['name'] = 'tampered';
      await expectLater(settingsRepo.importBackupJson(jsonEncode(decoded)), throwsFormatException);
      final accounts = await (await testDb.database).query('accounts');
      expect(accounts.length, 2);
      expect(accounts.first['name'], isNot('tampered'));
    });

    test('version two backup restores records in a database transaction', () async {
      final backup = await settingsRepo.exportFullBackupJson();
      final counts = await settingsRepo.importBackupJson(backup);
      expect(counts['accounts'], 2);
      expect(counts['transactions'], 3);
      expect((await (await testDb.database).query('accounts')).length, 2);
      expect((await (await testDb.database).query('transactions')).length, 3);
    });

    test('saveToFile writes content to file system via fallback directory in test environment', () async {
      final savedPath = await settingsRepo.saveToFile(
        content: 'Date,Type,Amount\n2026-03-10,expense,50.0',
        defaultFileName: 'statement_test.csv',
        fileExtension: 'csv',
        dialogTitle: 'Export CSV',
      );

      expect(savedPath, isNotNull);
      final savedFile = File(savedPath!);
      expect(savedFile.existsSync(), isTrue);
      final readContent = savedFile.readAsStringSync();
      expect(readContent.contains('2026-03-10,expense,50.0'), isTrue);
    });

    test('saveToFile never overwrites an existing file', () async {
      final firstPath = await settingsRepo.saveToFile(
        content: 'first', defaultFileName: 'same_name.json', fileExtension: 'json', dialogTitle: 'Save',
      );
      final secondPath = await settingsRepo.saveToFile(
        content: 'second', defaultFileName: 'same_name.json', fileExtension: 'json', dialogTitle: 'Save',
      );
      expect(firstPath, isNotNull);
      expect(secondPath, isNotNull);
      expect(secondPath, isNot(firstPath));
      expect(File(firstPath!).readAsStringSync(), 'first');
      expect(File(secondPath!).readAsStringSync(), 'second');
    });

    test('importTransactionsCsv parses rows and persists new transactions in SQLite', () async {
      const mockCsv = '''Date,Type,Amount,Category,Account,Target Account,Description,Payment Method,Reference
2026-03-15,expense,85.50,Groceries,Checking Account,,Organic Market,Card,REF-999
2026-03-16,income,500.00,Bonus,Checking Account,,Performance Award,Transfer,REF-1000''';

      final count = await settingsRepo.importTransactionsCsv(mockCsv, 'acc_checking');
      expect(count, 2);

      final allTxs = await txRepo.getTransactions(accountId: 'acc_checking');
      expect(allTxs.length, 4); // 2 existing + 2 newly imported
      final refNumbers = allTxs.map((t) => t.referenceNumber).toList();
      expect(refNumbers, contains('REF-999'));
      expect(refNumbers, contains('REF-1000'));
    });

    test('importBackupJson restores multiple entities in atomic transaction', () async {
      final backupData = {
        'metadata': {'appName': 'Personal Finance Ledger', 'version': 1},
        'accounts': [
          {
            'id': 'acc_imported_wallet',
            'name': 'Cash Wallet',
            'type': 'cash',
            'opening_balance': 350.0,
            'current_balance': 350.0,
            'currency': 'INR',
            'status': 'active',
            'is_deleted': 0,
          }
        ],
        'categories': [
          {
            'id': 'cat_imported_books',
            'name': 'Books & Learning',
            'type': 'expense',
            'icon': 'menu_book',
            'color': '0xFF3B82F6',
          }
        ],
        'transactions': [
          {
            'id': 'tx_imported_book',
            'source_account_id': 'acc_imported_wallet',
            'category_id': 'cat_imported_books',
            'type': 'expense',
            'amount': 45.0,
            'date': DateTime(2026, 3, 5).toIso8601String(),
            'description': 'Flutter Architecture Book',
            'created_at': DateTime.now().toIso8601String(),
            'updated_at': DateTime.now().toIso8601String(),
            'is_deleted': 0,
          }
        ],
        'budgets': [],
        'recurringTransactions': [],
        'loans': [],
        'financialGoals': [],
        'settings': [],
      };

      final jsonString = jsonEncode(backupData);
      final importStats = await settingsRepo.importBackupJson(jsonString);

      expect(importStats['accounts'], 1);
      expect(importStats['transactions'], 1);

      final walletAcc = await accountRepo.getAccountById('acc_imported_wallet');
      expect(walletAcc, isNotNull);
      expect(walletAcc!.name, 'Cash Wallet');

      final allCats = await categoryRepo.getAllCategories();
      final importedCat = allCats.firstWhere((c) => c.id == 'cat_imported_books');
      expect(importedCat.name, 'Books & Learning');

      final allTxs = await txRepo.getTransactions(accountId: 'acc_imported_wallet');
      final importedTx = allTxs.firstWhere((t) => t.id == 'tx_imported_book');
      expect(importedTx.description, 'Flutter Architecture Book');
    });

    test('importBackupJson succeeds when accounts reference user_id foreign key in users table', () async {
      final backupData = {
        'users': [
          {
            'id': '3a032e81-a02d-431a-8aa3-3f1d4f7cc8be',
            'username': 'testuser',
            'email': 'test@example.com',
            'full_name': 'Test User',
            'password_hash': 'hash123',
            'salt': 'salt123',
            'created_at': DateTime.now().toIso8601String(),
            'updated_at': DateTime.now().toIso8601String(),
          }
        ],
        'accounts': [
          {
            'id': '7ecff834-bc64-4578-bc68-cdd2200b6104',
            'user_id': '3a032e81-a02d-431a-8aa3-3f1d4f7cc8be',
            'name': 'Cash',
            'type': 'Cash',
            'opening_balance': 5000.0,
            'current_balance': 572800.0,
            'currency': 'INR',
            'status': 'active',
            'is_deleted': 0,
          }
        ],
      };

      final jsonString = jsonEncode(backupData);
      final importStats = await settingsRepo.importBackupJson(jsonString);

      expect(importStats['accounts'], 1);
      final restoredAcc = await accountRepo.getAccountById('7ecff834-bc64-4578-bc68-cdd2200b6104');
      expect(restoredAcc, isNotNull);
      expect(restoredAcc!.userId, '3a032e81-a02d-431a-8aa3-3f1d4f7cc8be');
    });

    test('importBackupJson succeeds when PC backup contains attachment_path or unrecognised columns in transactions', () async {
      final pcBackupData = {
        'accounts': [
          {
            'id': '416bf4e7-b2e7-4faa-b6e5-e74515747dd6',
            'name': 'Salary Account',
            'type': 'checking',
            'opening_balance': 0.0,
            'current_balance': 50000.0,
            'currency': 'INR',
            'status': 'active',
            'is_deleted': 0,
          }
        ],
        'categories': [
          {
            'id': 'cat_inc_salary',
            'name': 'Salary',
            'type': 'income',
            'icon': 'work',
            'color': '0xFF10B981',
          }
        ],
        'transactions': [
          {
            'id': '46b75cf8-543c-4da8-b4c0-adadedd30b01',
            'source_account_id': '416bf4e7-b2e7-4faa-b6e5-e74515747dd6',
            'destination_account_id': null,
            'type': 'income',
            'category_id': 'cat_inc_salary',
            'amount': 50000.0,
            'date': '2026-09-14T05:22:45.991456',
            'description': 'Salary Credited',
            'payee_payer': 'Employer Inc',
            'payment_method': null,
            'reference_number': null,
            'status': 'completed',
            'is_recurring_instance_of': null,
            'notes': null,
            'is_reconciled': 0,
            'created_at': '2026-09-14T05:23:00.571574',
            'updated_at': '2026-09-14T05:23:15.198061',
            'is_deleted': 0,
            'attachment_path': '/storage/emulated/0/Download/receipt.png',
            'attachment_name': 'receipt.png',
            'attachment_type': 'image/png',
            'attachment_size': 2048,
            'some_extra_pc_field': 'unsupported_value',
          }
        ],
      };

      final jsonString = jsonEncode(pcBackupData);
      final importStats = await settingsRepo.importBackupJson(jsonString);

      expect(importStats['transactions'], 1);
      final restoredTx = await txRepo.getTransactionById('46b75cf8-543c-4da8-b4c0-adadedd30b01');
      expect(restoredTx, isNotNull);
      expect(restoredTx!.amount, 50000.0);
      expect(restoredTx.description, 'Salary Credited');

      // Verify attachment was migrated to attachments table
      final attachments = await (await testDb.database).query(
        'attachments',
        where: 'transaction_id = ?',
        whereArgs: ['46b75cf8-543c-4da8-b4c0-adadedd30b01'],
      );
      expect(attachments.length, 1);
      expect(attachments.first['file_name'], 'receipt.png');
      expect(attachments.first['file_path'], '/storage/emulated/0/Download/receipt.png');
    });
  });
}
