import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/models/account.dart';
import '../../data/models/account_adjustment.dart';
import '../../data/models/account_validation.dart';
import '../../data/repositories/account_repository.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';

class AccountState {
  final List<Account> accounts;
  final Map<String, double> netWorthSummary;
  final Map<String, String> syncStatuses;
  final bool isLoading;
  final String? error;

  const AccountState({
    this.accounts = const [],
    this.netWorthSummary = const {
      'netWorth': 0.0,
      'totalAssets': 0.0,
      'totalLiabilities': 0.0,
      'totalBank': 0.0,
      'totalCash': 0.0,
      'totalInvestments': 0.0,
    },
    this.syncStatuses = const {},
    this.isLoading = false,
    this.error,
  });

  AccountState copyWith({
    List<Account>? accounts,
    Map<String, double>? netWorthSummary,
    Map<String, String>? syncStatuses,
    bool? isLoading,
    String? error,
  }) {
    return AccountState(
      accounts: accounts ?? this.accounts,
      netWorthSummary: netWorthSummary ?? this.netWorthSummary,
      syncStatuses: syncStatuses ?? this.syncStatuses,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

class AccountNotifier extends Notifier<AccountState> {
  AccountRepository get _repository => ref.read(accountRepositoryProvider);

  @override
  AccountState build() {
    Future.microtask(loadAccounts);
    return const AccountState(isLoading: true);
  }

  void reset() {
    state = const AccountState();
  }

  Future<void> loadAccounts({String? userId, String? sessionToken}) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final activeUserId = userId ?? ref.read(authProvider).user?.id;
      final accounts = await _repository.getAllAccounts(
        userId: activeUserId,
        sessionToken: sessionToken,
      );
      final summary = await _repository.getNetWorthSummary(userId: activeUserId);
      final syncStatuses = await _repository.getAccountSyncStatuses(
        userId: activeUserId,
      );
      if (!ref.mounted) return;
      state = state.copyWith(
        accounts: accounts,
        netWorthSummary: summary,
        syncStatuses: syncStatuses,
        isLoading: false,
      );
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Finds an account by its unique security token
  Future<Account?> getAccountByToken(String token) async {
    final activeUserId = ref.read(authProvider).user?.id;
    return await _repository.getAccountByToken(token, userId: activeUserId);
  }

  /// Rotates the security token of an account
  Future<Account> rotateAccountToken(String accountId) async {
    final activeUserId = ref.read(authProvider).user?.id;
    final updated = await _repository.rotateAccountToken(
      accountId,
      userId: activeUserId,
    );
    await loadAccounts();
    return updated;
  }

  Future<void> addAccount(Account account) async {
    final activeUserId = ref.read(authProvider).user?.id;
    // Ownership is derived from the authenticated session, never accepted from
    // a caller-supplied Account object.
    final accountToSave = activeUserId == null
        ? account
        : account.copyWith(userId: activeUserId);
    await _repository.createAccount(accountToSave);
    await loadAccounts(userId: activeUserId);
  }

  Future<void> updateAccount(Account account) async {
    final activeUserId = ref.read(authProvider).user?.id;
    await _repository.updateAccount(account, userId: activeUserId);
    await loadAccounts();
  }

  Future<void> updateAccountStatus(String accountId, String status) async {
    final activeUserId = ref.read(authProvider).user?.id;
    await _repository.updateAccountStatus(
      accountId,
      status,
      userId: activeUserId,
    );
    await loadAccounts();
  }

  Future<void> archiveAccount(String accountId) async {
    final activeUserId = ref.read(authProvider).user?.id;
    await _repository.archiveAccount(accountId, userId: activeUserId);
    await loadAccounts();
  }

  Future<void> deleteAccount(String accountId) async {
    final activeUserId = ref.read(authProvider).user?.id;
    await _repository.deleteAccount(accountId, userId: activeUserId);
    await loadAccounts();
    // Refresh transaction list and cash flow summaries
    try {
      ref.read(transactionProvider.notifier).loadTransactions();
    } catch (_) {}
  }

  Future<AccountReconciliation> reconcileAccount(String accountId) async {
    final activeUserId = ref.read(authProvider).user?.id;
    return await _repository.reconcileAccount(accountId, userId: activeUserId);
  }

  Future<Map<String, dynamic>> getAccountTransactionStats(String accountId) async {
    final activeUserId = ref.read(authProvider).user?.id;
    return _repository.getAccountTransactionStats(
      accountId,
      userId: activeUserId,
    );
  }

  Future<AccountAdjustment> adjustAccountBalance({
    required String accountId,
    required double newBalance,
    required String reason,
    DateTime? timestamp,
  }) async {
    final activeUserId = ref.read(authProvider).user?.id;
    final adjustment = await _repository.adjustAccountBalance(
      accountId: accountId,
      newBalance: newBalance,
      reason: reason,
      timestamp: timestamp,
      userId: activeUserId,
    );
    await loadAccounts();
    try {
      ref.read(transactionProvider.notifier).loadTransactions();
    } catch (_) {}
    return adjustment;
  }

  Future<List<AccountAdjustment>> getAccountAdjustments(String accountId) async {
    final activeUserId = ref.read(authProvider).user?.id;
    return await _repository.getAccountAdjustments(
      accountId,
      userId: activeUserId,
    );
  }
}

final accountProvider = NotifierProvider<AccountNotifier, AccountState>(
  AccountNotifier.new,
);
