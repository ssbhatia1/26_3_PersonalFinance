import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/providers/database_provider.dart';
import '../../../accounts/presentation/providers/account_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../loans/data/models/loan_repayment.dart';
import '../../../loans/presentation/providers/loan_provider.dart';
import '../../data/models/debt_plan.dart';
import '../../data/services/debt_optimization_service.dart';

class DebtPlannerState {
  final List<CurrencyDebtPlan> plans;
  final double extraMonthlyPayment;
  final bool isLoading;
  final String? error;

  const DebtPlannerState({
    this.plans = const [],
    this.extraMonthlyPayment = 0.0,
    this.isLoading = false,
    this.error,
  });

  DebtPlannerState copyWith({
    List<CurrencyDebtPlan>? plans,
    double? extraMonthlyPayment,
    bool? isLoading,
    String? error,
  }) {
    return DebtPlannerState(
      plans: plans ?? this.plans,
      extraMonthlyPayment: extraMonthlyPayment ?? this.extraMonthlyPayment,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

final debtOptimizationServiceProvider = Provider<DebtOptimizationService>(
  (ref) => const DebtOptimizationService(),
);

class DebtPlannerNotifier extends Notifier<DebtPlannerState> {
  @override
  DebtPlannerState build() {
    final userId = ref.watch(authProvider).user?.id;
    ref.watch(loanProvider);
    ref.watch(accountProvider);
    Future.microtask(() => loadPlans(userId: userId));
    return const DebtPlannerState(isLoading: true);
  }

  Future<void> loadPlans({
    String? userId,
    double? extraMonthlyPayment,
  }) async {
    final activeUserId = userId ?? ref.read(authProvider).user?.id;
    final nextExtra = extraMonthlyPayment ?? state.extraMonthlyPayment;
    if (activeUserId == null || activeUserId.isEmpty) {
      if (ref.mounted) {
        state = DebtPlannerState(
          plans: const [],
          extraMonthlyPayment: nextExtra,
          isLoading: false,
        );
      }
      return;
    }

    state = state.copyWith(
      isLoading: true,
      extraMonthlyPayment: nextExtra,
      error: null,
    );

    try {
      final loanRepo = ref.read(loanRepositoryProvider);
      final accountRepo = ref.read(accountRepositoryProvider);
      final optimizer = ref.read(debtOptimizationServiceProvider);

      final loans = await loanRepo.getAllLoans(userId: activeUserId);
      final accounts = await accountRepo.getAllAccounts(userId: activeUserId);
      final accountsById = {for (final a in accounts) a.id: a};

      final repaymentsByLoanId = <String, List<LoanRepayment>>{};
      for (final loan in loans) {
        repaymentsByLoanId[loan.id] = await loanRepo.getLoanRepayments(
          loan.id,
          userId: activeUserId,
        );
      }

      final plans = optimizer.buildPlans(
        loans: loans,
        accountsById: accountsById,
        repaymentsByLoanId: repaymentsByLoanId,
        extraMonthlyPayment: nextExtra,
      );

      if (!ref.mounted) return;
      state = state.copyWith(
        plans: plans,
        extraMonthlyPayment: nextExtra,
        isLoading: false,
      );
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> setExtraMonthlyPayment(double extra) async {
    if (!extra.isFinite || extra < 0) return;
    await loadPlans(extraMonthlyPayment: extra);
  }
}

final debtPlannerProvider =
    NotifierProvider<DebtPlannerNotifier, DebtPlannerState>(
  DebtPlannerNotifier.new,
);
