class TaxCategoryTag {
  static const List<String> classifications = [
    'taxable_income',
    'exempt_income',
    'deductible_expense',
    'tax_paid',
    'non_taxable',
  ];

  final String id;
  final String ownerId;
  final String categoryId;
  final String taxClassification;
  final String? sectionLabel;
  final String? notes;
  final DateTime updatedAt;

  const TaxCategoryTag({
    required this.id,
    required this.ownerId,
    required this.categoryId,
    required this.taxClassification,
    this.sectionLabel,
    this.notes,
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'owner_id': ownerId,
        'category_id': categoryId,
        'tax_classification': taxClassification,
        'section_label': sectionLabel,
        'notes': notes,
        'updated_at': updatedAt.toIso8601String(),
      };

  factory TaxCategoryTag.fromMap(Map<String, dynamic> map) {
    return TaxCategoryTag(
      id: map['id'] as String,
      ownerId: map['owner_id'] as String,
      categoryId: map['category_id'] as String,
      taxClassification: map['tax_classification'] as String,
      sectionLabel: map['section_label'] as String?,
      notes: map['notes'] as String?,
      updatedAt:
          DateTime.tryParse(map['updated_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class TaxCategoryBreakdown {
  final String categoryId;
  final String categoryName;
  final String transactionType;
  final String? classification;
  final String? sectionLabel;
  final double actualAmount;
  final int transactionCount;

  const TaxCategoryBreakdown({
    required this.categoryId,
    required this.categoryName,
    required this.transactionType,
    this.classification,
    this.sectionLabel,
    required this.actualAmount,
    required this.transactionCount,
  });
}

class CurrencyTaxSummary {
  final String currencyCode;
  final int financialYearStartYear;
  final int financialYearStartMonth;
  final DateTime periodStart;
  final DateTime periodEnd;

  // Actual recorded totals
  final double taxableIncomeActual;
  final double exemptIncomeActual;
  final double deductibleExpenseActual;
  final double taxPaidActual;
  final double nonTaxableActual;
  final double unclassifiedIncomeActual;
  final double unclassifiedExpenseActual;
  final int unclassifiedTransactionCount;
  final int uncategorizedTransactionCount;
  final int excludedPendingCount;

  // Explicitly labeled hypothetical/estimated outputs
  final double estimatedTaxableBase;
  final double? assumedEffectiveRatePercent;
  final double? estimatedGrossTax;
  final double? estimatedRemainingOrRefund;

  final List<TaxCategoryBreakdown> categoryBreakdowns;
  final List<String> warnings;

  const CurrencyTaxSummary({
    required this.currencyCode,
    required this.financialYearStartYear,
    required this.financialYearStartMonth,
    required this.periodStart,
    required this.periodEnd,
    required this.taxableIncomeActual,
    required this.exemptIncomeActual,
    required this.deductibleExpenseActual,
    required this.taxPaidActual,
    required this.nonTaxableActual,
    required this.unclassifiedIncomeActual,
    required this.unclassifiedExpenseActual,
    required this.unclassifiedTransactionCount,
    required this.uncategorizedTransactionCount,
    required this.excludedPendingCount,
    required this.estimatedTaxableBase,
    this.assumedEffectiveRatePercent,
    this.estimatedGrossTax,
    this.estimatedRemainingOrRefund,
    required this.categoryBreakdowns,
    required this.warnings,
  });
}
