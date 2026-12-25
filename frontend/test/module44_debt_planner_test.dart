import 'package:flutter_test/flutter_test.dart';

import 'package:personal_finance/features/accounts/data/models/account.dart';
import 'package:personal_finance/features/accounts/data/models/account_validation.dart';
import 'package:personal_finance/features/debt_planner/data/services/debt_optimization_service.dart';
import 'package:personal_finance/features/loans/data/models/loan.dart';
import 'package:personal_finance/features/loans/data/models/loan_repayment.dart';

void main() {
  const service = DebtOptimizationService();

  Account makeAccount(String id, String name, String currency) => Account(
    id: id,
    userId: 'u1',
    name: name,
    type: 'bank',
    currency: currency,
    openingBalance: 10000,
    currentBalance: 10000,
  );

  Loan makeLoan({
    required String id,
    required String name,
    required String accountId,
    required double principal,
    required double outstanding,
    double interestRate = 0,
    int termMonths = 12,
    double emiAmount = 0,
    bool isFlexibleInterest = false,
    String loanType = 'borrowed',
    String status = 'active',
  }) => Loan(
    id: id,
    borrowerLenderName: name,
    loanType: loanType,
    accountId: accountId,
    principal: principal,
    outstandingBalance: outstanding,
    interestRate: interestRate,
    isFlexibleInterest: isFlexibleInterest,
    startDate: DateTime(2025, 1, 1),
    termMonths: termMonths,
    emiAmount: emiAmount,
    status: status,
  );

  test('returns empty list when no loans exist', () {
    final plans = service.buildPlans(
      loans: const [],
      accountsById: const {},
      repaymentsByLoanId: const {},
    );
    expect(plans, isEmpty);
  });

  test('rejects negative extra monthly payment', () {
    expect(
      () => service.buildPlans(
        loans: const [],
        accountsById: const {},
        repaymentsByLoanId: const {},
        extraMonthlyPayment: -10,
      ),
      throwsArgumentError,
    );
  });

  test(
    'avalanche saves at least as much interest as snowball on high-rate debt',
    () {
      final accounts = {'acc_inr': makeAccount('acc_inr', 'INR Bank', 'INR')};
      final loans = [
        makeLoan(
          id: 'small_low',
          name: 'Small Low-Rate Loan',
          accountId: 'acc_inr',
          principal: 10000,
          outstanding: 10000,
          interestRate: 5.0,
          termMonths: 12,
          emiAmount: 860.0,
        ),
        makeLoan(
          id: 'large_high',
          name: 'Large High-Rate Loan',
          accountId: 'acc_inr',
          principal: 50000,
          outstanding: 50000,
          interestRate: 24.0,
          termMonths: 24,
          emiAmount: 2644.0,
        ),
      ];
      final repayments = <String, List<LoanRepayment>>{
        'small_low': [
          LoanRepayment(
            id: 'r1',
            loanId: 'small_low',
            paymentAmount: 1000,
            principalAmount: 900,
            interestAmount: 100,
            paymentDate: DateTime(2025, 2, 1),
            accountId: 'acc_inr',
            createdAt: DateTime(2025, 2, 1),
          ),
        ],
      };

      final plans = service.buildPlans(
        loans: loans,
        accountsById: accounts,
        repaymentsByLoanId: repayments,
        extraMonthlyPayment: 1500,
      );

      expect(plans, hasLength(1));
      final plan = plans.single;
      expect(plan.currencyCode, 'INR');
      expect(plan.activeBorrowedCount, 2);
      expect(plan.avalanche!.completedWithinHorizon, isTrue);
      expect(plan.snowball!.completedWithinHorizon, isTrue);
      expect(
        plan.avalanche!.totalInterestPaid,
        lessThanOrEqualTo(plan.snowball!.totalInterestPaid),
      );
      expect(
        plan.avalanche!.totalInterestPaid,
        lessThan(plan.baseline!.totalInterestPaid),
      );
    },
  );

  test(
    'separates currencies (JPY 0-decimal vs INR 2-decimal) and excludes lent/closed',
    () {
      final accounts = {
        'acc_inr': makeAccount('acc_inr', 'INR Bank', 'INR'),
        'acc_jpy': makeAccount('acc_jpy', 'JPY Bank', 'JPY'),
      };
      final loans = [
        makeLoan(
          id: 'inr_lent',
          name: 'Friend Loan',
          accountId: 'acc_inr',
          principal: 5000,
          outstanding: 5000,
          loanType: 'lent',
        ),
        makeLoan(
          id: 'inr_closed',
          name: 'Old Loan',
          accountId: 'acc_inr',
          principal: 10000,
          outstanding: 0,
          status: 'closed',
        ),
        makeLoan(
          id: 'jpy_active',
          name: 'JPY Auto Loan',
          accountId: 'acc_jpy',
          principal: 100000,
          outstanding: 100000,
          interestRate: 3.0,
          termMonths: 12,
          emiAmount: 8500,
        ),
      ];

      final plans = service.buildPlans(
        loans: loans,
        accountsById: accounts,
        repaymentsByLoanId: const {},
      );
      expect(plans.map((p) => p.currencyCode).toList(), ['INR', 'JPY']);

      final inr = plans.firstWhere((p) => p.currencyCode == 'INR');
      expect(inr.activeBorrowedCount, 0);
      expect(inr.activeLentCount, 1);
      expect(inr.closedCount, 1);

      final jpy = plans.firstWhere((p) => p.currencyCode == 'JPY');
      expect(jpy.activeBorrowedCount, 1);
      expect(jpy.baseline!.completedWithinHorizon, isTrue);
    },
  );

  test(
    'excludes non-amortizing loan where EMI does not cover first-month interest',
    () {
      final accounts = {'acc_inr': makeAccount('acc_inr', 'INR Bank', 'INR')};
      final loans = [
        makeLoan(
          id: 'underpaid',
          name: 'Negative Amortization',
          accountId: 'acc_inr',
          principal: 100000,
          outstanding: 100000,
          interestRate: 24.0,
          emiAmount: 500.0,
        ),
      ];

      final plans = service.buildPlans(
        loans: loans,
        accountsById: accounts,
        repaymentsByLoanId: const {},
      );
      expect(
        plans.single.loans.where((l) => l.eligibleForOptimization),
        isEmpty,
      );
      expect(plans.single.excludedFromOptimization, hasLength(1));
    },
  );

  test(
    'fixed-rate single-loan schedule conserves principal, interest, and payment',
    () {
      final plan = service.buildPlans(
        loans: [
          makeLoan(
            id: 'fixed',
            name: 'Fixed APR',
            accountId: 'acc_inr',
            principal: 100,
            outstanding: 100,
            interestRate: 12,
            emiAmount: 51,
          ),
        ],
        accountsById: {'acc_inr': makeAccount('acc_inr', 'INR Bank', 'INR')},
        repaymentsByLoanId: const {},
      );

      final result = plan.single.baseline!;
      expect(result.completedWithinHorizon, isTrue);
      expect(result.totalMonths, 2);
      expect(result.totalPrincipalPaid, 100);
      expect(result.totalInterestPaid, 1.5);
      expect(result.totalPaid, 101.5);
      expect(
        result.totalPaid,
        closeTo(result.totalPrincipalPaid + result.totalInterestPaid, 0.000001),
      );
      expect(result.loanResults.single.payoffMonth, 2);
      expect(result.loanResults.single.totalPaid, 101.5);
    },
  );

  test(
    'shared parity fixture orders snowball and avalanche and conserves totals',
    () {
      final loans = [
        makeLoan(
          id: 'small_zero',
          name: 'Small zero APR',
          accountId: 'acc_inr',
          principal: 10,
          outstanding: 10,
          interestRate: 0,
          emiAmount: 1,
        ),
        makeLoan(
          id: 'large_high',
          name: 'Large 12 percent APR',
          accountId: 'acc_inr',
          principal: 20,
          outstanding: 20,
          interestRate: 12,
          emiAmount: 1,
        ),
      ];
      final account = makeAccount('acc_inr', 'INR Bank', 'INR');
      final before = loans.map((loan) => loan.toMap()).toList();
      final accountBefore = account.toMap();

      final plan = service
          .buildPlans(
            loans: loans,
            accountsById: {'acc_inr': account},
            repaymentsByLoanId: const {},
            extraMonthlyPayment: 30,
          )
          .single;

      expect(plan.avalanche!.payoffOrder, ['large_high', 'small_zero']);
      expect(plan.snowball!.payoffOrder, ['small_zero', 'large_high']);
      for (final result in [plan.avalanche!, plan.snowball!]) {
        expect(result.totalMonths, 1);
        expect(result.totalPrincipalPaid, 30);
        expect(result.totalInterestPaid, 0.2);
        expect(result.totalPaid, 30.2);
        expect(
          result.totalPaid,
          closeTo(
            result.totalPrincipalPaid + result.totalInterestPaid,
            0.000001,
          ),
        );
      }
      expect(loans.map((loan) => loan.toMap()).toList(), before);
      expect(account.toMap(), accountBefore);
    },
  );

  test(
    'zero-interest payoff caps the final installment at the remaining balance',
    () {
      final result = service
          .buildPlans(
            loans: [
              makeLoan(
                id: 'zero',
                name: 'Zero APR',
                accountId: 'acc_inr',
                principal: 100,
                outstanding: 100,
                emiAmount: 33.33,
              ),
            ],
            accountsById: {
              'acc_inr': makeAccount('acc_inr', 'INR Bank', 'INR'),
            },
            repaymentsByLoanId: const {},
          )
          .single
          .baseline!;

      expect(result.completedWithinHorizon, isTrue);
      expect(result.totalMonths, 4);
      expect(result.totalPrincipalPaid, 100);
      expect(result.totalInterestPaid, 0);
      expect(result.totalPaid, 100);
      expect(result.loanResults.single.totalPaid, 100);
    },
  );

  test(
    'outstanding balance below the scheduled minimum pays only the amount due',
    () {
      final result = service
          .buildPlans(
            loans: [
              makeLoan(
                id: 'small_balance',
                name: 'Small remaining balance',
                accountId: 'acc_inr',
                principal: 100,
                outstanding: 25,
                emiAmount: 100,
              ),
            ],
            accountsById: {
              'acc_inr': makeAccount('acc_inr', 'INR Bank', 'INR'),
            },
            repaymentsByLoanId: const {},
          )
          .single
          .baseline!;

      expect(result.completedWithinHorizon, isTrue);
      expect(result.totalMonths, 1);
      expect(result.totalPrincipalPaid, 25);
      expect(result.totalInterestPaid, 0);
      expect(result.totalPaid, 25);
    },
  );

  test(
    'missing EMI is explicitly labeled as an estimated reducing-balance payment',
    () {
      final plan = service
          .buildPlans(
            loans: [
              makeLoan(
                id: 'derived',
                name: 'Missing EMI',
                accountId: 'acc_inr',
                principal: 10000,
                outstanding: 1000,
                interestRate: 0,
                termMonths: 12,
              ),
            ],
            accountsById: {
              'acc_inr': makeAccount('acc_inr', 'INR Bank', 'INR'),
            },
            repaymentsByLoanId: const {},
          )
          .single;

      expect(plan.loans.single.minimumPaymentSource, 'derived_reducing_emi');
      expect(plan.loans.single.minimumMonthlyPayment, 833.33);
      expect(plan.baseline!.completedWithinHorizon, isTrue);
      expect(plan.baseline!.totalPaid, 1000);
    },
  );

  test(
    'rounds monthly interest half-up at the currency minor-unit boundary',
    () {
      final result = service
          .buildPlans(
            loans: [
              makeLoan(
                id: 'half_minor',
                name: 'Half minor unit',
                accountId: 'acc_inr',
                principal: 0.01,
                outstanding: 0.01,
                interestRate: 600,
                emiAmount: 0.02,
              ),
            ],
            accountsById: {
              'acc_inr': makeAccount('acc_inr', 'INR Bank', 'INR'),
            },
            repaymentsByLoanId: const {},
          )
          .single
          .baseline!;

      expect(result.totalPrincipalPaid, 0.01);
      expect(result.totalInterestPaid, 0.01);
      expect(result.totalPaid, 0.02);
    },
  );

  test('reports the 600-month horizon without claiming payoff', () {
    final result = service
        .buildPlans(
          loans: [
            makeLoan(
              id: 'long',
              name: 'Long payoff',
              accountId: 'acc_inr',
              principal: 10,
              outstanding: 10,
              interestRate: 0,
              termMonths: 0,
              emiAmount: 0.01,
            ),
          ],
          accountsById: {'acc_inr': makeAccount('acc_inr', 'INR Bank', 'INR')},
          repaymentsByLoanId: const {},
        )
        .single
        .baseline!;

    expect(result.totalMonths, DebtOptimizationService.maxSimulationMonths);
    expect(result.completedWithinHorizon, isFalse);
    expect(result.totalPrincipalPaid, 6);
    expect(result.totalInterestPaid, 0);
    expect(result.totalPaid, 6);
    expect(
      result.totalPaid,
      closeTo(result.totalPrincipalPaid + result.totalInterestPaid, 0.000001),
    );
  });

  test('excludes flexible-rate loans from fixed-rate projections', () {
    final plan = service
        .buildPlans(
          loans: [
            makeLoan(
              id: 'flexible',
              name: 'Variable rate',
              accountId: 'acc_inr',
              principal: 1000,
              outstanding: 1000,
              interestRate: 12,
              emiAmount: 100,
              isFlexibleInterest: true,
            ),
          ],
          accountsById: {'acc_inr': makeAccount('acc_inr', 'INR Bank', 'INR')},
          repaymentsByLoanId: const {},
        )
        .single;

    expect(plan.baseline, isNull);
    expect(
      plan.excludedFromOptimization.single.exclusionReason,
      contains('Flexible-rate'),
    );
  });

  test(
    'keeps three-digit and zero-digit currencies in separate minor-unit plans',
    () {
      expect(AccountValidation.decimalDigitsForCurrency('CLP'), 0);
      expect(AccountValidation.decimalDigitsForCurrency('IQD'), 3);
      final plans = service.buildPlans(
        loans: [
          makeLoan(
            id: 'kwd',
            name: 'KWD loan',
            accountId: 'acc_kwd',
            principal: 1,
            outstanding: 1,
            emiAmount: 1,
          ),
          makeLoan(
            id: 'jpy',
            name: 'JPY loan',
            accountId: 'acc_jpy',
            principal: 100,
            outstanding: 100,
            emiAmount: 100,
          ),
        ],
        accountsById: {
          'acc_kwd': makeAccount('acc_kwd', 'KWD Bank', 'KWD'),
          'acc_jpy': makeAccount('acc_jpy', 'JPY Bank', 'JPY'),
        },
        repaymentsByLoanId: const {},
        extraMonthlyPayment: 100,
      );

      expect(plans.map((plan) => plan.currencyCode), ['JPY', 'KWD']);
      expect(plans.first.baseline!.totalPrincipalPaid, 100);
      expect(plans.last.baseline!.totalPrincipalPaid, 1);
      expect(plans.first.extraMonthlyPaymentAssumed, 100);
      expect(plans.last.extraMonthlyPaymentAssumed, 100);
    },
  );
}
