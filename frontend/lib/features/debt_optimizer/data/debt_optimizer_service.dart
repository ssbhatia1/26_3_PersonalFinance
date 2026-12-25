import '../../loans/data/models/loan.dart';

class DebtPlanItem {
  final String loanId;
  final String name;
  final double balance;
  final double rate;
  final int payoffOrder;

  const DebtPlanItem({
    required this.loanId,
    required this.name,
    required this.balance,
    required this.rate,
    required this.payoffOrder,
  });
}

class DebtOptimizationService {
  static List<DebtPlanItem> buildPlan(List<Loan> loans, String strategy) {
    final active = loans
        .where(
          (loan) =>
              loan.isBorrowed && loan.isActive && loan.outstandingBalance > 0,
        )
        .toList();
    if (strategy == 'avalanche') {
      active.sort((a, b) => b.interestRate.compareTo(a.interestRate));
    } else {
      active.sort(
        (a, b) => a.outstandingBalance.compareTo(b.outstandingBalance),
      );
    }
    return [
      for (var i = 0; i < active.length; i++)
        DebtPlanItem(
          loanId: active[i].id,
          name: active[i].borrowerLenderName,
          balance: active[i].outstandingBalance,
          rate: active[i].interestRate,
          payoffOrder: i + 1,
        ),
    ];
  }
}
