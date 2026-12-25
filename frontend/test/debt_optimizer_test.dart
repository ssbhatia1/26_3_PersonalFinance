import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/features/debt_optimizer/data/debt_optimizer_service.dart';
import 'package:personal_finance/features/loans/data/models/loan.dart';

void main() {
  test('snowball and avalanche produce deterministic distinct priorities', () {
    final now = DateTime.now();
    final loans = [
      Loan(
        id: 'small-low-rate',
        accountId: 'a',
        borrowerLenderName: 'Small loan',
        loanType: 'borrowed',
        principal: 1000,
        interestRate: 5,
        outstandingBalance: 100,
        startDate: now,
      ),
      Loan(
        id: 'large-high-rate',
        accountId: 'a',
        borrowerLenderName: 'Large loan',
        loanType: 'borrowed',
        principal: 5000,
        interestRate: 18,
        outstandingBalance: 4000,
        startDate: now,
      ),
    ];

    final snowball = DebtOptimizationService.buildPlan(loans, 'snowball');
    final avalanche = DebtOptimizationService.buildPlan(loans, 'avalanche');

    expect(snowball.first.loanId, 'small-low-rate');
    expect(avalanche.first.loanId, 'large-high-rate');
  });
}
