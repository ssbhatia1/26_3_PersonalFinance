import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../transactions/data/models/transaction.dart';
import '../../../transactions/data/repositories/transaction_repository.dart';

class SettingsRepository {
  final AppDatabase _dbManager;
  final TransactionRepository _txRepo;
  final _uuid = const Uuid();

  SettingsRepository([AppDatabase? dbManager, TransactionRepository? txRepo])
      : _dbManager = dbManager ?? AppDatabase.instance,
        _txRepo = txRepo ?? TransactionRepository(dbManager);

  Future<String> getSetting(String key, {String defaultValue = ''}) async {
    final db = await _dbManager.database;
    final maps = await db.query(
      DatabaseTables.settings,
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (maps.isEmpty) return defaultValue;
    return maps.first['value'] as String;
  }

  Future<void> setSetting(String key, String value) async {
    final db = await _dbManager.database;
    await db.insert(
      DatabaseTables.settings,
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Exports transactions into CSV format with optional account and date range filters
  Future<String> exportTransactionsCsv({
    String? accountId,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final transactions = await _txRepo.getTransactions(
      accountId: accountId,
      startDate: startDate,
      endDate: endDate,
      sortBy: 'date_desc',
    );
    final currency = await getSetting('currency', defaultValue: '₹');

    final List<List<dynamic>> csvRows = [
      [
        'ID',
        'Date',
        'Type',
        'Amount',
        'Currency',
        'Source Account',
        'Destination Account',
        'Category',
        'Description',
        'Payee/Payer',
        'Payment Method',
        'Reference Number',
        'Status',
        'Notes',
        'Is Reconciled'
      ]
    ];

    for (final t in transactions) {
      csvRows.add([
        t.id,
        t.date.toIso8601String(),
        t.type,
        t.amount,
        currency,
        t.sourceAccountName ?? t.sourceAccountId,
        t.destinationAccountName ?? t.destinationAccountId ?? '',
        t.categoryName ?? t.categoryId ?? '',
        t.description ?? '',
        t.payeePayer ?? '',
        t.paymentMethod ?? '',
        t.referenceNumber ?? '',
        t.status,
        t.notes ?? '',
        t.isReconciled ? 'Yes' : 'No',
      ]);
    }

    return csv.encode(csvRows);
  }

  /// Exports full financial ledger into formatted JSON backup
  Future<String> exportFullBackupJson() async {
    final db = await _dbManager.database;

    final accounts = await db.query(DatabaseTables.accounts, where: 'is_deleted = 0');
    final categories = await db.query(DatabaseTables.categories);
    final transactions = await db.query(DatabaseTables.transactions, where: 'is_deleted = 0');
    final budgets = await db.query(DatabaseTables.budgets, where: 'is_deleted = 0');
    final recurring = await db.query(DatabaseTables.recurringTransactions);
    final paymentRecords = await db.query(DatabaseTables.paymentRecords);
    final loans = await db.query(DatabaseTables.loans);
    final loanRepayments = await db.query(DatabaseTables.loanRepayments);
    final investments = await db.query(DatabaseTables.investments, where: 'is_deleted = 0');
    final goals = await db.query(DatabaseTables.financialGoals);
    final settings = await db.query(DatabaseTables.settings);
    final users = await db.query(DatabaseTables.users);
    final accountAdjustments = await db.query(DatabaseTables.accountAdjustments);
    final attachments = await db.query(DatabaseTables.attachments);

    final backupData = {
      'metadata': {
        'appName': 'Personal Finance Ledger',
        'version': 1,
        'exportedAt': DateTime.now().toIso8601String(),
        'counts': {
          'accounts': accounts.length,
          'categories': categories.length,
          'transactions': transactions.length,
          'budgets': budgets.length,
          'recurringTransactions': recurring.length,
          'paymentRecords': paymentRecords.length,
          'loans': loans.length,
          'loanRepayments': loanRepayments.length,
          'investments': investments.length,
          'financialGoals': goals.length,
          'users': users.length,
          'accountAdjustments': accountAdjustments.length,
          'attachments': attachments.length,
        },
      },
      'accounts': accounts,
      'categories': categories,
      'transactions': transactions,
      'budgets': budgets,
      'recurringTransactions': recurring,
      'paymentRecords': paymentRecords,
      'loans': loans,
      'loanRepayments': loanRepayments,
      'investments': investments,
      'financialGoals': goals,
      'settings': settings,
      'users': users,
      'accountAdjustments': accountAdjustments,
      'attachments': attachments,
    };

    return const JsonEncoder.withIndent('  ').convert(backupData);
  }

  /// Prompts the user to save content to disk via FilePicker, with fallback to Downloads/Documents
  Future<String?> saveToFile({
    required String content,
    required String defaultFileName,
    required String fileExtension,
    required String dialogTitle,
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(content));
    try {
      final uri = await FilePicker.saveFile(
        dialogTitle: dialogTitle,
        fileName: defaultFileName,
        bytes: bytes,
        type: FileType.custom,
        allowedExtensions: [fileExtension],
      );

      if (uri != null) {
        final path = uri.scheme == 'file' ? uri.toFilePath() : uri.toString();
        // Ensure file exists and has the content written
        final file = File(path);
        if (!await file.exists()) {
          await file.writeAsBytes(bytes);
        }
        return path;
      }
      // If user canceled the picker dialog, return null
      return null;
    } catch (_) {
      // Platform might not support saveFile or threw error (e.g. headless/test env)
    }

    // Fallback: save to Downloads or Documents
    try {
      Directory? targetDir = await getDownloadsDirectory();
      targetDir ??= await getApplicationDocumentsDirectory();

      final targetPath = p.join(targetDir.path, defaultFileName);
      final file = File(targetPath);
      await file.writeAsBytes(bytes);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  /// Reads string content from a local file path
  Future<String> readContentFromFile(String filePath) async {
    final file = File(filePath);
    return await file.readAsString();
  }

  /// Imports transactions from CSV content with dynamic column header detection
  Future<int> importTransactionsCsv(String csvContent, String defaultAccountId) async {
    final rows = csv.decode(csvContent);
    if (rows.length <= 1) return 0;

    // Detect column indexes from header row
    final headerRow = rows.first.map((e) => e.toString().toLowerCase().trim()).toList();
    int dateIdx = headerRow.indexWhere((h) => h == 'date' || h.contains('tx_date'));
    int typeIdx = headerRow.indexWhere((h) => h == 'type');
    int amountIdx = headerRow.indexWhere((h) => h == 'amount');
    int descIdx = headerRow.indexWhere((h) => h.contains('description') || h == 'desc' || h == 'memo');
    int payeeIdx = headerRow.indexWhere((h) => h.contains('payee') || h.contains('payer'));
    int refNumIdx = headerRow.indexWhere((h) => h.contains('reference') || h == 'ref');
    int paymentMethodIdx = headerRow.indexWhere((h) => h.contains('payment method') || h == 'method');

    // Default fallbacks if standard exported CSV without header match:
    if (dateIdx == -1) dateIdx = 1;
    if (typeIdx == -1) typeIdx = 2;
    if (amountIdx == -1) amountIdx = 3;

    int importedCount = 0;
    final now = DateTime.now();

    for (int i = 1; i < rows.length; i++) {
      final row = rows[i];
      if (row.length <= amountIdx) continue;

      try {
        final amount = double.tryParse(row[amountIdx].toString().replaceAll(RegExp(r'[^\d.]'), '')) ?? 0.0;
        if (amount <= 0) continue;

        String type = 'expense';
        if (typeIdx >= 0 && row.length > typeIdx) {
          final t = row[typeIdx].toString().toLowerCase().trim();
          if (t == 'expense' || t == 'income' || t == 'transfer') {
            type = t;
          }
        }

        DateTime date = now;
        if (dateIdx >= 0 && row.length > dateIdx) {
          date = DateTime.tryParse(row[dateIdx].toString().trim()) ?? now;
        }

        String desc = 'Imported Transaction';
        if (descIdx >= 0 && row.length > descIdx && row[descIdx].toString().trim().isNotEmpty) {
          desc = row[descIdx].toString().trim();
        }

        String? payee;
        if (payeeIdx >= 0 && row.length > payeeIdx && row[payeeIdx].toString().trim().isNotEmpty) {
          payee = row[payeeIdx].toString().trim();
        }

        String? paymentMethod;
        if (paymentMethodIdx >= 0 && row.length > paymentMethodIdx && row[paymentMethodIdx].toString().trim().isNotEmpty) {
          paymentMethod = row[paymentMethodIdx].toString().trim();
        }

        String? refNum;
        if (refNumIdx >= 0 && row.length > refNumIdx && row[refNumIdx].toString().trim().isNotEmpty) {
          refNum = row[refNumIdx].toString().trim();
        }

        final tx = TransactionModel(
          id: _uuid.v4(),
          sourceAccountId: defaultAccountId,
          type: type,
          amount: amount,
          date: date,
          description: desc,
          payeePayer: payee,
          paymentMethod: paymentMethod,
          referenceNumber: refNum,
          createdAt: now,
          updatedAt: now,
        );

        await _txRepo.createTransaction(tx);
        importedCount++;
      } catch (_) {
        // Skip malformed row
      }
    }

    return importedCount;
  }

  /// Retrieves existing column names for a SQLite table
  Future<Set<String>> _getTableColumns(DatabaseExecutor db, String tableName) async {
    try {
      final res = await db.rawQuery('PRAGMA table_info($tableName)');
      return res.map((r) => r['name'].toString()).toSet();
    } catch (_) {
      return {};
    }
  }

  /// Filters out any keys in rawMap that do not exist as valid columns in the database table
  Map<String, dynamic> _filterValidColumns(Map<String, dynamic> rawMap, Set<String> validColumns) {
    if (validColumns.isEmpty) return rawMap;
    final filtered = <String, dynamic>{};
    for (final entry in rawMap.entries) {
      if (validColumns.contains(entry.key)) {
        filtered[entry.key] = entry.value;
      }
    }
    return filtered;
  }

  /// Imports complete backup JSON into database
  Future<Map<String, int>> importBackupJson(String jsonContent) async {
    final dynamic parsed = jsonDecode(jsonContent);
    if (parsed is! Map<String, dynamic>) {
      throw const FormatException('Invalid JSON backup file structure.');
    }
    final data = parsed;
    final db = await _dbManager.database;

    int importedAccounts = 0;
    int importedTransactions = 0;
    int importedBudgets = 0;
    await db.execute('PRAGMA foreign_keys = OFF;');
    try {
      await db.transaction((txn) async {
        final userCols = await _getTableColumns(txn, DatabaseTables.users);
        final categoryCols = await _getTableColumns(txn, DatabaseTables.categories);
        final settingsCols = await _getTableColumns(txn, DatabaseTables.settings);
        final accountCols = await _getTableColumns(txn, DatabaseTables.accounts);
        final transactionCols = await _getTableColumns(txn, DatabaseTables.transactions);
        final budgetCols = await _getTableColumns(txn, DatabaseTables.budgets);
        final recurringCols = await _getTableColumns(txn, DatabaseTables.recurringTransactions);
        final loanCols = await _getTableColumns(txn, DatabaseTables.loans);
        final loanRepaymentCols = await _getTableColumns(txn, DatabaseTables.loanRepayments);
        final investmentCols = await _getTableColumns(txn, DatabaseTables.investments);
        final goalCols = await _getTableColumns(txn, DatabaseTables.financialGoals);
        final adjustmentCols = await _getTableColumns(txn, DatabaseTables.accountAdjustments);
        final paymentRecordCols = await _getTableColumns(txn, DatabaseTables.paymentRecords);
        final attachmentCols = await _getTableColumns(txn, DatabaseTables.attachments);

        // 1. Import users (MUST be imported before accounts due to foreign key constraints on user_id)
        if (data['users'] is List) {
          for (final u in data['users']) {
            final uMap = Map<String, dynamic>.from(u as Map);
            await txn.insert(
              DatabaseTables.users,
              _filterValidColumns(uMap, userCols),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }

        // Get set of all valid user IDs in database
        final userRows = await txn.query(DatabaseTables.users, columns: ['id']);
        final validUserIds = userRows.map((r) => r['id'].toString()).toSet();

        // 2. Import categories
        if (data['categories'] is List) {
          for (final c in data['categories']) {
            final map = Map<String, dynamic>.from(c as Map);
            map.remove('created_at');
            map.remove('updated_at');
            await txn.insert(
              DatabaseTables.categories,
              _filterValidColumns(map, categoryCols),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }

        // Get set of all valid category IDs in database
        final categoryRows = await txn.query(DatabaseTables.categories, columns: ['id']);
        final validCategoryIds = categoryRows.map((r) => r['id'].toString()).toSet();

        // 3. Import settings
        if (data['settings'] is List) {
          for (final s in data['settings']) {
            final sMap = Map<String, dynamic>.from(s as Map);
            await txn.insert(
              DatabaseTables.settings,
              _filterValidColumns(sMap, settingsCols),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }

        // 4. Import accounts (depends on users)
        if (data['accounts'] is List) {
          for (final a in data['accounts']) {
            final accMap = Map<String, dynamic>.from(a as Map);
            if (accMap['account_token'] == null || accMap['account_token'].toString().isEmpty) {
              accMap['account_token'] = accMap['id'] ?? 'tok_${_uuid.v4()}';
            }
            // Sanitize user_id if referenced user does not exist in database
            if (accMap['user_id'] != null && !validUserIds.contains(accMap['user_id'].toString())) {
              accMap['user_id'] = validUserIds.isNotEmpty ? validUserIds.first : null;
            }
            await txn.insert(
              DatabaseTables.accounts,
              _filterValidColumns(accMap, accountCols),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            importedAccounts++;
          }
        }

        // Get set of all valid account IDs in database
        final accountRows = await txn.query(DatabaseTables.accounts, columns: ['id']);
        final validAccountIds = accountRows.map((r) => r['id'].toString()).toSet();

        // 5. Import transactions (depends on accounts & categories)
        if (data['transactions'] is List) {
          for (final t in data['transactions']) {
            final txMap = Map<String, dynamic>.from(t as Map);
            if (txMap['category_id'] != null && !validCategoryIds.contains(txMap['category_id'].toString())) {
              txMap['category_id'] = null;
            }

            // Inline attachment migration: if transaction has inline attachment_path (e.g. from PC/legacy backup)
            final attPath = txMap['attachment_path']?.toString();
            if (attPath != null && attPath.trim().isNotEmpty && attPath != 'null') {
              final attMap = {
                'id': 'att_${_uuid.v4()}',
                'transaction_id': txMap['id'],
                'account_id': txMap['source_account_id'],
                'file_name': txMap['attachment_name']?.toString() ?? p.basename(attPath),
                'file_path': attPath,
                'file_type': txMap['attachment_type']?.toString() ?? 'image',
                'file_size': (txMap['attachment_size'] is num) ? (txMap['attachment_size'] as num).toInt() : 0,
                'uploaded_at': txMap['created_at']?.toString() ?? DateTime.now().toIso8601String(),
              };
              await txn.insert(
                DatabaseTables.attachments,
                _filterValidColumns(attMap, attachmentCols),
                conflictAlgorithm: ConflictAlgorithm.replace,
              );
            }

            await txn.insert(
              DatabaseTables.transactions,
              _filterValidColumns(txMap, transactionCols),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            importedTransactions++;
          }
        }

        // Get set of all valid transaction IDs in database
        final txRows = await txn.query(DatabaseTables.transactions, columns: ['id']);
        final validTxIds = txRows.map((r) => r['id'].toString()).toSet();

        // 6. Import budgets (depends on categories)
        if (data['budgets'] is List) {
          for (final b in data['budgets']) {
            final bMap = Map<String, dynamic>.from(b as Map);
            if (bMap['category_id'] != null && !validCategoryIds.contains(bMap['category_id'].toString())) {
              bMap['category_id'] = null;
            }
            await txn.insert(
              DatabaseTables.budgets,
              _filterValidColumns(bMap, budgetCols),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            importedBudgets++;
          }
        }

        // 7. Import recurring transactions (depends on accounts & categories)
        if (data['recurringTransactions'] is List) {
          for (final r in data['recurringTransactions']) {
            final rMap = Map<String, dynamic>.from(r as Map);
            if (rMap['category_id'] != null && !validCategoryIds.contains(rMap['category_id'].toString())) {
              rMap['category_id'] = null;
            }
            await txn.insert(
              DatabaseTables.recurringTransactions,
              _filterValidColumns(rMap, recurringCols),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }

        // 8. Import loans (depends on accounts)
        if (data['loans'] is List) {
          for (final l in data['loans']) {
            final lMap = Map<String, dynamic>.from(l as Map);
            if (lMap['account_id'] != null && !validAccountIds.contains(lMap['account_id'].toString())) {
              lMap['account_id'] = null;
            }
            await txn.insert(
              DatabaseTables.loans,
              _filterValidColumns(lMap, loanCols),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }

        // 9. Import loan repayments (depends on loans & accounts)
        if (data['loanRepayments'] is List) {
          for (final lr in data['loanRepayments']) {
            final lrMap = Map<String, dynamic>.from(lr as Map);
            if (lrMap['account_id'] != null && !validAccountIds.contains(lrMap['account_id'].toString())) {
              lrMap['account_id'] = null;
            }
            await txn.insert(
              DatabaseTables.loanRepayments,
              _filterValidColumns(lrMap, loanRepaymentCols),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }

        // 10. Import investments (depends on accounts)
        if (data['investments'] is List) {
          for (final inv in data['investments']) {
            final invMap = Map<String, dynamic>.from(inv as Map);
            if (invMap['linked_account_id'] != null && !validAccountIds.contains(invMap['linked_account_id'].toString())) {
              invMap['linked_account_id'] = null;
            }
            await txn.insert(
              DatabaseTables.investments,
              _filterValidColumns(invMap, investmentCols),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }

        // 11. Import goals (depends on users & accounts)
        if (data['financialGoals'] is List) {
          for (final g in data['financialGoals']) {
            final gMap = Map<String, dynamic>.from(g as Map);
            if (gMap['user_id'] != null && !validUserIds.contains(gMap['user_id'].toString())) {
              gMap['user_id'] = validUserIds.isNotEmpty ? validUserIds.first : null;
            }
            if (gMap['account_id'] != null && !validAccountIds.contains(gMap['account_id'].toString())) {
              gMap['account_id'] = null;
            }
            await txn.insert(
              DatabaseTables.financialGoals,
              _filterValidColumns(gMap, goalCols),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }

        // 12. Import account adjustments (depends on transactions & accounts)
        if (data['accountAdjustments'] is List) {
          for (final adj in data['accountAdjustments']) {
            final adjMap = Map<String, dynamic>.from(adj as Map);
            if (adjMap['account_id'] != null && !validAccountIds.contains(adjMap['account_id'].toString())) {
              adjMap['account_id'] = null;
            }
            if (adjMap['transaction_id'] != null && !validTxIds.contains(adjMap['transaction_id'].toString())) {
              adjMap['transaction_id'] = null;
            }
            await txn.insert(
              DatabaseTables.accountAdjustments,
              _filterValidColumns(adjMap, adjustmentCols),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }

        // 13. Import payment records (depends on recurring transactions, transactions, & accounts)
        if (data['paymentRecords'] is List) {
          for (final p in data['paymentRecords']) {
            final pMap = Map<String, dynamic>.from(p as Map);
            if (pMap['category_id'] != null && !validCategoryIds.contains(pMap['category_id'].toString())) {
              pMap['category_id'] = null;
            }
            await txn.insert(
              DatabaseTables.paymentRecords,
              _filterValidColumns(pMap, paymentRecordCols),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }

        // 14. Import explicit attachments (depends on transactions & accounts)
        if (data['attachments'] is List) {
          for (final att in data['attachments']) {
            final attMap = Map<String, dynamic>.from(att as Map);
            if (attMap['transaction_id'] != null && !validTxIds.contains(attMap['transaction_id'].toString())) {
              attMap['transaction_id'] = null;
            }
            if (attMap['account_id'] != null && !validAccountIds.contains(attMap['account_id'].toString())) {
              attMap['account_id'] = null;
            }
            await txn.insert(
              DatabaseTables.attachments,
              _filterValidColumns(attMap, attachmentCols),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }
      });
    } finally {
      await db.execute('PRAGMA foreign_keys = ON;');
    }

    return {
      'accounts': importedAccounts,
      'transactions': importedTransactions,
      'budgets': importedBudgets,
    };
  }
}
