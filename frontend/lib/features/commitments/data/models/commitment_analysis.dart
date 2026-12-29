class CommitmentItem {
  final String id;
  final String sourceType; // 'recurring_schedule' | 'inferred_merchant'
  final String title;
  final String merchantKey;
  final String currencyCode;
  final double lastAmount;
  final double normalizedMonthlyAmount;
  final double normalizedAnnualAmount;
  final String frequency;
  final String status; // 'active' | 'paused' | 'duplicate_candidate' | 'amount_changed' | 'review_needed' | 'confirmed'
  final String confidence; // 'high' | 'medium' | 'low'
  final bool uncertain;
  final String? uncertaintyReason;
  final int occurrenceCount;
  final DateTime? lastOccurredAt;
  final DateTime? nextDueDate;

  const CommitmentItem({
    required this.id,
    required this.sourceType,
    required this.title,
    required this.merchantKey,
    required this.currencyCode,
    required this.lastAmount,
    required this.normalizedMonthlyAmount,
    required this.normalizedAnnualAmount,
    required this.frequency,
    required this.status,
    required this.confidence,
    required this.uncertain,
    this.uncertaintyReason,
    required this.occurrenceCount,
    this.lastOccurredAt,
    this.nextDueDate,
  });
}

class CurrencyCommitmentSummary {
  final String currencyCode;
  final double monthlyCommitmentAmount;
  final double annualCommitmentAmount;
  final int activeCount;
  final int pausedCount;
  final int reviewNeededCount;

  const CurrencyCommitmentSummary({
    required this.currencyCode,
    required this.monthlyCommitmentAmount,
    required this.annualCommitmentAmount,
    required this.activeCount,
    required this.pausedCount,
    required this.reviewNeededCount,
  });
}

class DuplicateScheduleGroup {
  final String merchantKey;
  final String currencyCode;
  final List<String> scheduleIds;
  final String reason;

  const DuplicateScheduleGroup({
    required this.merchantKey,
    required this.currencyCode,
    required this.scheduleIds,
    required this.reason,
  });
}

class CommitmentAnalysis {
  final DateTime generatedAtUtc;
  final List<CurrencyCommitmentSummary> currencySummaries;
  final List<CommitmentItem> commitments;
  final List<DuplicateScheduleGroup> duplicateGroups;
  final List<String> disclaimers;

  const CommitmentAnalysis({
    required this.generatedAtUtc,
    required this.currencySummaries,
    required this.commitments,
    required this.duplicateGroups,
    required this.disclaimers,
  });
}
