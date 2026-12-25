import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/models/payment_record.dart';
import '../../data/models/recurring_transaction.dart';
import '../../data/repositories/recurring_repository.dart';
import '../../../accounts/presentation/providers/account_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';

class RecurringNotifier
    extends Notifier<AsyncValue<List<RecurringTransaction>>> {
  RecurringRepository get _repo => ref.read(recurringRepositoryProvider);
  Future<void>? _loadInFlight;
  Future<int>? _processInFlight;
  int _loadGeneration = 0;

  String _requireUserId() {
    final userId = ref.read(authProvider).user?.id;
    if (userId == null || userId.isEmpty) {
      throw StateError('Sign in before managing scheduled payments.');
    }
    return userId;
  }

  @override
  AsyncValue<List<RecurringTransaction>> build() {
    final userId = ref.watch(authProvider).user?.id;
    Future.microtask(() => loadRecurring(userId: userId));
    return const AsyncValue.loading();
  }

  void reset() {
    _loadGeneration++;
    state = const AsyncValue.data([]);
  }

  Future<void> loadRecurring({String? userId}) async {
    final activeUserId = userId ?? ref.read(authProvider).user?.id;
    if (activeUserId == null || activeUserId.isEmpty) {
      _loadGeneration++;
      if (ref.mounted) state = const AsyncValue.data([]);
      return;
    }

    final existing = _loadInFlight;
    if (existing != null) await existing;
    if (!ref.mounted || ref.read(authProvider).user?.id != activeUserId) return;

    final generation = ++_loadGeneration;
    final operation = _loadRecurring(
      userId: activeUserId,
      generation: generation,
    );
    _loadInFlight = operation;
    try {
      await operation;
    } finally {
      if (identical(_loadInFlight, operation)) {
        _loadInFlight = null;
      }
    }
  }

  Future<void> _loadRecurring({
    required String userId,
    required int generation,
  }) async {
    try {
      final list = await _repo.getAllRecurring(userId: userId);
      if (!ref.mounted ||
          generation != _loadGeneration ||
          ref.read(authProvider).user?.id != userId) {
        return;
      }
      state = AsyncValue.data(list);
    } catch (e, st) {
      if (!ref.mounted ||
          generation != _loadGeneration ||
          ref.read(authProvider).user?.id != userId) {
        return;
      }
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> createRecurring(
    RecurringTransaction item, {
    bool createInitialPaymentRecord = true,
  }) async {
    final userId = _requireUserId();
    await _repo.createRecurring(
      item,
      userId: userId,
      createInitialPaymentRecord: createInitialPaymentRecord,
    );
    await loadRecurring();
    _refreshRelatedProviders();
  }

  Future<void> updateRecurring(RecurringTransaction item) async {
    await _repo.updateRecurring(item, userId: _requireUserId());
    await loadRecurring();
    _refreshRelatedProviders();
  }

  Future<void> toggleActive(String id, bool isActive) async {
    await _repo.toggleActive(id, isActive, userId: _requireUserId());
    await loadRecurring();
    _refreshRelatedProviders();
  }

  Future<void> deleteRecurring(String id) async {
    await _repo.deleteRecurring(id, userId: _requireUserId());
    await loadRecurring();
    _refreshRelatedProviders();
  }

  Future<void> executePayment(
    String paymentRecordId, {
    double? overrideAmount,
    DateTime? executionDate,
  }) async {
    final userId = _requireUserId();
    await _repo.executePayment(
      paymentRecordId,
      userId: userId,
      overrideAmount: overrideAmount,
      executionDate: executionDate,
    );
    await loadRecurring();
    await ref.read(transactionProvider.notifier).loadTransactions();
    await ref.read(accountProvider.notifier).loadAccounts();
    _refreshRelatedProviders();
  }

  Future<void> undoPayment(String paymentRecordId) async {
    await _repo.undoPayment(paymentRecordId, userId: _requireUserId());
    await loadRecurring();
    await ref.read(transactionProvider.notifier).loadTransactions();
    await ref.read(accountProvider.notifier).loadAccounts();
    _refreshRelatedProviders();
  }

  Future<void> updatePaymentRecord(PaymentRecordModel record) async {
    await _repo.updatePaymentRecord(record, userId: _requireUserId());
    await loadRecurring();
    await ref.read(transactionProvider.notifier).loadTransactions();
    await ref.read(accountProvider.notifier).loadAccounts();
    _refreshRelatedProviders();
  }

  Future<void> skipPayment(String paymentRecordId, {String? reason}) async {
    await _repo.skipPayment(
      paymentRecordId,
      userId: _requireUserId(),
      reason: reason,
    );
    await loadRecurring();
    _refreshRelatedProviders();
  }

  Future<void> failPayment(
    String paymentRecordId, {
    required String failureReason,
  }) async {
    await _repo.failPayment(
      paymentRecordId,
      userId: _requireUserId(),
      failureReason: failureReason,
    );
    await loadRecurring();
    _refreshRelatedProviders();
  }

  Future<int> processDue() async {
    final existing = _processInFlight;
    if (existing != null) return existing;

    final operation = _processDue();
    _processInFlight = operation;
    try {
      return await operation;
    } finally {
      if (identical(_processInFlight, operation)) {
        _processInFlight = null;
      }
    }
  }

  Future<int> _processDue() async {
    // Do not write payment/account data while the initial recurring read is
    // still running. This serializes dashboard startup against provider build.
    final initialLoad = _loadInFlight;
    if (initialLoad != null) await initialLoad;

    final userId = ref.read(authProvider).user?.id;
    if (userId == null || userId.isEmpty) return 0;
    final count = await _repo.processDueRecurringTransactions(userId: userId);
    if (!ref.mounted) return count;
    await loadRecurring();
    if (count > 0 && ref.mounted) {
      await ref.read(transactionProvider.notifier).loadTransactions();
      if (!ref.mounted) return count;
      await ref.read(accountProvider.notifier).loadAccounts();
    }
    if (ref.mounted) _refreshRelatedProviders();
    return count;
  }

  void _refreshRelatedProviders() {
    ref.invalidate(allTransactionsProvider);
    ref.invalidate(upcomingPaymentsProvider);
    ref.invalidate(paymentRecordsProvider);
    ref.invalidate(paymentAnalyticsProvider);
  }
}

final recurringProvider =
    NotifierProvider<RecurringNotifier, AsyncValue<List<RecurringTransaction>>>(
      RecurringNotifier.new,
    );

/// Provider for upcoming and pending payment records
final upcomingPaymentsProvider = FutureProvider<List<PaymentRecordModel>>((
  ref,
) async {
  final userId = ref.watch(authProvider).user?.id;
  if (userId == null || userId.isEmpty) return [];
  final repo = ref.watch(recurringRepositoryProvider);
  final accounts = await ref
      .watch(accountRepositoryProvider)
      .getAllAccounts(userId: userId);
  return repo.getUpcomingAndPendingPayments(
    userId: userId,
    daysAhead: 30,
    ownedAccountIds: accounts.map((account) => account.id).toSet(),
  );
});

/// Provider for payment records with status filter
final paymentRecordsProvider =
    FutureProvider.family<List<PaymentRecordModel>, String>((
      ref,
      statusFilter,
    ) async {
      final userId = ref.watch(authProvider).user?.id;
      if (userId == null || userId.isEmpty) return [];
      final repo = ref.watch(recurringRepositoryProvider);
      final accounts = await ref
          .watch(accountRepositoryProvider)
          .getAllAccounts(userId: userId);
      return repo.getPaymentRecords(
        userId: userId,
        status: statusFilter == 'all' ? null : statusFilter,
        ownedAccountIds: accounts.map((account) => account.id).toSet(),
      );
    });

/// Provider for Payment & Recurring Analytics in Reports
final paymentAnalyticsProvider =
    FutureProvider.family<Map<String, dynamic>, String>((ref, periodKey) async {
      final userId = ref.watch(authProvider).user?.id;
      if (userId == null || userId.isEmpty) return {};
      final repo = ref.watch(recurringRepositoryProvider);
      final accounts = await ref
          .watch(accountRepositoryProvider)
          .getAllAccounts(userId: userId);
      final now = DateTime.now();

      DateTime start;
      DateTime end = DateTime(now.year, now.month, now.day, 23, 59, 59);

      switch (periodKey) {
        case 'last_month':
          start = DateTime(now.year, now.month - 1, 1);
          end = DateTime(now.year, now.month, 0, 23, 59, 59);
          break;
        case 'last_3_months':
          start = DateTime(now.year, now.month - 2, 1);
          break;
        case 'last_6_months':
          start = DateTime(now.year, now.month - 5, 1);
          break;
        case 'ytd':
          start = DateTime(now.year, 1, 1);
          break;
        case 'this_month':
        default:
          start = DateTime(now.year, now.month, 1);
          break;
      }

      return repo.getPaymentAnalytics(
        startDate: start,
        endDate: end,
        userId: userId,
        ownedAccountIds: accounts.map((account) => account.id).toSet(),
      );
    });
