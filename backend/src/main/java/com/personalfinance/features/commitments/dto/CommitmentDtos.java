package com.personalfinance.features.commitments.dto;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

public final class CommitmentDtos {
    private CommitmentDtos() {
    }

    public record CommitmentItem(
            String id,
            String sourceType,
            String title,
            String merchantKey,
            String currencyCode,
            long lastAmountMinor,
            long normalizedMonthlyMinor,
            long normalizedAnnualMinor,
            String frequency,
            String status,
            String confidence,
            boolean uncertain,
            String uncertaintyReason,
            int occurrenceCount,
            Instant lastOccurredAtUtc,
            LocalDate nextDueDate
    ) {
    }

    public record CurrencyCommitmentSummary(
            String currencyCode,
            long monthlyCommitmentMinor,
            long annualCommitmentMinor,
            int activeCount,
            int pausedCount,
            int reviewNeededCount
    ) {
    }

    public record DuplicateScheduleGroup(
            String merchantKey,
            String currencyCode,
            List<String> scheduleIds,
            String reason
    ) {
    }

    public record CommitmentAnalysisResponse(
            Instant generatedAtUtc,
            List<CurrencyCommitmentSummary> currencySummaries,
            List<CommitmentItem> commitments,
            List<DuplicateScheduleGroup> duplicateGroups,
            List<String> disclaimers
    ) {
    }
}
