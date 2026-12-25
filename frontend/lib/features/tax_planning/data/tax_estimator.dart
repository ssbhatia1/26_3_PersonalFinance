class TaxEstimate {
  final double grossIncome;
  final double deductions;
  final double taxableIncome;
  final double effectiveRate;
  final double estimatedTax;

  const TaxEstimate({
    required this.grossIncome,
    required this.deductions,
    required this.taxableIncome,
    required this.effectiveRate,
    required this.estimatedTax,
  });

  static TaxEstimate calculate({
    required double grossIncome,
    required double deductions,
    required double effectiveRate,
  }) {
    final taxable = (grossIncome - deductions)
        .clamp(0.0, double.infinity)
        .toDouble();
    final tax = taxable * effectiveRate / 100.0;
    return TaxEstimate(
      grossIncome: grossIncome,
      deductions: deductions,
      taxableIncome: taxable,
      effectiveRate: effectiveRate,
      estimatedTax: tax,
    );
  }
}
