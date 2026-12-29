package com.personalfinance.features.commitments.service;

import com.personalfinance.features.commitments.dto.CommitmentDtos.CommitmentAnalysisResponse;
import com.personalfinance.features.commitments.dto.CommitmentDtos.CommitmentItem;
import com.personalfinance.features.commitments.dto.CommitmentDtos.CurrencyCommitmentSummary;
import com.personalfinance.features.commitments.dto.CommitmentDtos.DuplicateScheduleGroup;
import com.personalfinance.features.recurringtransactions.entity.RecurringTransactionEntity;
import com.personalfinance.features.recurringtransactions.entity.RecurringType;
import com.personalfinance.features.recurringtransactions.repository.RecurringTransactionRepository;
import com.personalfinance.features.transactions.entity.TransactionEntity;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Clock;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;

@Service
public class CommitmentAnalyzerService {
    private final RecurringTransactionRepository recurringRepository;
    private final TransactionRepository transactionRepository;
    private final Clock clock;

    @Autowired
    public CommitmentAnalyzerService(
            RecurringTransactionRepository recurringRepository,
            TransactionRepository transactionRepository
    ) {
        this(recurringRepository, transactionRepository, Clock.systemUTC());
    }

    public CommitmentAnalyzerService(
            RecurringTransactionRepository recurringRepository,
            TransactionRepository transactionRepository,
            Clock clock
    ) {
        this.recurringRepository = recurringRepository;
        this.transactionRepository = transactionRepository;
        this.clock = clock;
    }

    @Transactional(readOnly = true)
    public CommitmentAnalysisResponse analyze(String ownerId, Set<String> dismissedKeys) {
        Set<String> dismissed = dismissedKeys == null ? Set.of() : dismissedKeys;
        List<RecurringTransactionEntity> schedules =
                recurringRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByNextExecutionDateAsc(ownerId);
        List<TransactionEntity> transactions =
                transactionRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc(ownerId);

        List<CommitmentItem> items = new ArrayList<>();
        Set<String> coveredScheduleKeys = new HashSet<>();
        Map<String, List<RecurringTransactionEntity>> scheduleGroups = new LinkedHashMap<>();

        for (RecurringTransactionEntity schedule : schedules) {
            if (schedule.getType() != RecurringType.EXPENSE) {
                continue;
            }
            String merchantKey = normalizeKey(schedule.getTitle());
            String currency = schedule.getCurrencyCode().trim().toUpperCase(Locale.ROOT);
            String pairKey = currency + "::" + merchantKey;
            coveredScheduleKeys.add(pairKey);
            scheduleGroups.computeIfAbsent(pairKey, k -> new ArrayList<>()).add(schedule);
        }

        List<DuplicateScheduleGroup> duplicateGroups = new ArrayList<>();
        for (Map.Entry<String, List<RecurringTransactionEntity>> entry : scheduleGroups.entrySet()) {
            List<RecurringTransactionEntity> group = entry.getValue();
            boolean hasDuplicate = group.size() > 1;
            if (hasDuplicate) {
                String[] parts = entry.getKey().split("::", 2);
                duplicateGroups.add(new DuplicateScheduleGroup(
                        parts[1],
                        parts[0],
                        group.stream().map(RecurringTransactionEntity::getId).toList(),
                        "Multiple active or paused recurring schedules share the same normalized title and currency"
                ));
            }
            for (RecurringTransactionEntity schedule : group) {
                String merchantKey = normalizeKey(schedule.getTitle());
                String itemKey = "schedule:" + schedule.getId();
                if (dismissed.contains(itemKey) || dismissed.contains(merchantKey)) {
                    continue;
                }
                String freq = schedule.getFrequency().value().toLowerCase(Locale.ROOT);
                long monthlyMinor = normalizeMonthly(schedule.getAmountMinor(), freq, schedule.getIntervalCount());
                long annualMinor = normalizeAnnual(schedule.getAmountMinor(), freq, schedule.getIntervalCount());

                String status;
                boolean uncertain = schedule.isFlexibleAmount() || hasDuplicate;
                String uncertaintyReason = null;
                if (!schedule.isActive()) {
                    status = "paused";
                } else if (hasDuplicate) {
                    status = "duplicate_candidate";
                    uncertaintyReason = "Potential duplicate recurring schedule";
                } else if (schedule.isFlexibleAmount()) {
                    status = "review_needed";
                    uncertaintyReason = "Flexible amount schedule; projected monthly/annual totals use current configured amount";
                } else {
                    status = "active";
                }

                items.add(new CommitmentItem(
                        schedule.getId(),
                        "recurring_schedule",
                        schedule.getTitle(),
                        merchantKey,
                        schedule.getCurrencyCode().trim().toUpperCase(Locale.ROOT),
                        schedule.getAmountMinor(),
                        monthlyMinor,
                        annualMinor,
                        freq,
                        status,
                        hasDuplicate || schedule.isFlexibleAmount() ? "medium" : "high",
                        uncertain,
                        uncertaintyReason,
                        1,
                        schedule.getLastExecutedAt(),
                        schedule.getNextExecutionDate()
                ));
            }
        }

        // Group completed expense transactions by (currency, merchantKey) to infer unscheduled subscriptions
        Map<String, List<TransactionEntity>> txGroups = new LinkedHashMap<>();
        for (TransactionEntity tx : transactions) {
            if (tx.getType() != TransactionType.EXPENSE || tx.getStatus() != TransactionStatus.COMPLETED) {
                continue;
            }
            String label = firstNonBlank(tx.getPayeePayer(), tx.getDescription());
            if (label == null) {
                continue;
            }
            String merchantKey = normalizeKey(label);
            if (merchantKey.isEmpty()) {
                continue;
            }
            String currency = tx.getCurrencyCode().trim().toUpperCase(Locale.ROOT);
            String pairKey = currency + "::" + merchantKey;
            if (coveredScheduleKeys.contains(pairKey)) {
                continue;
            }
            txGroups.computeIfAbsent(pairKey, k -> new ArrayList<>()).add(tx);
        }

        for (Map.Entry<String, List<TransactionEntity>> entry : txGroups.entrySet()) {
            List<TransactionEntity> group = entry.getValue();
            if (group.size() < 2) {
                continue;
            }
            group.sort(Comparator.comparing(TransactionEntity::getOccurredAtUtc));
            String[] parts = entry.getKey().split("::", 2);
            String currency = parts[0];
            String merchantKey = parts[1];
            String itemId = "inferred:" + currency + ":" + merchantKey;
            if (dismissed.contains(itemId) || dismissed.contains(merchantKey)) {
                continue;
            }

            TransactionEntity latest = group.get(group.size() - 1);
            String displayTitle = firstNonBlank(latest.getPayeePayer(), latest.getDescription());
            CadenceEstimate cadence = estimateCadence(group);
            boolean amountChanged = hasAmountVariation(group);
            boolean uncertain = amountChanged || "irregular".equals(cadence.frequency);

            String status = amountChanged
                    ? "amount_changed"
                    : ("irregular".equals(cadence.frequency) ? "review_needed" : "active");
            String reason = null;
            if (amountChanged && "irregular".equals(cadence.frequency)) {
                reason = "Inferred from transactions with varying amounts and irregular intervals; review before treating as fixed commitment";
            } else if (amountChanged) {
                reason = "Transaction amount changed across occurrences; estimate uses latest amount";
            } else if ("irregular".equals(cadence.frequency)) {
                reason = "Intervals between charges are irregular; may be ad-hoc spending rather than a subscription";
            } else {
                reason = "Inferred from repeated expense history; not yet linked to a recurring schedule";
            }

            long monthlyMinor = normalizeMonthly(latest.getAmountMinor(), cadence.frequency, 1);
            long annualMinor = normalizeAnnual(latest.getAmountMinor(), cadence.frequency, 1);

            items.add(new CommitmentItem(
                    itemId,
                    "inferred_merchant",
                    displayTitle != null ? displayTitle : merchantKey,
                    merchantKey,
                    currency,
                    latest.getAmountMinor(),
                    monthlyMinor,
                    annualMinor,
                    cadence.frequency,
                    status,
                    uncertain ? "low" : "medium",
                    true,
                    reason,
                    group.size(),
                    latest.getOccurredAtUtc(),
                    null
            ));
        }

        // Summarize strictly per currency
        Map<String, SummaryAccumulator> summaryMap = new TreeMap<>();
        for (CommitmentItem item : items) {
            SummaryAccumulator acc = summaryMap.computeIfAbsent(item.currencyCode(), k -> new SummaryAccumulator());
            if ("paused".equals(item.status())) {
                acc.pausedCount++;
                continue;
            }
            if ("active".equals(item.status())) {
                acc.activeCount++;
            } else {
                acc.reviewNeededCount++;
            }
            acc.monthlyMinor = Math.addExact(acc.monthlyMinor, item.normalizedMonthlyMinor());
            acc.annualMinor = Math.addExact(acc.annualMinor, item.normalizedAnnualMinor());
        }

        List<CurrencyCommitmentSummary> summaries = summaryMap.entrySet().stream()
                .map(e -> new CurrencyCommitmentSummary(
                        e.getKey(),
                        e.getValue().monthlyMinor,
                        e.getValue().annualMinor,
                        e.getValue().activeCount,
                        e.getValue().pausedCount,
                        e.getValue().reviewNeededCount
                ))
                .toList();

        return new CommitmentAnalysisResponse(
                clock.instant(),
                summaries,
                items,
                duplicateGroups,
                List.of(
                        "Analysis is read-only and never creates or deletes ledger transactions.",
                        "Totals are grouped per currency and paused schedules are excluded from active monthly/annual spend."
                )
        );
    }

    private static CadenceEstimate estimateCadence(List<TransactionEntity> sorted) {
        List<Long> gaps = new ArrayList<>();
        for (int i = 1; i < sorted.size(); i++) {
            long days = Math.max(0, ChronoUnit.DAYS.between(
                    sorted.get(i - 1).getOccurredAtUtc(),
                    sorted.get(i).getOccurredAtUtc()
            ));
            gaps.add(days);
        }
        double avgGap = gaps.stream().mapToLong(Long::longValue).average().orElse(0);
        if (avgGap >= 5 && avgGap <= 9) {
            return new CadenceEstimate("weekly");
        }
        if (avgGap >= 26 && avgGap <= 35) {
            return new CadenceEstimate("monthly");
        }
        if (avgGap >= 80 && avgGap <= 100) {
            return new CadenceEstimate("quarterly");
        }
        if (avgGap >= 350 && avgGap <= 380) {
            return new CadenceEstimate("yearly");
        }
        return new CadenceEstimate("irregular");
    }

    private static boolean hasAmountVariation(List<TransactionEntity> group) {
        long first = group.get(0).getAmountMinor();
        for (int i = 1; i < group.size(); i++) {
            if (group.get(i).getAmountMinor() != first) {
                return true;
            }
        }
        return false;
    }

    private static long normalizeMonthly(long amountMinor, String frequency, int intervalCount) {
        int interval = Math.max(1, intervalCount);
        BigDecimal base = BigDecimal.valueOf(amountMinor);
        BigDecimal factor = switch (frequency == null ? "" : frequency.toLowerCase(Locale.ROOT)) {
            case "daily" -> BigDecimal.valueOf(30.0 / interval);
            case "weekly" -> BigDecimal.valueOf(52.0 / (12.0 * interval));
            case "biweekly" -> BigDecimal.valueOf(26.0 / (12.0 * interval));
            case "monthly" -> BigDecimal.valueOf(1.0 / interval);
            case "quarterly" -> BigDecimal.valueOf(1.0 / (3.0 * interval));
            case "yearly", "annual" -> BigDecimal.valueOf(1.0 / (12.0 * interval));
            default -> BigDecimal.ONE;
        };
        return base.multiply(factor).setScale(0, RoundingMode.HALF_UP).longValueExact();
    }

    private static long normalizeAnnual(long amountMinor, String frequency, int intervalCount) {
        int interval = Math.max(1, intervalCount);
        BigDecimal base = BigDecimal.valueOf(amountMinor);
        BigDecimal factor = switch (frequency == null ? "" : frequency.toLowerCase(Locale.ROOT)) {
            case "daily" -> BigDecimal.valueOf(365.0 / interval);
            case "weekly" -> BigDecimal.valueOf(52.0 / interval);
            case "biweekly" -> BigDecimal.valueOf(26.0 / interval);
            case "monthly" -> BigDecimal.valueOf(12.0 / interval);
            case "quarterly" -> BigDecimal.valueOf(4.0 / interval);
            case "yearly", "annual" -> BigDecimal.valueOf(1.0 / interval);
            default -> BigDecimal.ONE;
        };
        return base.multiply(factor).setScale(0, RoundingMode.HALF_UP).longValueExact();
    }

    private static String normalizeKey(String raw) {
        if (raw == null) {
            return "";
        }
        return raw.trim()
                .toLowerCase(Locale.ROOT)
                .replaceAll("[^a-z0-9]+", " ")
                .trim();
    }

    private static String firstNonBlank(String a, String b) {
        if (a != null && !a.trim().isEmpty()) {
            return a.trim();
        }
        if (b != null && !b.trim().isEmpty()) {
            return b.trim();
        }
        return null;
    }

    private record CadenceEstimate(String frequency) {
    }

    private static final class SummaryAccumulator {
        long monthlyMinor;
        long annualMinor;
        int activeCount;
        int pausedCount;
        int reviewNeededCount;
    }
}
