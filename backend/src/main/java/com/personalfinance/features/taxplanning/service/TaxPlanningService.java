package com.personalfinance.features.taxplanning.service;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.categories.entity.CategoryEntity;
import com.personalfinance.features.categories.repository.CategoryRepository;
import com.personalfinance.features.taxplanning.dto.TaxPlanningDtos.CurrencyTaxSummary;
import com.personalfinance.features.taxplanning.dto.TaxPlanningDtos.TaxCategoryBreakdown;
import com.personalfinance.features.taxplanning.dto.TaxPlanningDtos.TaxSummaryResponse;
import com.personalfinance.features.taxplanning.dto.TaxPlanningDtos.TaxTagResponse;
import com.personalfinance.features.taxplanning.dto.TaxPlanningDtos.UpsertTaxTagRequest;
import com.personalfinance.features.taxplanning.entity.TaxCategoryTagEntity;
import com.personalfinance.features.taxplanning.repository.TaxCategoryTagRepository;
import com.personalfinance.features.transactions.entity.TransactionEntity;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.UUID;

@Service
public class TaxPlanningService {
    private static final String DISCLAIMER =
            "Actual totals reflect recorded completed transactions within the selected financial year. "
                    + "Any effective-rate figure is an illustrative user-supplied estimate only — "
                    + "not statutory tax advice or jurisdiction-verified slab calculation.";

    private final TaxCategoryTagRepository tagRepository;
    private final CategoryRepository categoryRepository;
    private final TransactionRepository transactionRepository;

    public TaxPlanningService(
            TaxCategoryTagRepository tagRepository,
            CategoryRepository categoryRepository,
            TransactionRepository transactionRepository) {
        this.tagRepository = tagRepository;
        this.categoryRepository = categoryRepository;
        this.transactionRepository = transactionRepository;
    }

    @Transactional(readOnly = true)
    public List<TaxTagResponse> listTags(String ownerId) {
        Map<String, CategoryEntity> categoriesById = new HashMap<>();
        for (CategoryEntity category : categoryRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByNameAsc(ownerId)) {
            categoriesById.put(category.getId(), category);
        }
        return tagRepository.findAllByOwnerId(ownerId).stream()
                .map(tag -> toTagResponse(tag, categoriesById.get(tag.getCategoryId())))
                .sorted(Comparator.comparing(TaxTagResponse::categoryName, Comparator.nullsLast(String::compareToIgnoreCase)))
                .toList();
    }

    @Transactional
    public TaxTagResponse upsertTag(String ownerId, UpsertTaxTagRequest request) {
        CategoryEntity category = categoryRepository.findByIdAndOwnerIdAndDeletedAtIsNull(request.categoryId(), ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Category not found"));
        String sectionLabel = trimToNull(request.sectionLabel());
        String notes = trimToNull(request.notes());

        TaxCategoryTagEntity tag = tagRepository.findByOwnerIdAndCategoryId(ownerId, category.getId())
                .map(existing -> {
                    existing.update(request.taxClassification(), sectionLabel, notes);
                    return existing;
                })
                .orElseGet(() -> new TaxCategoryTagEntity(
                        UUID.randomUUID().toString(),
                        ownerId,
                        category.getId(),
                        request.taxClassification(),
                        sectionLabel,
                        notes));
        TaxCategoryTagEntity saved = tagRepository.save(tag);
        return toTagResponse(saved, category);
    }

    @Transactional
    public void deleteTag(String ownerId, String tagId) {
        TaxCategoryTagEntity tag = tagRepository.findByIdAndOwnerId(tagId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Tax category tag not found"));
        tagRepository.delete(tag);
    }

    @Transactional(readOnly = true)
    public TaxSummaryResponse buildSummary(
            String ownerId,
            LocalDate startDate,
            LocalDate endDate,
            Double illustrativeEffectiveRatePercent) {
        if (startDate == null || endDate == null) {
            throw new IllegalArgumentException("Financial year start and end dates are required");
        }
        if (endDate.isBefore(startDate)) {
            throw new IllegalArgumentException("Financial year end date must not be before start date");
        }
        if (illustrativeEffectiveRatePercent != null
                && (illustrativeEffectiveRatePercent < 0.0 || illustrativeEffectiveRatePercent > 100.0)) {
            throw new IllegalArgumentException("Illustrative effective rate must be between 0 and 100");
        }

        Map<String, CategoryEntity> categoriesById = new HashMap<>();
        for (CategoryEntity category : categoryRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByNameAsc(ownerId)) {
            categoriesById.put(category.getId(), category);
        }
        Map<String, TaxCategoryTagEntity> tagsByCategoryId = new HashMap<>();
        for (TaxCategoryTagEntity tag : tagRepository.findAllByOwnerId(ownerId)) {
            tagsByCategoryId.put(tag.getCategoryId(), tag);
        }

        Map<String, CurrencyBucket> buckets = new TreeMap<>();
        for (TransactionEntity tx : transactionRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc(ownerId)) {
            LocalDate txDate = tx.getLocalDate();
            if (txDate == null || txDate.isBefore(startDate) || txDate.isAfter(endDate)) {
                continue;
            }
            if (tx.getType() == TransactionType.TRANSFER || tx.getType() == TransactionType.ADJUSTMENT) {
                continue;
            }
            String currency = tx.getCurrencyCode().trim().toUpperCase();
            CurrencyBucket bucket = buckets.computeIfAbsent(currency, k -> new CurrencyBucket());

            if (tx.getStatus() == TransactionStatus.PENDING) {
                bucket.pendingCount++;
                continue;
            }
            if (tx.getStatus() != TransactionStatus.COMPLETED) {
                continue;
            }

            boolean isIncomeLike = tx.getType() == TransactionType.INCOME || tx.getType() == TransactionType.REFUND;
            boolean isExpenseLike = tx.getType() == TransactionType.EXPENSE || tx.getType() == TransactionType.REVERSAL;
            if (!isIncomeLike && !isExpenseLike) {
                continue;
            }

            String categoryId = tx.getCategoryId();
            if (categoryId == null || categoryId.isBlank()) {
                bucket.uncategorizedCount++;
                if (isIncomeLike) bucket.unclassifiedIncomeMinor += tx.getAmountMinor();
                else bucket.unclassifiedExpenseMinor += tx.getAmountMinor();
                continue;
            }

            TaxCategoryTagEntity tag = tagsByCategoryId.get(categoryId);
            CategoryEntity category = categoriesById.get(categoryId);
            String categoryName = category != null ? category.getName() : categoryId;
            if (tag == null) {
                bucket.unclassifiedCount++;
                if (isIncomeLike) bucket.unclassifiedIncomeMinor += tx.getAmountMinor();
                else bucket.unclassifiedExpenseMinor += tx.getAmountMinor();
                bucket.addBreakdown(categoryId, categoryName, "unclassified", null, tx.getAmountMinor());
                continue;
            }

            String classification = tag.getTaxClassification();
            switch (classification) {
                case "taxable_income" -> bucket.taxableIncomeMinor += tx.getAmountMinor();
                case "exempt_income" -> bucket.exemptIncomeMinor += tx.getAmountMinor();
                case "deductible_expense" -> bucket.deductibleExpenseMinor += tx.getAmountMinor();
                case "tax_paid" -> bucket.taxPaidMinor += tx.getAmountMinor();
                case "non_taxable" -> bucket.nonTaxableMinor += tx.getAmountMinor();
                default -> {
                    bucket.unclassifiedCount++;
                    if (isIncomeLike) bucket.unclassifiedIncomeMinor += tx.getAmountMinor();
                    else bucket.unclassifiedExpenseMinor += tx.getAmountMinor();
                }
            }
            bucket.addBreakdown(categoryId, categoryName, classification, tag.getSectionLabel(), tx.getAmountMinor());
        }

        List<CurrencyTaxSummary> summaries = new ArrayList<>();
        for (Map.Entry<String, CurrencyBucket> entry : buckets.entrySet()) {
            CurrencyBucket b = entry.getValue();
            long estimatedTaxableBase = Math.max(0L, b.taxableIncomeMinor - b.deductibleExpenseMinor);
            Long estimatedTax = null;
            Long estimatedBalance = null;
            if (illustrativeEffectiveRatePercent != null) {
                estimatedTax = BigDecimal.valueOf(estimatedTaxableBase)
                        .multiply(BigDecimal.valueOf(illustrativeEffectiveRatePercent))
                        .divide(BigDecimal.valueOf(100), 0, RoundingMode.HALF_UP)
                        .longValueExact();
                estimatedBalance = estimatedTax - b.taxPaidMinor;
            }

            List<String> warnings = new ArrayList<>();
            if (b.uncategorizedCount > 0) {
                warnings.add(b.uncategorizedCount + " completed transaction(s) have no category.");
            }
            if (b.unclassifiedCount > 0) {
                warnings.add(b.unclassifiedCount + " categorized transaction(s) lack a tax classification tag.");
            }
            if (b.pendingCount > 0) {
                warnings.add(b.pendingCount + " pending transaction(s) are excluded from actual totals.");
            }

            List<TaxCategoryBreakdown> breakdowns = b.breakdowns.values().stream()
                    .map(acc -> new TaxCategoryBreakdown(
                            acc.categoryId, acc.categoryName, acc.classification,
                            acc.sectionLabel, acc.totalMinor, acc.txCount))
                    .sorted(Comparator.comparing(TaxCategoryBreakdown::taxClassification)
                            .thenComparing(TaxCategoryBreakdown::categoryName, Comparator.nullsLast(String::compareToIgnoreCase)))
                    .toList();

            summaries.add(new CurrencyTaxSummary(
                    entry.getKey(),
                    b.taxableIncomeMinor,
                    b.exemptIncomeMinor,
                    b.deductibleExpenseMinor,
                    b.taxPaidMinor,
                    b.nonTaxableMinor,
                    b.unclassifiedIncomeMinor,
                    b.unclassifiedExpenseMinor,
                    estimatedTaxableBase,
                    estimatedTax,
                    estimatedBalance,
                    illustrativeEffectiveRatePercent,
                    breakdowns,
                    warnings));
        }

        return new TaxSummaryResponse(startDate, endDate, illustrativeEffectiveRatePercent != null, DISCLAIMER, summaries);
    }

    @Transactional(readOnly = true)
    public String exportCsv(
            String ownerId,
            LocalDate startDate,
            LocalDate endDate,
            Double illustrativeEffectiveRatePercent) {
        TaxSummaryResponse summary = buildSummary(ownerId, startDate, endDate, illustrativeEffectiveRatePercent);
        StringBuilder sb = new StringBuilder();
        sb.append("currency,financial_year_start,financial_year_end,category_name,tax_classification,section_label,transaction_count,actual_minor\n");
        for (CurrencyTaxSummary c : summary.currencies()) {
            for (TaxCategoryBreakdown b : c.breakdowns()) {
                sb.append(csv(c.currencyCode())).append(',')
                        .append(summary.financialYearStart()).append(',')
                        .append(summary.financialYearEnd()).append(',')
                        .append(csv(b.categoryName())).append(',')
                        .append(csv(b.taxClassification())).append(',')
                        .append(csv(b.sectionLabel())).append(',')
                        .append(b.transactionCount()).append(',')
                        .append(b.actualMinor()).append('\n');
            }
        }
        return sb.toString();
    }

    private static TaxTagResponse toTagResponse(TaxCategoryTagEntity tag, CategoryEntity category) {
        return new TaxTagResponse(
                tag.getId(),
                tag.getCategoryId(),
                category != null ? category.getName() : tag.getCategoryId(),
                tag.getTaxClassification(),
                tag.getSectionLabel(),
                tag.getNotes(),
                tag.getUpdatedAt());
    }

    private static String trimToNull(String value) {
        if (value == null) return null;
        String trimmed = value.trim();
        return trimmed.isEmpty() ? null : trimmed;
    }

    private static String csv(String value) {
        if (value == null) return "";
        String escaped = value.replace("\"", "\"\"");
        if (escaped.contains(",") || escaped.contains("\"") || escaped.contains("\n")) {
            return "\"" + escaped + "\"";
        }
        return escaped;
    }

    private static final class CurrencyBucket {
        long taxableIncomeMinor;
        long exemptIncomeMinor;
        long deductibleExpenseMinor;
        long taxPaidMinor;
        long nonTaxableMinor;
        long unclassifiedIncomeMinor;
        long unclassifiedExpenseMinor;
        int uncategorizedCount;
        int unclassifiedCount;
        int pendingCount;
        final Map<String, BreakdownAcc> breakdowns = new HashMap<>();

        void addBreakdown(String categoryId, String categoryName, String classification, String sectionLabel, long amountMinor) {
            BreakdownAcc acc = breakdowns.computeIfAbsent(categoryId,
                    k -> new BreakdownAcc(categoryId, categoryName, classification, sectionLabel));
            acc.totalMinor += amountMinor;
            acc.txCount++;
        }
    }

    private static final class BreakdownAcc {
        final String categoryId;
        final String categoryName;
        final String classification;
        final String sectionLabel;
        long totalMinor;
        int txCount;

        BreakdownAcc(String categoryId, String categoryName, String classification, String sectionLabel) {
            this.categoryId = categoryId;
            this.categoryName = categoryName;
            this.classification = classification;
            this.sectionLabel = sectionLabel;
        }
    }
}
