import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../core/database/app_database.dart';
import '../../../backup_restore/data/services/encrypted_backup_service.dart';
import '../../data/repositories/settings_repository.dart';
import '../../../accounts/presentation/providers/account_provider.dart';
import '../../../budgets/presentation/providers/budget_provider.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../../financial_goals/presentation/providers/goal_provider.dart';
import '../../../loans/presentation/providers/loan_provider.dart';
import '../../../recurring_transactions/presentation/providers/recurring_provider.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';

class SettingsState {
  final String currency;
  final ThemeMode themeMode;
  final String dateFormat;
  final String numberFormat;
  final String language;
  final int firstDayOfWeek;
  final int financialYearStartMonth;
  final String dashboardView;
  final String transactionView;
  final String transactionSort;
  final int decimalPrecision;
  final bool hideAmounts;
  final bool confirmDestructiveActions;
  final bool autoBackupEnabled;
  final String backupFrequency;
  final int backupRetentionDays;
  final bool isExporting;
  final String? lastExportPath;
  final String? exportMessage;

  const SettingsState({
    this.currency = '₹',
    this.themeMode = ThemeMode.light,
    this.dateFormat = 'dd/MM/yyyy',
    this.numberFormat = 'decimal',
    this.language = 'en',
    this.firstDayOfWeek = 1,
    this.financialYearStartMonth = 1,
    this.dashboardView = 'overview',
    this.transactionView = 'list',
    this.transactionSort = 'date_desc',
    this.decimalPrecision = 2,
    this.hideAmounts = false,
    this.confirmDestructiveActions = true,
    this.autoBackupEnabled = false,
    this.backupFrequency = 'manual',
    this.backupRetentionDays = 5,
    this.isExporting = false,
    this.lastExportPath,
    this.exportMessage,
  });

  SettingsState copyWith({
    String? currency,
    ThemeMode? themeMode,
    String? dateFormat,
    String? numberFormat,
    String? language,
    int? firstDayOfWeek,
    int? financialYearStartMonth,
    String? dashboardView,
    String? transactionView,
    String? transactionSort,
    int? decimalPrecision,
    bool? hideAmounts,
    bool? confirmDestructiveActions,
    bool? autoBackupEnabled,
    String? backupFrequency,
    int? backupRetentionDays,
    bool? isExporting,
    String? lastExportPath,
    String? exportMessage,
    bool clearLastExportPath = false,
  }) {
    return SettingsState(
      currency: currency ?? this.currency,
      themeMode: themeMode ?? this.themeMode,
      dateFormat: dateFormat ?? this.dateFormat,
      numberFormat: numberFormat ?? this.numberFormat,
      language: language ?? this.language,
      firstDayOfWeek: firstDayOfWeek ?? this.firstDayOfWeek,
      financialYearStartMonth:
          financialYearStartMonth ?? this.financialYearStartMonth,
      dashboardView: dashboardView ?? this.dashboardView,
      transactionView: transactionView ?? this.transactionView,
      transactionSort: transactionSort ?? this.transactionSort,
      decimalPrecision: decimalPrecision ?? this.decimalPrecision,
      hideAmounts: hideAmounts ?? this.hideAmounts,
      confirmDestructiveActions:
          confirmDestructiveActions ?? this.confirmDestructiveActions,
      autoBackupEnabled: autoBackupEnabled ?? this.autoBackupEnabled,
      backupFrequency: backupFrequency ?? this.backupFrequency,
      backupRetentionDays: backupRetentionDays ?? this.backupRetentionDays,
      isExporting: isExporting ?? this.isExporting,
      lastExportPath: clearLastExportPath
          ? null
          : (lastExportPath ?? this.lastExportPath),
      exportMessage: exportMessage ?? this.exportMessage,
    );
  }
}

class SettingsNotifier extends Notifier<SettingsState> {
  static const _currencySymbols = {'₹', r'$', '€', '£', '¥'};

  SettingsRepository get _repo => ref.read(settingsRepositoryProvider);
  AppDatabase get _db => ref.read(appDatabaseProvider);

  @override
  SettingsState build() {
    Future.microtask(loadSettings);
    return const SettingsState();
  }

  Future<void> loadSettings() async {
    if (!ref.mounted) return;
    try {
      final repo = ref.read(settingsRepositoryProvider);
      final curr = await repo.getSetting('currency', defaultValue: '₹');
      if (!ref.mounted) return;
      final tmStr = await repo.getSetting('theme_mode', defaultValue: 'light');
      if (!ref.mounted) return;

      ThemeMode tm;
      if (tmStr == 'light') {
        tm = ThemeMode.light;
      } else if (tmStr == 'dark') {
        tm = ThemeMode.dark;
      } else {
        tm = ThemeMode.system;
      }

      state = state.copyWith(
        currency: _currencySymbols.contains(curr) ? curr : '₹',
        themeMode: tm,
        dateFormat: await _readChoice(repo, 'date_format', 'dd/MM/yyyy', const {
          'dd/MM/yyyy',
          'MM/dd/yyyy',
          'yyyy-MM-dd',
        }),
        numberFormat: await _readChoice(
          repo,
          'number_format',
          'decimal',
          const {'decimal', 'grouped'},
        ),
        language: await _readChoice(repo, 'language', 'en', const {'en'}),
        firstDayOfWeek: await _readInteger(repo, 'first_day_of_week', 1, 1, 7),
        financialYearStartMonth: await _readInteger(
          repo,
          'financial_year_start_month',
          1,
          1,
          12,
        ),
        dashboardView: await _readChoice(
          repo,
          'dashboard_view',
          'overview',
          const {'overview', 'cash_flow'},
        ),
        transactionView: await _readChoice(
          repo,
          'transaction_view',
          'list',
          const {'list', 'calendar'},
        ),
        transactionSort: await _readChoice(
          repo,
          'transaction_sort',
          'date_desc',
          const {'date_desc', 'date_asc', 'amount_desc', 'amount_asc'},
        ),
        decimalPrecision: await _readInteger(
          repo,
          'decimal_precision',
          2,
          0,
          6,
        ),
        hideAmounts: await _readBoolean(repo, 'hide_amounts', false),
        confirmDestructiveActions: await _readBoolean(
          repo,
          'confirm_destructive_actions',
          true,
        ),
        autoBackupEnabled: await _readBoolean(
          repo,
          'auto_backup_enabled',
          false,
        ),
        backupFrequency: await _readChoice(
          repo,
          'backup_frequency',
          'manual',
          const {'manual', 'daily', 'weekly'},
        ),
        backupRetentionDays: await _readInteger(
          repo,
          'backup_retention_days',
          5,
          1,
          100,
        ),
      );
    } catch (_) {
      // Ignored if provider is disposed during test lifecycle
    }
  }

  Future<String> _readChoice(
    SettingsRepository repo,
    String key,
    String fallback,
    Set<String> allowed,
  ) async {
    final value = await repo.getSetting(key, defaultValue: fallback);
    return allowed.contains(value) ? value : fallback;
  }

  Future<int> _readInteger(
    SettingsRepository repo,
    String key,
    int fallback,
    int minimum,
    int maximum,
  ) async {
    final value = int.tryParse(
      await repo.getSetting(key, defaultValue: '$fallback'),
    );
    return value != null && value >= minimum && value <= maximum
        ? value
        : fallback;
  }

  Future<bool> _readBoolean(
    SettingsRepository repo,
    String key,
    bool fallback,
  ) async {
    final value = (await repo.getSetting(
      key,
      defaultValue: '$fallback',
    )).toLowerCase();
    return value == 'true'
        ? true
        : value == 'false'
        ? false
        : fallback;
  }

  Future<void> setCurrency(String symbol) async {
    if (!_currencySymbols.contains(symbol)) {
      throw ArgumentError('Unsupported display currency');
    }
    await _repo.setSetting('currency', symbol);
    state = state.copyWith(currency: symbol);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    final val = mode == ThemeMode.dark
        ? 'dark'
        : (mode == ThemeMode.light ? 'light' : 'system');
    await _repo.setSetting('theme_mode', val);
    state = state.copyWith(themeMode: mode);
  }

  Future<void> setDateFormat(String value) => _setValidated(
    'date_format',
    value,
    {'dd/MM/yyyy', 'MM/dd/yyyy', 'yyyy-MM-dd'},
    (v) => state.copyWith(dateFormat: v),
  );
  Future<void> setNumberFormat(String value) => _setValidated(
    'number_format',
    value,
    {'decimal', 'grouped'},
    (v) => state.copyWith(numberFormat: v),
  );
  Future<void> setLanguage(String value) => _setValidated('language', value, {
    'en',
  }, (v) => state.copyWith(language: v));
  Future<void> setFirstDayOfWeek(int value) async {
    if (value < 1 || value > 7) {
      throw ArgumentError('First day must be between 1 and 7');
    }
    await _repo.setSetting('first_day_of_week', '$value');
    state = state.copyWith(firstDayOfWeek: value);
  }

  Future<void> setFinancialYearStartMonth(int value) async {
    if (value < 1 || value > 12) {
      throw ArgumentError('Month must be between 1 and 12');
    }
    await _repo.setSetting('financial_year_start_month', '$value');
    state = state.copyWith(financialYearStartMonth: value);
  }

  Future<void> setDashboardView(String value) => _setValidated(
    'dashboard_view',
    value,
    {'overview', 'cash_flow'},
    (v) => state.copyWith(dashboardView: v),
  );
  Future<void> setTransactionView(String value) => _setValidated(
    'transaction_view',
    value,
    {'list', 'calendar'},
    (v) => state.copyWith(transactionView: v),
  );
  Future<void> setTransactionSort(String value) => _setValidated(
    'transaction_sort',
    value,
    {'date_desc', 'date_asc', 'amount_desc', 'amount_asc'},
    (v) => state.copyWith(transactionSort: v),
  );
  Future<void> setDecimalPrecision(int value) async {
    if (value < 0 || value > 6) {
      throw ArgumentError('Precision must be between 0 and 6');
    }
    await _repo.setSetting('decimal_precision', '$value');
    state = state.copyWith(decimalPrecision: value);
  }

  Future<void> setHideAmounts(bool value) async {
    await _repo.setSetting('hide_amounts', '$value');
    state = state.copyWith(hideAmounts: value);
  }

  Future<void> setConfirmDestructiveActions(bool value) async {
    await _repo.setSetting('confirm_destructive_actions', '$value');
    state = state.copyWith(confirmDestructiveActions: value);
  }

  Future<void> setAutoBackupEnabled(bool value) async {
    await _repo.setSetting('auto_backup_enabled', '$value');
    state = state.copyWith(autoBackupEnabled: value);
  }

  Future<void> setBackupFrequency(String value) => _setValidated(
    'backup_frequency',
    value,
    {'manual', 'daily', 'weekly'},
    (v) => state.copyWith(backupFrequency: v),
  );
  Future<void> setBackupRetentionDays(int value) async {
    if (value < 1 || value > 100) {
      throw ArgumentError('Retention must be between 1 and 100');
    }
    await _repo.setSetting('backup_retention_days', '$value');
    state = state.copyWith(backupRetentionDays: value);
  }

  Future<void> _setValidated(
    String key,
    String value,
    Set<String> allowed,
    SettingsState Function(String) update,
  ) async {
    if (!allowed.contains(value)) {
      throw ArgumentError('Unsupported value for $key');
    }
    await _repo.setSetting(key, value);
    state = update(value);
  }

  /// Exports transactions to CSV string
  Future<String> exportCsv({
    String? accountId,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    return await _repo.exportTransactionsCsv(
      accountId: accountId,
      startDate: startDate,
      endDate: endDate,
    );
  }

  /// Exports transactions directly to a local .csv file on disk
  Future<String?> exportTransactionsCsvToFile({
    String? accountId,
    String? accountName,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    state = state.copyWith(isExporting: true, exportMessage: null);
    try {
      final csvContent = await _repo.exportTransactionsCsv(
        accountId: accountId,
        startDate: startDate,
        endDate: endDate,
      );

      final dateStr = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
      final prefix = accountName != null
          ? '${accountName.toLowerCase().replaceAll(RegExp(r'\s+'), '_')}_transactions'
          : 'transactions';
      final fileName = '${prefix}_$dateStr.csv';

      final savedPath = await _repo.saveToFile(
        content: csvContent,
        defaultFileName: fileName,
        fileExtension: 'csv',
        dialogTitle: 'Save Transactions CSV',
      );

      state = state.copyWith(
        isExporting: false,
        lastExportPath: savedPath,
        exportMessage: savedPath != null
            ? 'Transactions exported successfully to $savedPath'
            : null,
      );
      return savedPath;
    } catch (e) {
      state = state.copyWith(
        isExporting: false,
        exportMessage: 'Export failed: $e',
      );
      return null;
    }
  }

  /// Exports the existing complete JSON backup inside an authenticated envelope.
  Future<String?> exportEncryptedBackupToFile(String passphrase) async {
    state = state.copyWith(isExporting: true, exportMessage: null);
    try {
      final jsonContent = await _repo.exportFullBackupJson(
        notesOwnerId: ref.read(authProvider).user?.id,
      );
      final envelope = await const EncryptedBackupService().encrypt(
        jsonContent,
        passphrase,
      );
      final dateStr = DateFormat('yyyyMMdd_HHmmss_SSS').format(DateTime.now());
      final savedPath = await _repo.saveToFile(
        content: envelope,
        defaultFileName: 'personal_finance_backup_$dateStr.pfbackup',
        fileExtension: 'pfbackup',
        dialogTitle: 'Save Encrypted Financial Backup',
      );
      state = state.copyWith(
        isExporting: false,
        lastExportPath: savedPath,
        exportMessage: savedPath == null ? null : 'Encrypted backup saved.',
      );
      return savedPath;
    } catch (error) {
      state = state.copyWith(
        isExporting: false,
        exportMessage: 'Encrypted backup failed: $error',
      );
      rethrow;
    }
  }

  /// Gets full backup JSON string for preview
  Future<String> getFullBackupJsonString() async {
    return await _repo.exportFullBackupJson(
      notesOwnerId: ref.read(authProvider).user?.id,
    );
  }

  /// Imports transactions from CSV string
  Future<int> importCsv(String content, String defaultAccountId) async {
    final count = await _repo.importTransactionsCsv(content, defaultAccountId);
    if (count > 0) {
      await ref.read(accountProvider.notifier).loadAccounts();
      await ref.read(transactionProvider.notifier).loadTransactions();
    }
    return count;
  }

  /// Imports transactions from a local CSV file path
  Future<int> importCsvFromFile(
    String filePath,
    String defaultAccountId,
  ) async {
    final content = await _repo.readContentFromFile(filePath);
    return await importCsv(content, defaultAccountId);
  }

  /// Imports full backup from JSON string or file
  Future<Map<String, int>> importBackupJson(String jsonContent) async {
    final results = await _repo.importBackupJson(
      jsonContent,
      currentOwnerId: ref.read(authProvider).user?.id,
    );
    await ref.read(accountProvider.notifier).loadAccounts();
    await ref.read(transactionProvider.notifier).loadTransactions();
    return results;
  }

  /// Authenticates/decrypts an envelope before invoking the existing validator
  /// and transactional restore path.
  Future<Map<String, int>> importEncryptedBackup(
    String envelope,
    String passphrase,
  ) async {
    final jsonContent = await const EncryptedBackupService().decrypt(
      envelope,
      passphrase,
    );
    return importBackupJson(jsonContent);
  }

  Future<Map<String, int>> importBackupFromFile(String filePath) async {
    final content = await _repo.readContentFromFile(filePath);
    return await importBackupJson(content);
  }

  Future<void> resetToDemoData() async {
    await _db.resetToDemoData();
    await ref.read(accountProvider.notifier).loadAccounts();
    await ref.read(transactionProvider.notifier).loadTransactions();
  }

  /// Completely wipes all financial records (transactions, budgets, accounts, goals, loans)
  Future<void> clearAllData() async {
    await _db.clearAllData();
    await ref.read(accountProvider.notifier).loadAccounts();
    await ref.read(transactionProvider.notifier).loadTransactions();
    await ref.read(budgetProvider.notifier).loadBudgets();
    await ref.read(loanProvider.notifier).loadLoans();
    await ref.read(goalProvider.notifier).loadGoals();
    await ref.read(recurringProvider.notifier).loadRecurring();
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, SettingsState>(
  SettingsNotifier.new,
);
