import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/models/loan.dart';
import '../../data/models/loan_repayment.dart';
import '../../data/repositories/loan_repository.dart';
import '../../../accounts/presentation/providers/account_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';

class LoanState {
  final List<Loan> loans;
  final bool isLoading;
  final String? error;

  const LoanState({this.loans = const [], this.isLoading = false, this.error});

  double get totalBorrowed => loans
      .where((l) => l.isBorrowed && l.status == 'active')
      .fold(0.0, (sum, l) => sum + l.outstandingBalance);

  double get totalLent => loans
      .where((l) => l.isLent && l.status == 'active')
      .fold(0.0, (sum, l) => sum + l.outstandingBalance);

  Map<String, double> outstandingByCurrency({
    required String loanType,
    required Map<String, String> accountCurrencies,
    required String fallbackCurrency,
  }) {
    final totals = <String, double>{};
    for (final loan in loans.where(
      (loan) => loan.loanType == loanType && loan.status == 'active',
    )) {
      final currency = accountCurrencies[loan.accountId] ?? fallbackCurrency;
      totals.update(
        currency,
        (balance) => balance + loan.outstandingBalance,
        ifAbsent: () => loan.outstandingBalance,
      );
    }
    return totals;
  }

  LoanState copyWith({List<Loan>? loans, bool? isLoading, String? error}) {
    return LoanState(
      loans: loans ?? this.loans,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

class LoanNotifier extends Notifier<LoanState> {
  LoanRepository get _repository => ref.read(loanRepositoryProvider);
  int _loadGeneration = 0;

  @override
  LoanState build() {
    final userId = ref.watch(authProvider).user?.id;
    Future.microtask(() => loadLoans(userId: userId));
    return const LoanState();
  }

  void reset() {
    _loadGeneration++;
    state = const LoanState();
  }

  String _requireUserId() {
    final userId = ref.read(authProvider).user?.id;
    if (userId == null || userId.isEmpty) {
      throw StateError('Sign in before managing loans.');
    }
    return userId;
  }

  Future<void> loadLoans({String? userId}) async {
    final activeUserId = userId ?? ref.read(authProvider).user?.id;
    if (activeUserId == null || activeUserId.isEmpty) {
      _loadGeneration++;
      if (ref.mounted) state = const LoanState();
      return;
    }
    final generation = ++_loadGeneration;
    state = state.copyWith(isLoading: true, error: null);
    try {
      final list = await _repository.getAllLoans(userId: activeUserId);
      if (!ref.mounted ||
          generation != _loadGeneration ||
          ref.read(authProvider).user?.id != activeUserId) {
        return;
      }
      state = state.copyWith(loans: list, isLoading: false);
    } catch (e) {
      if (!ref.mounted ||
          generation != _loadGeneration ||
          ref.read(authProvider).user?.id != activeUserId) {
        return;
      }
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> createLoan(Loan loan, {bool disburseToAccount = false}) async {
    await _repository.createLoan(
      loan,
      userId: _requireUserId(),
      disburseToAccount: disburseToAccount,
    );
    await loadLoans();
    await ref.read(accountProvider.notifier).loadAccounts();
    if (disburseToAccount) {
      await ref.read(transactionProvider.notifier).loadTransactions();
    }
  }

  Future<void> updateLoan(Loan loan) async {
    await _repository.updateLoan(loan, userId: _requireUserId());
    await loadLoans();
  }

  Future<void> recordRepayment({
    required Loan loan,
    required double paymentAmount,
    required String paymentAccountId,
    double interestAmount = 0.0,
    String? note,
    String? idempotencyKey,
  }) async {
    await _repository.recordLoanRepayment(
      loan: loan,
      userId: _requireUserId(),
      paymentAmount: paymentAmount,
      paymentAccountId: paymentAccountId,
      interestAmount: interestAmount,
      note: note,
      idempotencyKey: idempotencyKey,
    );
    await loadLoans();
    await ref.read(accountProvider.notifier).loadAccounts();
    await ref.read(transactionProvider.notifier).loadTransactions();
    ref.invalidate(loanRepaymentsProvider(loan.id));
  }

  Future<void> deleteLoan(String id) async {
    await _repository.deleteLoan(id, userId: _requireUserId());
    await loadLoans();
    await ref.read(accountProvider.notifier).loadAccounts();
  }
}

final loanProvider = NotifierProvider<LoanNotifier, LoanState>(
  LoanNotifier.new,
);

/// Provider for repayments history of a specific loan
final loanRepaymentsProvider =
    FutureProvider.family<List<LoanRepayment>, String>((ref, loanId) async {
      final userId = ref.watch(authProvider).user?.id;
      if (userId == null || userId.isEmpty) return [];
      final repo = ref.watch(loanRepositoryProvider);
      return repo.getLoanRepayments(loanId, userId: userId);
    });
