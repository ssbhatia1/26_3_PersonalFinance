import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../../core/database/database_migrations.dart';
import '../../../backup_restore/data/services/backup_validation_service.dart';
import '../../../transactions/data/models/transaction.dart';
import '../../../transactions/data/repositories/transaction_repository.dart';

class SettingsRepository {
  final AppDatabase _dbManager;
  final TransactionRepository _txRepo;
  final _uuid = const Uuid();
  final BackupValidationService _backupValidator = BackupValidationService();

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
    await db.insert(DatabaseTables.settings, {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> setSettings(Map<String, String> values) async {
    if (values.isEmpty) return;
    final db = await _dbManager.database;
    await db.transaction((txn) async {
      for (final entry in values.entries) {
        await txn.insert(DatabaseTables.settings, {
          'key': entry.key,
          'value': entry.value,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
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
        'Is Reconciled',
      ],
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
  Future<String> exportFullBackupJson({String? notesOwnerId}) async {
    final db = await _dbManager.database;

    final accountRows = await db.query(DatabaseTables.accounts);
    final accounts = accountRows.map((row) {
      final backupRow = Map<String, Object?>.from(row)..remove('account_token');
      return backupRow;
    }).toList();
    final categories = await db.query(DatabaseTables.categories);
    final transactions = await db.query(DatabaseTables.transactions);
    final budgets = await db.query(DatabaseTables.budgets);
    final recurring = await db.query(DatabaseTables.recurringTransactions);
    final paymentRecords = await db.query(DatabaseTables.paymentRecords);
    final loans = await db.query(DatabaseTables.loans);
    final loanRepayments = await db.query(DatabaseTables.loanRepayments);
    final investments = await db.query(DatabaseTables.investments);
    final goals = await db.query(DatabaseTables.financialGoals);
    final settings = await db.query(DatabaseTables.settings);
    final accountAdjustments = await db.query(
      DatabaseTables.accountAdjustments,
    );
    final users = await db.query(
      DatabaseTables.users,
      columns: ['id'],
      orderBy: 'id',
    );
    final notes = notesOwnerId == null
        ? <Map<String, Object?>>[]
        : await db.query(
            DatabaseTables.financialNotes,
            where: 'owner_id = ?',
            whereArgs: [notesOwnerId],
            orderBy: 'updated_at DESC',
          );
    final attachmentRows = await db.query(DatabaseTables.attachments);
    final attachmentDir = kIsWeb
        ? null
        : Directory(
            p.join(p.dirname(await _dbManager.databasePath), 'attachments'),
          );
    final attachments = <Map<String, dynamic>>[];
    for (final row in attachmentRows) {
      final attachment = Map<String, dynamic>.from(row);
      final storedPath = attachment['file_path']?.toString() ?? '';
      final storedData = attachment.remove('file_data');
      Uint8List? bytes;
      if (storedData is Uint8List) {
        bytes = storedData;
      } else if (storedData is List<int>) {
        bytes = Uint8List.fromList(storedData);
      }
      if (bytes == null && attachmentDir != null) {
        final file = _managedAttachmentFile(storedPath, attachmentDir);
        if (file != null && await file.exists()) {
          bytes = await file.readAsBytes();
        }
      }
      if (bytes != null) {
        attachment['backupContentBase64'] = base64Encode(bytes);
        attachment['backupContentSha256'] = sha256.convert(bytes).toString();
      } else {
        attachment['backupContentBase64'] = null;
        attachment['backupContentSha256'] = null;
      }
      final safeName = p.basename(
        (attachment['file_name']?.toString() ?? 'attachment').replaceAll(
          '\\',
          '/',
        ),
      );
      attachment['file_path'] = 'attachments/${attachment['id']}/$safeName';
      attachments.add(attachment);
    }

    final payload = <String, dynamic>{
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
      'settings': settings
          .where((row) => !_isSensitiveSetting(row['key']?.toString() ?? ''))
          .toList(),
      'accountAdjustments': accountAdjustments,
      'attachments': attachments,
      'users': users,
      'notes': notes,
    };
    final checksum = sha256
        .convert(utf8.encode(jsonEncode(payload)))
        .toString();
    final counts = {
      for (final entry in payload.entries)
        if (entry.value is List) entry.key: (entry.value as List).length,
    };
    final backupData = {
      'metadata': {
        'appName': 'Personal Finance Ledger',
        'version': BackupValidationService.currentFormatVersion,
        'format': BackupValidationService.formatName,
        'schemaVersion': DatabaseMigrations.currentVersion,
        'applicationVersion': '1.0.0',
        'exportedAt': DateTime.now().toIso8601String(),
        'counts': counts,
        'sha256': checksum,
      },
      ...payload,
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
        // Native save dialogs handle overwrite confirmation; generated names are unique.
        return path;
      }
      if (kIsWeb) return defaultFileName;
      // If user canceled the picker dialog, return null
      return null;
    } catch (_) {
      if (kIsWeb) rethrow;
      // Platform might not support saveFile or threw error (e.g. headless/test env)
    }

    // Fallback: save to Downloads or Documents
    try {
      Directory? targetDir = await getDownloadsDirectory();
      targetDir ??= await getApplicationDocumentsDirectory();

      return await _writeWithoutOverwrite(
        p.join(targetDir.path, defaultFileName),
        bytes,
      );
    } catch (_) {
      return null;
    }
  }

  Future<String> _writeWithoutOverwrite(
    String preferredPath,
    List<int> bytes,
  ) async {
    final parent = Directory(p.dirname(preferredPath));
    if (!await parent.exists()) await parent.create(recursive: true);
    final extension = p.extension(preferredPath);
    final stem = p.basenameWithoutExtension(preferredPath);
    for (var attempt = 0; attempt < 100; attempt++) {
      final candidate = attempt == 0
          ? preferredPath
          : p.join(
              parent.path,
              '${stem}_${DateTime.now().microsecondsSinceEpoch}_$attempt$extension',
            );
      final file = File(candidate);
      try {
        await file.create(exclusive: true);
        await file.writeAsBytes(bytes, flush: true);
        return candidate;
      } on FileSystemException {
        if (await file.exists()) continue;
        rethrow;
      }
    }
    throw FileSystemException(
      'Could not create a unique backup file.',
      preferredPath,
    );
  }

  /// Reads string content from a local file path
  Future<String> readContentFromFile(String filePath) async {
    final file = File(filePath);
    return await file.readAsString();
  }

  /// Imports transactions from CSV content with dynamic column header detection
  Future<int> importTransactionsCsv(
    String csvContent,
    String defaultAccountId,
  ) async {
    final rows = csv.decode(csvContent);
    if (rows.length <= 1) return 0;

    // Detect column indexes from header row
    final headerRow = rows.first
        .map((e) => e.toString().toLowerCase().trim())
        .toList();
    int dateIdx = headerRow.indexWhere(
      (h) => h == 'date' || h.contains('tx_date'),
    );
    int typeIdx = headerRow.indexWhere((h) => h == 'type');
    int amountIdx = headerRow.indexWhere((h) => h == 'amount');
    int descIdx = headerRow.indexWhere(
      (h) => h.contains('description') || h == 'desc' || h == 'memo',
    );
    int payeeIdx = headerRow.indexWhere(
      (h) => h.contains('payee') || h.contains('payer'),
    );
    int refNumIdx = headerRow.indexWhere(
      (h) => h.contains('reference') || h == 'ref',
    );
    int paymentMethodIdx = headerRow.indexWhere(
      (h) => h.contains('payment method') || h == 'method',
    );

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
        final amount =
            double.tryParse(
              row[amountIdx].toString().replaceAll(RegExp(r'[^\d.]'), ''),
            ) ??
            0.0;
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
        if (descIdx >= 0 &&
            row.length > descIdx &&
            row[descIdx].toString().trim().isNotEmpty) {
          desc = row[descIdx].toString().trim();
        }

        String? payee;
        if (payeeIdx >= 0 &&
            row.length > payeeIdx &&
            row[payeeIdx].toString().trim().isNotEmpty) {
          payee = row[payeeIdx].toString().trim();
        }

        String? paymentMethod;
        if (paymentMethodIdx >= 0 &&
            row.length > paymentMethodIdx &&
            row[paymentMethodIdx].toString().trim().isNotEmpty) {
          paymentMethod = row[paymentMethodIdx].toString().trim();
        }

        String? refNum;
        if (refNumIdx >= 0 &&
            row.length > refNumIdx &&
            row[refNumIdx].toString().trim().isNotEmpty) {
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
  Future<Set<String>> _getTableColumns(
    DatabaseExecutor db,
    String tableName,
  ) async {
    try {
      final res = await db.rawQuery('PRAGMA table_info($tableName)');
      return res.map((r) => r['name'].toString()).toSet();
    } catch (_) {
      return {};
    }
  }

  /// Filters out any keys in rawMap that do not exist as valid columns in the database table
  Map<String, dynamic> _filterValidColumns(
    Map<String, dynamic> rawMap,
    Set<String> validColumns,
  ) {
    if (validColumns.isEmpty) return rawMap;
    final filtered = <String, dynamic>{};
    for (final entry in rawMap.entries) {
      if (validColumns.contains(entry.key)) {
        filtered[entry.key] = entry.value;
      }
    }
    return filtered;
  }

  File? _managedAttachmentFile(String storedPath, Directory attachmentDir) {
    if (storedPath.trim().isEmpty) return null;
    final normalizedRoot = p.normalize(p.absolute(attachmentDir.path));
    final segments = p.split(storedPath);
    final candidate = p.isAbsolute(storedPath)
        ? p.normalize(storedPath)
        : p.normalize(
            segments.isNotEmpty && segments.first == 'attachments'
                ? p.join(p.dirname(normalizedRoot), storedPath)
                : p.join(normalizedRoot, storedPath),
          );
    if (!p.isWithin(normalizedRoot, candidate)) return null;
    return File(candidate);
  }

  /// Imports complete backup JSON into database
  Future<Map<String, int>> importBackupJson(
    String jsonContent, {
    String? currentOwnerId,
  }) async {
    final data = _backupValidator.validate(
      jsonContent,
      supportedSchemaVersion: DatabaseMigrations.currentVersion,
    );
    final db = await _dbManager.database;
    // Persist a logical recovery snapshot before updating any existing rows.
    if (!kIsWeb && db.path != inMemoryDatabasePath && db.path != ':memory:') {
      final backupDirectory = Directory(p.join(p.dirname(db.path), 'backups'));
      final stamp = DateTime.now()
          .toUtc()
          .toIso8601String()
          .replaceAll(':', '')
          .replaceAll('.', '');
      await _writeWithoutOverwrite(
        p.join(backupDirectory.path, 'pre_restore_$stamp.json'),
        utf8.encode(await exportFullBackupJson(notesOwnerId: currentOwnerId)),
      );
    }

    int importedAccounts = 0;
    int importedTransactions = 0;
    int importedBudgets = 0;
    final createdAttachmentFiles = <File>[];
    try {
      await db.transaction((txn) async {
        final userCols = await _getTableColumns(txn, DatabaseTables.users);
        final categoryCols = await _getTableColumns(
          txn,
          DatabaseTables.categories,
        );
        final settingsCols = await _getTableColumns(
          txn,
          DatabaseTables.settings,
        );
        final accountCols = await _getTableColumns(
          txn,
          DatabaseTables.accounts,
        );
        final transactionCols = await _getTableColumns(
          txn,
          DatabaseTables.transactions,
        );
        final budgetCols = await _getTableColumns(txn, DatabaseTables.budgets);
        final recurringCols = await _getTableColumns(
          txn,
          DatabaseTables.recurringTransactions,
        );
        final loanCols = await _getTableColumns(txn, DatabaseTables.loans);
        final loanRepaymentCols = await _getTableColumns(
          txn,
          DatabaseTables.loanRepayments,
        );
        final investmentCols = await _getTableColumns(
          txn,
          DatabaseTables.investments,
        );
        final goalCols = await _getTableColumns(
          txn,
          DatabaseTables.financialGoals,
        );
        final adjustmentCols = await _getTableColumns(
          txn,
          DatabaseTables.accountAdjustments,
        );
        final paymentRecordCols = await _getTableColumns(
          txn,
          DatabaseTables.paymentRecords,
        );
        final attachmentCols = await _getTableColumns(
          txn,
          DatabaseTables.attachments,
        );
        final noteCols = await _getTableColumns(
          txn,
          DatabaseTables.financialNotes,
        );

        // 1. Import users (MUST be imported before accounts due to foreign key constraints on user_id)
        if (data['users'] is List) {
          for (final u in data['users']) {
            final uMap = Map<String, dynamic>.from(u as Map);
            if (uMap['password_hash'] == null || uMap['salt'] == null) continue;
            await _restoreRow(
              txn,
              DatabaseTables.users,
              _filterValidColumns(uMap, userCols),
            );
          }
        }

        // Get set of all valid user IDs in database
        final userRows = await txn.query(DatabaseTables.users, columns: ['id']);
        final validUserIds = userRows.map((r) => r['id'].toString()).toSet();

        if (data['notes'] is List) {
          for (final row in data['notes']) {
            final noteMap = Map<String, dynamic>.from(row as Map);
            final noteOwnerId = noteMap['owner_id']?.toString();
            final restoreOwnerId = currentOwnerId == null
                ? noteOwnerId != null && validUserIds.contains(noteOwnerId)
                      ? noteOwnerId
                      : null
                : validUserIds.contains(currentOwnerId)
                ? currentOwnerId
                : null;
            if (restoreOwnerId == null) {
              throw const FormatException(
                'Notes can only be restored for a local user.',
              );
            }
            noteMap['owner_id'] = restoreOwnerId;

            final existing = await txn.query(
              DatabaseTables.financialNotes,
              columns: ['owner_id'],
              where: 'id = ?',
              whereArgs: [noteMap['id']],
              limit: 1,
            );
            if (existing.isNotEmpty &&
                existing.single['owner_id'] != noteMap['owner_id']) {
              final originalId = noteMap['id'].toString();
              final remappedId =
                  'restored_${sha256.convert(utf8.encode('$restoreOwnerId:$originalId'))}';
              final remapped = await txn.query(
                DatabaseTables.financialNotes,
                columns: ['owner_id'],
                where: 'id = ?',
                whereArgs: [remappedId],
                limit: 1,
              );
              if (remapped.isNotEmpty &&
                  remapped.single['owner_id'] != restoreOwnerId) {
                throw const FormatException(
                  'Backup note ID conflicts with a note owned by another user.',
                );
              }
              noteMap['id'] = remappedId;
            }
            await _restoreRow(
              txn,
              DatabaseTables.financialNotes,
              _filterValidColumns(noteMap, noteCols),
            );
          }
        }

        // 2. Import categories
        if (data['categories'] is List) {
          for (final c in data['categories']) {
            final map = Map<String, dynamic>.from(c as Map);
            map.remove('created_at');
            map.remove('updated_at');
            await _restoreRow(
              txn,
              DatabaseTables.categories,
              _filterValidColumns(map, categoryCols),
            );
          }
        }

        // Get set of all valid category IDs in database
        final categoryRows = await txn.query(
          DatabaseTables.categories,
          columns: ['id'],
        );
        final validCategoryIds = categoryRows
            .map((r) => r['id'].toString())
            .toSet();

        // 3. Import settings
        if (data['settings'] is List) {
          for (final s in data['settings']) {
            final sMap = Map<String, dynamic>.from(s as Map);
            await _restoreRow(
              txn,
              DatabaseTables.settings,
              _filterValidColumns(sMap, settingsCols),
              keyColumn: 'key',
            );
          }
        }

        // 4. Import accounts (depends on users)
        if (data['accounts'] is List) {
          for (final a in data['accounts']) {
            final accMap = Map<String, dynamic>.from(a as Map);
            if (accMap['account_token'] == null ||
                accMap['account_token'].toString().isEmpty) {
              accMap['account_token'] = accMap['id'] ?? 'tok_${_uuid.v4()}';
            }
            // Sanitize user_id if referenced user does not exist in database
            if (accMap['user_id'] != null &&
                !validUserIds.contains(accMap['user_id'].toString())) {
              accMap['user_id'] = validUserIds.isNotEmpty
                  ? validUserIds.first
                  : null;
            }
            await _restoreRow(
              txn,
              DatabaseTables.accounts,
              _filterValidColumns(accMap, accountCols),
            );
            importedAccounts++;
          }
        }

        // Get set of all valid account IDs in database
        final accountRows = await txn.query(
          DatabaseTables.accounts,
          columns: ['id'],
        );
        final validAccountIds = accountRows
            .map((r) => r['id'].toString())
            .toSet();

        // 5. Import transactions (depends on accounts & categories)
        final inlineAttachments = <Map<String, dynamic>>[];
        if (data['transactions'] is List) {
          for (final t in data['transactions']) {
            final txMap = Map<String, dynamic>.from(t as Map);
            if (txMap['category_id'] != null &&
                !validCategoryIds.contains(txMap['category_id'].toString())) {
              txMap['category_id'] = null;
            }

            // Inline attachment migration: if transaction has inline attachment_path (e.g. from PC/legacy backup)
            final attPath = txMap['attachment_path']?.toString();
            if (attPath != null &&
                attPath.trim().isNotEmpty &&
                attPath != 'null') {
              final attMap = {
                'id': 'att_${_uuid.v4()}',
                'transaction_id': txMap['id'],
                'account_id': txMap['source_account_id'],
                'file_name':
                    txMap['attachment_name']?.toString() ?? p.basename(attPath),
                'file_path': attPath,
                'file_type': txMap['attachment_type']?.toString() ?? 'image',
                'file_size': (txMap['attachment_size'] is num)
                    ? (txMap['attachment_size'] as num).toInt()
                    : 0,
                'uploaded_at':
                    txMap['created_at']?.toString() ??
                    DateTime.now().toIso8601String(),
              };
              inlineAttachments.add(attMap);
            }

            await _restoreRow(
              txn,
              DatabaseTables.transactions,
              _filterValidColumns(txMap, transactionCols),
            );
            importedTransactions++;
          }
        }
        for (final attMap in inlineAttachments) {
          await _restoreRow(
            txn,
            DatabaseTables.attachments,
            _filterValidColumns(attMap, attachmentCols),
          );
        }

        // Get set of all valid transaction IDs in database
        final txRows = await txn.query(
          DatabaseTables.transactions,
          columns: ['id'],
        );
        final validTxIds = txRows.map((r) => r['id'].toString()).toSet();

        // 6. Import budgets (depends on categories)
        if (data['budgets'] is List) {
          for (final b in data['budgets']) {
            final bMap = Map<String, dynamic>.from(b as Map);
            if (bMap['category_id'] != null &&
                !validCategoryIds.contains(bMap['category_id'].toString())) {
              bMap['category_id'] = null;
            }
            await _restoreRow(
              txn,
              DatabaseTables.budgets,
              _filterValidColumns(bMap, budgetCols),
            );
            importedBudgets++;
          }
        }

        // 7. Import recurring transactions (depends on accounts & categories)
        if (data['recurringTransactions'] is List) {
          for (final r in data['recurringTransactions']) {
            final rMap = Map<String, dynamic>.from(r as Map);
            if (rMap['category_id'] != null &&
                !validCategoryIds.contains(rMap['category_id'].toString())) {
              rMap['category_id'] = null;
            }
            await _restoreRow(
              txn,
              DatabaseTables.recurringTransactions,
              _filterValidColumns(rMap, recurringCols),
            );
          }
        }

        // 8. Import loans (depends on accounts)
        if (data['loans'] is List) {
          for (final l in data['loans']) {
            final lMap = Map<String, dynamic>.from(l as Map);
            if (lMap['account_id'] != null &&
                !validAccountIds.contains(lMap['account_id'].toString())) {
              lMap['account_id'] = null;
            }
            await _restoreRow(
              txn,
              DatabaseTables.loans,
              _filterValidColumns(lMap, loanCols),
            );
          }
        }

        // 9. Import loan repayments (depends on loans & accounts)
        if (data['loanRepayments'] is List) {
          for (final lr in data['loanRepayments']) {
            final lrMap = Map<String, dynamic>.from(lr as Map);
            if (lrMap['account_id'] != null &&
                !validAccountIds.contains(lrMap['account_id'].toString())) {
              lrMap['account_id'] = null;
            }
            await _restoreRow(
              txn,
              DatabaseTables.loanRepayments,
              _filterValidColumns(lrMap, loanRepaymentCols),
            );
          }
        }

        // 10. Import investments (depends on accounts)
        if (data['investments'] is List) {
          for (final inv in data['investments']) {
            final invMap = Map<String, dynamic>.from(inv as Map);
            if (invMap['account_id'] != null &&
                !validAccountIds.contains(invMap['account_id'].toString())) {
              invMap['account_id'] = null;
            }
            await _restoreRow(
              txn,
              DatabaseTables.investments,
              _filterValidColumns(invMap, investmentCols),
            );
          }
        }

        // 11. Import goals (depends on users & accounts)
        if (data['financialGoals'] is List) {
          for (final g in data['financialGoals']) {
            final gMap = Map<String, dynamic>.from(g as Map);
            if (gMap['user_id'] != null &&
                !validUserIds.contains(gMap['user_id'].toString())) {
              gMap['user_id'] = validUserIds.isNotEmpty
                  ? validUserIds.first
                  : null;
            }
            if (gMap['linked_account_id'] != null &&
                !validAccountIds.contains(
                  gMap['linked_account_id'].toString(),
                )) {
              gMap['linked_account_id'] = null;
            }
            await _restoreRow(
              txn,
              DatabaseTables.financialGoals,
              _filterValidColumns(gMap, goalCols),
            );
          }
        }

        // 12. Import account adjustments (depends on transactions & accounts)
        if (data['accountAdjustments'] is List) {
          for (final adj in data['accountAdjustments']) {
            final adjMap = Map<String, dynamic>.from(adj as Map);
            if (adjMap['account_id'] != null &&
                !validAccountIds.contains(adjMap['account_id'].toString())) {
              adjMap['account_id'] = null;
            }
            if (adjMap['transaction_id'] != null &&
                !validTxIds.contains(adjMap['transaction_id'].toString())) {
              adjMap['transaction_id'] = null;
            }
            await _restoreRow(
              txn,
              DatabaseTables.accountAdjustments,
              _filterValidColumns(adjMap, adjustmentCols),
            );
          }
        }

        // 13. Import payment records (depends on recurring transactions, transactions, & accounts)
        if (data['paymentRecords'] is List) {
          for (final p in data['paymentRecords']) {
            final pMap = Map<String, dynamic>.from(p as Map);
            if (pMap['category_id'] != null &&
                !validCategoryIds.contains(pMap['category_id'].toString())) {
              pMap['category_id'] = null;
            }
            await _restoreRow(
              txn,
              DatabaseTables.paymentRecords,
              _filterValidColumns(pMap, paymentRecordCols),
            );
          }
        }

        // 14. Import explicit attachments (depends on transactions & accounts)
        if (data['attachments'] is List) {
          for (final att in data['attachments']) {
            final attMap = Map<String, dynamic>.from(att as Map);
            if (attMap['transaction_id'] != null &&
                !validTxIds.contains(attMap['transaction_id'].toString())) {
              attMap['transaction_id'] = null;
            }
            if (attMap['account_id'] != null &&
                !validAccountIds.contains(attMap['account_id'].toString())) {
              attMap['account_id'] = null;
            }
            final encoded = attMap.remove('backupContentBase64');
            final expectedHash = attMap.remove('backupContentSha256');
            attMap.remove('file_data');
            if (encoded is String && encoded.isNotEmpty) {
              final bytes = base64Decode(encoded);
              if (expectedHash is! String ||
                  sha256.convert(bytes).toString() != expectedHash) {
                throw const FormatException(
                  'An attachment failed its integrity check.',
                );
              }
              if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
                throw const FormatException(
                  'An attachment has an invalid file size.',
                );
              }
              final safeName = p.basename(
                (attMap['file_name']?.toString() ?? 'attachment.bin')
                    .replaceAll('\\', '/'),
              );
              if (kIsWeb) {
                attMap['file_path'] = 'web:${attMap['id']}';
                attMap['file_data'] = Uint8List.fromList(bytes);
                attMap['file_size'] = bytes.length;
              } else {
                final target = File(
                  p.join(
                    p.dirname(await _dbManager.databasePath),
                    'attachments',
                    'restored',
                    _uuid.v4(),
                    safeName,
                  ),
                );
                await target.parent.create(recursive: true);
                await target.writeAsBytes(bytes, flush: true);
                createdAttachmentFiles.add(target);
                attMap['file_path'] = target.path;
                attMap['file_size'] = bytes.length;
              }
            }
            await _restoreRow(
              txn,
              DatabaseTables.attachments,
              _filterValidColumns(attMap, attachmentCols),
            );
          }
        }
      });
    } catch (_) {
      for (final file in createdAttachmentFiles) {
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {
          /* best effort */
        }
      }
      rethrow;
    }

    return {
      'accounts': importedAccounts,
      'transactions': importedTransactions,
      'budgets': importedBudgets,
    };
  }

  bool _isSensitiveSetting(String key) {
    final normalized = key.toLowerCase();
    return normalized.contains('token') ||
        normalized.contains('password') ||
        normalized.contains('secret') ||
        normalized.contains('credential') ||
        normalized.contains('private_key');
  }

  Future<void> _restoreRow(
    DatabaseExecutor executor,
    String table,
    Map<String, Object?> values, {
    String keyColumn = 'id',
  }) async {
    final key = values[keyColumn];
    if (key == null) {
      throw FormatException('Backup row in "$table" is missing "$keyColumn".');
    }
    final updated = await executor.update(
      table,
      values,
      where: '$keyColumn = ?',
      whereArgs: [key],
    );
    if (updated == 0) {
      await executor.insert(
        table,
        values,
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
    }
  }
}
