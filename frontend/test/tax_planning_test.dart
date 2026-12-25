import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/features/tax_planning/data/tax_estimator.dart';

void main() {
  test('tax estimate deducts and never produces negative taxable income', () {
    final estimate = TaxEstimate.calculate(
      grossIncome: 100000,
      deductions: 120000,
      effectiveRate: 10,
    );

    expect(estimate.taxableIncome, 0);
    expect(estimate.estimatedTax, 0);

    final positive = TaxEstimate.calculate(
      grossIncome: 100000,
      deductions: 10000,
      effectiveRate: 20,
    );
    expect(positive.taxableIncome, 90000);
    expect(positive.estimatedTax, 18000);
  });
}
