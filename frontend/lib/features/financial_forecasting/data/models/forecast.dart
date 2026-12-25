class FinancialForecast {
  final String id;
  final String ownerId;
  final String baseCurrency;
  final int horizonMonths;
  final double projectedIncome;
  final double projectedExpense;
  final double projectedSavings;
  final Map<String, dynamic> assumptions;
  final DateTime createdAt;

  const FinancialForecast({
    required this.id,
    required this.ownerId,
    required this.baseCurrency,
    required this.horizonMonths,
    required this.projectedIncome,
    required this.projectedExpense,
    required this.projectedSavings,
    required this.assumptions,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'owner_id': ownerId,
    'base_currency': baseCurrency,
    'horizon_months': horizonMonths,
    'projected_income': projectedIncome,
    'projected_expense': projectedExpense,
    'projected_savings': projectedSavings,
    'assumptions_json': assumptions,
    'created_at': createdAt.toIso8601String(),
  };
}
