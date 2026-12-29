enum DebtStrategyType { baseline, avalanche, snowball }

class DebtLoanSummary {
  final String loanId;
  final String borrowerLenderName;
  final String accountId;
  final String accountName;
  final String currencyCode;
  final String loanType; // 'borrowed' | 'lent'
  final String status; // 'active' | 'closed'
  final double principal;
  final double outstandingBalance;
  final double interestRate;
  final int termMonths;
  final double minimumMonthlyPayment;
  final String minimumPaymentSource; // 'stored_emi' | 'derived_reducing_emi' | 'unavailable'
  final int repaymentCount;
  final double totalPrincipalRepaid;
  final double totalInterestPaidHistorical;
  final bool eligibleForOptimization;
  final String? exclusionReason;

  const DebtLoanSummary({
    required this.loanId,
    required this.borrowerLenderName,
    required this.accountId,
    required this.accountName,
    required this.currencyCode,
    required this.loanType,
    required this.status,
    required this.principal,
    required this.outstandingBalance,
    required this.interestRate,
    required this.termMonths,
    required this.minimumMonthlyPayment,
    required this.minimumPaymentSource,
    required this.repaymentCount,
    required this.totalPrincipalRepaid,
    required this.totalInterestPaidHistorical,
    required this.eligibleForOptimization,
    this.exclusionReason,
  });
}

class DebtPayoffItem {
  final String loanId;
  final String lenderName;
  final double startingBalance;
  final double annualRate;
  final double minimumMonthlyPayment;
  final int payoffMonth;
  final double totalInterestPaid;
  final double totalPaid;

  const DebtPayoffItem({
    required this.loanId,
    required this.lenderName,
    required this.startingBalance,
    required this.annualRate,
    required this.minimumMonthlyPayment,
    required this.payoffMonth,
    required this.totalInterestPaid,
    required this.totalPaid,
  });
}

class DebtStrategyResult {
  final DebtStrategyType strategy;
  final String currencyCode;
  final int totalMonths;
  final int monthsSavedVsBaseline;
  final double totalPrincipalPaid;
  final double totalInterestPaid;
  final double interestSavedVsBaseline;
  final double totalPaid;
  final bool completedWithinHorizon;
  final List<String> payoffOrder;
  final List<DebtPayoffItem> loanResults;

  const DebtStrategyResult({
    required this.strategy,
    required this.currencyCode,
    required this.totalMonths,
    required this.monthsSavedVsBaseline,
    required this.totalPrincipalPaid,
    required this.totalInterestPaid,
    required this.interestSavedVsBaseline,
    required this.totalPaid,
    required this.completedWithinHorizon,
    required this.payoffOrder,
    required this.loanResults,
  });
}

class CurrencyDebtPlan {
  final String currencyCode;
  final double totalBorrowedOutstanding;
  final double totalLentReceivable;
  final int activeBorrowedCount;
  final int activeLentCount;
  final int closedCount;
  final double extraMonthlyPaymentAssumed;
  final List<DebtLoanSummary> loans;
  final List<DebtLoanSummary> excludedFromOptimization;
  final DebtStrategyResult? baseline;
  final DebtStrategyResult? avalanche;
  final DebtStrategyResult? snowball;
  final String? recommendedStrategy; // 'avalanche' | 'snowball' | 'equivalent'
  final String recommendationReason;
  final List<String> assumptions;

  const CurrencyDebtPlan({
    required this.currencyCode,
    required this.totalBorrowedOutstanding,
    required this.totalLentReceivable,
    required this.activeBorrowedCount,
    required this.activeLentCount,
    required this.closedCount,
    required this.extraMonthlyPaymentAssumed,
    required this.loans,
    required this.excludedFromOptimization,
    this.baseline,
    this.avalanche,
    this.snowball,
    this.recommendedStrategy,
    required this.recommendationReason,
    required this.assumptions,
  });
}
