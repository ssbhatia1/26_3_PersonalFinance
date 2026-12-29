import 'dart:math' as math;

import '../../../accounts/data/models/account.dart';
import '../../../accounts/data/models/account_validation.dart';
import '../../../loans/data/models/loan.dart';
import '../../../loans/data/models/loan_repayment.dart';
import '../models/debt_plan.dart';

/// Deterministic multi-currency debt consolidation and payoff strategy engine.
///
/// Uses integer minor-unit arithmetic per ISO currency exponent (0, 2, or 3)
/// so monthly interest and payoff schedules stay deterministic without binary
/// floating-point drift. A missing EMI may be exposed as a clearly labeled
/// reducing-balance estimate; flexible-rate loans are not simulated.
class DebtOptimizationService {
  static const int maxSimulationMonths = 600;

  const DebtOptimizationService();

  List<CurrencyDebtPlan> buildPlans({
    required List<Loan> loans,
    required Map<String, Account> accountsById,
    required Map<String, List<LoanRepayment>> repaymentsByLoanId,
    double extraMonthlyPayment = 0.0,
  }) {
    if (!extraMonthlyPayment.isFinite || extraMonthlyPayment < 0) {
      throw ArgumentError('Extra monthly payment cannot be negative.');
    }

    final summariesByCurrency = <String, List<DebtLoanSummary>>{};
    for (final loan in loans) {
      final account = accountsById[loan.accountId];
      final currencyCode = (account?.currency ?? 'INR').toUpperCase();
      final accountName = loan.accountName ?? account?.name ?? 'Account';
      final repayments = repaymentsByLoanId[loan.id] ?? const <LoanRepayment>[];

      var principalRepaidMinor = 0;
      var interestPaidMinor = 0;
      for (final repayment in repayments) {
        principalRepaidMinor += AccountValidation.toMinorUnits(
          repayment.principalAmount,
          currencyCode,
        );
        interestPaidMinor += AccountValidation.toMinorUnits(
          repayment.interestAmount,
          currencyCode,
        );
      }

      final evaluation = _evaluateEligibility(loan, currencyCode);
      final summary = DebtLoanSummary(
        loanId: loan.id,
        borrowerLenderName: loan.borrowerLenderName,
        accountId: loan.accountId,
        accountName: accountName,
        currencyCode: currencyCode,
        loanType: loan.loanType,
        status: loan.status,
        principal: loan.principal,
        outstandingBalance: loan.outstandingBalance,
        interestRate: loan.interestRate,
        termMonths: loan.termMonths,
        minimumMonthlyPayment: evaluation.minMonthlyPayment,
        minimumPaymentSource: evaluation.source,
        repaymentCount: repayments.length,
        totalPrincipalRepaid: AccountValidation.fromMinorUnits(
          principalRepaidMinor,
          currencyCode,
        ),
        totalInterestPaidHistorical: AccountValidation.fromMinorUnits(
          interestPaidMinor,
          currencyCode,
        ),
        eligibleForOptimization: evaluation.eligible,
        exclusionReason: evaluation.reason,
      );
      summariesByCurrency.putIfAbsent(currencyCode, () => []).add(summary);
    }

    final currencies = summariesByCurrency.keys.toList()..sort();
    return currencies.map((currency) {
      final items = summariesByCurrency[currency]!;
      var borrowedMinor = 0;
      var lentMinor = 0;
      var activeBorrowedCount = 0;
      var activeLentCount = 0;
      var closedCount = 0;

      for (final item in items) {
        if (item.status != 'active') {
          closedCount++;
          continue;
        }
        final outMinor = AccountValidation.toMinorUnits(
          item.outstandingBalance,
          currency,
        );
        if (item.loanType == 'borrowed') {
          activeBorrowedCount++;
          borrowedMinor += outMinor;
        } else {
          activeLentCount++;
          lentMinor += outMinor;
        }
      }

      final eligible = items
          .where((item) => item.eligibleForOptimization)
          .toList();
      final excluded = items
          .where(
            (item) =>
                item.loanType == 'borrowed' &&
                item.status == 'active' &&
                !item.eligibleForOptimization,
          )
          .toList();

      DebtStrategyResult? baseline;
      DebtStrategyResult? avalanche;
      DebtStrategyResult? snowball;
      String? recommended;
      String recommendationReason;

      if (eligible.isEmpty) {
        recommendationReason = activeBorrowedCount == 0
            ? 'No active borrowed liabilities exist in $currency.'
            : 'Active borrowed liabilities lack valid amortizing payment or interest inputs for simulation.';
      } else {
        baseline = _simulate(
          strategy: DebtStrategyType.baseline,
          currencyCode: currency,
          eligibleLoans: eligible,
          extraMonthlyPayment: 0.0,
        );
        avalanche = _simulate(
          strategy: DebtStrategyType.avalanche,
          currencyCode: currency,
          eligibleLoans: eligible,
          extraMonthlyPayment: extraMonthlyPayment,
          baseline: baseline,
        );
        snowball = _simulate(
          strategy: DebtStrategyType.snowball,
          currencyCode: currency,
          eligibleLoans: eligible,
          extraMonthlyPayment: extraMonthlyPayment,
          baseline: baseline,
        );

        final avInterestMinor = AccountValidation.toMinorUnits(
          avalanche.totalInterestPaid,
          currency,
        );
        final sbInterestMinor = AccountValidation.toMinorUnits(
          snowball.totalInterestPaid,
          currency,
        );

        if (avInterestMinor < sbInterestMinor) {
          recommended = 'avalanche';
          final saved = AccountValidation.fromMinorUnits(
            sbInterestMinor - avInterestMinor,
            currency,
          );
          recommendationReason =
              'Avalanche saves $saved in projected interest compared to Snowball over ${avalanche.totalMonths} months.';
        } else if (sbInterestMinor < avInterestMinor) {
          recommended = 'snowball';
          final saved = AccountValidation.fromMinorUnits(
            avInterestMinor - sbInterestMinor,
            currency,
          );
          recommendationReason =
              'Snowball saves $saved in projected interest while clearing smaller balances faster.';
        } else {
          recommended = 'equivalent';
          recommendationReason = eligible.length == 1
              ? 'Only one eligible liability exists, so Avalanche and Snowball produce identical schedules.'
              : 'Avalanche and Snowball incur the same total projected interest; choose Snowball for faster early milestones.';
        }
      }

      return CurrencyDebtPlan(
        currencyCode: currency,
        totalBorrowedOutstanding: AccountValidation.fromMinorUnits(
          borrowedMinor,
          currency,
        ),
        totalLentReceivable: AccountValidation.fromMinorUnits(
          lentMinor,
          currency,
        ),
        activeBorrowedCount: activeBorrowedCount,
        activeLentCount: activeLentCount,
        closedCount: closedCount,
        extraMonthlyPaymentAssumed: AccountValidation.roundForCurrency(
          extraMonthlyPayment,
          currency,
        ),
        loans: items,
        excludedFromOptimization: excluded,
        baseline: baseline,
        avalanche: avalanche,
        snowball: snowball,
        recommendedStrategy: recommended,
        recommendationReason: recommendationReason,
        assumptions: [
          'Hypothetical simulation using stored outstanding balance and APR with stored or labeled estimated EMI.',
          'Interest accrues monthly as round(balance_minor * (APR / 100 / 12)) in $currency minor units.',
          'Under Avalanche/Snowball, freed minimum payments from paid-off loans roll into the next target loan.',
          'Flexible-rate loans are excluded; fees, late penalties, and prepayment charges are not modeled.',
        ],
      );
    }).toList();
  }

  _EligibilityResult _evaluateEligibility(Loan loan, String currencyCode) {
    if (loan.loanType != 'borrowed' || loan.status != 'active') {
      return const _EligibilityResult(
        eligible: false,
        minMonthlyPayment: 0.0,
        source: 'unavailable',
      );
    }

    if (loan.isFlexibleInterest) {
      return const _EligibilityResult(
        eligible: false,
        minMonthlyPayment: 0.0,
        source: 'unavailable',
        reason:
            'Flexible-rate loans are not supported by the fixed-rate simulation.',
      );
    }

    final outstandingMinor = AccountValidation.toMinorUnits(
      loan.outstandingBalance,
      currencyCode,
    );
    if (outstandingMinor <= 0) {
      return const _EligibilityResult(
        eligible: false,
        minMonthlyPayment: 0.0,
        source: 'unavailable',
        reason: 'Outstanding balance is zero.',
      );
    }
    if (!loan.interestRate.isFinite || loan.interestRate < 0) {
      return const _EligibilityResult(
        eligible: false,
        minMonthlyPayment: 0.0,
        source: 'unavailable',
        reason: 'Interest rate must be non-negative.',
      );
    }

    final String source;
    final double rawMinPayment;
    if (loan.emiAmount.isFinite && loan.emiAmount > 0) {
      rawMinPayment = loan.emiAmount;
      source = 'stored_emi';
    } else if (loan.principal > 0 && loan.termMonths > 0) {
      rawMinPayment = loan.calculatedEmi;
      source = 'derived_reducing_emi';
    } else {
      return const _EligibilityResult(
        eligible: false,
        minMonthlyPayment: 0.0,
        source: 'unavailable',
        reason: 'Neither EMI amount nor valid principal/term months exist.',
      );
    }

    final minPaymentMinor = AccountValidation.toMinorUnits(
      rawMinPayment,
      currencyCode,
    );
    if (minPaymentMinor <= 0) {
      return _EligibilityResult(
        eligible: false,
        minMonthlyPayment: 0.0,
        source: source,
        reason: 'Monthly minimum payment rounds to zero in $currencyCode.',
      );
    }

    final firstMonthInterestMinor = _monthlyInterestMinor(
      outstandingMinor,
      loan.interestRate,
    );
    if (loan.interestRate > 0 && minPaymentMinor <= firstMonthInterestMinor) {
      return _EligibilityResult(
        eligible: false,
        minMonthlyPayment: AccountValidation.fromMinorUnits(
          minPaymentMinor,
          currencyCode,
        ),
        source: source,
        reason:
            'Minimum payment does not exceed first-month accrued interest (non-amortizing).',
      );
    }

    return _EligibilityResult(
      eligible: true,
      minMonthlyPayment: AccountValidation.fromMinorUnits(
        minPaymentMinor,
        currencyCode,
      ),
      source: source,
    );
  }

  DebtStrategyResult _simulate({
    required DebtStrategyType strategy,
    required String currencyCode,
    required List<DebtLoanSummary> eligibleLoans,
    required double extraMonthlyPayment,
    DebtStrategyResult? baseline,
  }) {
    final states = eligibleLoans
        .map(
          (loan) => _SimLoan(
            loan: loan,
            remainingMinor: AccountValidation.toMinorUnits(
              loan.outstandingBalance,
              currencyCode,
            ),
            minPaymentMinor: AccountValidation.toMinorUnits(
              loan.minimumMonthlyPayment,
              currencyCode,
            ),
          ),
        )
        .toList();

    final extraPoolMinor = strategy == DebtStrategyType.baseline
        ? 0
        : AccountValidation.toMinorUnits(extraMonthlyPayment, currencyCode);
    final totalInitialMinimumsMinor = states.fold<int>(
      0,
      (sum, item) => sum + item.minPaymentMinor,
    );
    final rolloverBudgetMinor = totalInitialMinimumsMinor + extraPoolMinor;

    final payoffOrder = <String>[];
    var month = 0;
    while (month < maxSimulationMonths &&
        states.any((s) => s.remainingMinor > 0)) {
      month++;

      // 1. Accrue monthly interest for all active balances
      for (final s in states) {
        if (s.remainingMinor <= 0) continue;
        final interestMinor = _monthlyInterestMinor(
          s.remainingMinor,
          s.loan.interestRate,
        );
        s.pendingInterestMinor = interestMinor;
        s.totalInterestMinor += interestMinor;
      }

      // 2. Determine available budget this month
      int budgetMinor;
      if (strategy == DebtStrategyType.baseline) {
        budgetMinor = states
            .where((s) => s.remainingMinor > 0)
            .fold<int>(0, (sum, s) => sum + s.minPaymentMinor);
      } else {
        budgetMinor = rolloverBudgetMinor;
      }

      // 3. Pay required minimum on each active loan
      for (final s in states) {
        if (s.remainingMinor <= 0) continue;
        final balanceDueMinor = s.remainingMinor + s.pendingInterestMinor;
        final paidMinor = math.min(
          math.min(s.minPaymentMinor, balanceDueMinor),
          budgetMinor,
        );
        s.applyPayment(paidMinor, month, payoffOrder);
        budgetMinor -= paidMinor;
      }

      // 4. Allocate extra / rolled-over budget by selected strategy priority
      if (strategy != DebtStrategyType.baseline && budgetMinor > 0) {
        final active = states.where((s) => s.remainingMinor > 0).toList();
        active.sort((a, b) => _comparePriority(strategy, a, b));
        for (final s in active) {
          if (budgetMinor <= 0) break;
          final paidMinor = math.min(s.remainingMinor, budgetMinor);
          s.applyPayment(paidMinor, month, payoffOrder);
          budgetMinor -= paidMinor;
        }
      }
    }

    final completed = states.every((s) => s.remainingMinor == 0);
    var totalPrincipalMinor = 0;
    var totalInterestMinor = 0;
    var totalPaidMinor = 0;

    final items = states.map((s) {
      totalPrincipalMinor += s.totalPrincipalPaidMinor;
      totalInterestMinor += s.totalInterestMinor;
      totalPaidMinor += s.totalPaidMinor;
      return DebtPayoffItem(
        loanId: s.loan.loanId,
        lenderName: s.loan.borrowerLenderName,
        startingBalance: s.loan.outstandingBalance,
        annualRate: s.loan.interestRate,
        minimumMonthlyPayment: s.loan.minimumMonthlyPayment,
        payoffMonth: s.payoffMonth ?? maxSimulationMonths,
        totalInterestPaid: AccountValidation.fromMinorUnits(
          s.totalInterestMinor,
          currencyCode,
        ),
        totalPaid: AccountValidation.fromMinorUnits(
          s.totalPaidMinor,
          currencyCode,
        ),
      );
    }).toList();

    final baseMonths = baseline?.totalMonths ?? month;
    final baseInterestMinor = baseline == null
        ? totalInterestMinor
        : AccountValidation.toMinorUnits(
            baseline.totalInterestPaid,
            currencyCode,
          );

    return DebtStrategyResult(
      strategy: strategy,
      currencyCode: currencyCode,
      totalMonths: month,
      monthsSavedVsBaseline: math.max(0, baseMonths - month),
      totalPrincipalPaid: AccountValidation.fromMinorUnits(
        totalPrincipalMinor,
        currencyCode,
      ),
      totalInterestPaid: AccountValidation.fromMinorUnits(
        totalInterestMinor,
        currencyCode,
      ),
      interestSavedVsBaseline: AccountValidation.fromMinorUnits(
        math.max(0, baseInterestMinor - totalInterestMinor),
        currencyCode,
      ),
      totalPaid: AccountValidation.fromMinorUnits(totalPaidMinor, currencyCode),
      completedWithinHorizon: completed,
      payoffOrder: payoffOrder,
      loanResults: items,
    );
  }

  int _comparePriority(DebtStrategyType strategy, _SimLoan a, _SimLoan b) {
    if (strategy == DebtStrategyType.avalanche) {
      final rateCmp = b.loan.interestRate.compareTo(a.loan.interestRate);
      if (rateCmp != 0) return rateCmp;
      final balCmp = a.remainingMinor.compareTo(b.remainingMinor);
      if (balCmp != 0) return balCmp;
      return a.loan.loanId.compareTo(b.loan.loanId);
    } else {
      final balCmp = a.remainingMinor.compareTo(b.remainingMinor);
      if (balCmp != 0) return balCmp;
      final rateCmp = b.loan.interestRate.compareTo(a.loan.interestRate);
      if (rateCmp != 0) return rateCmp;
      return a.loan.loanId.compareTo(b.loan.loanId);
    }
  }

  int _monthlyInterestMinor(int balanceMinor, double annualRatePercent) {
    if (balanceMinor <= 0 || annualRatePercent <= 0) return 0;
    final interest = balanceMinor * (annualRatePercent / 100.0 / 12.0);
    return interest.round();
  }
}

class _EligibilityResult {
  final bool eligible;
  final double minMonthlyPayment;
  final String source;
  final String? reason;

  const _EligibilityResult({
    required this.eligible,
    required this.minMonthlyPayment,
    required this.source,
    this.reason,
  });
}

class _SimLoan {
  final DebtLoanSummary loan;
  int remainingMinor;
  final int minPaymentMinor;
  int pendingInterestMinor = 0;
  int totalInterestMinor = 0;
  int totalPaidMinor = 0;
  int totalPrincipalPaidMinor = 0;
  int? payoffMonth;

  _SimLoan({
    required this.loan,
    required this.remainingMinor,
    required this.minPaymentMinor,
  });

  void applyPayment(int paymentMinor, int month, List<String> payoffOrder) {
    if (paymentMinor <= 0) return;
    final interestCovered = math.min(paymentMinor, pendingInterestMinor);
    pendingInterestMinor -= interestCovered;
    final principalCovered = math.min(
      paymentMinor - interestCovered,
      remainingMinor,
    );
    remainingMinor -= principalCovered;
    // Unpaid accrued interest (if capped by budget) capitalizes cleanly into remaining balance
    if (pendingInterestMinor > 0) {
      remainingMinor += pendingInterestMinor;
      pendingInterestMinor = 0;
    }
    totalPaidMinor += paymentMinor;
    totalPrincipalPaidMinor += principalCovered;
    if (remainingMinor == 0 && payoffMonth == null) {
      payoffMonth = month;
      payoffOrder.add(loan.loanId);
    }
  }
}
