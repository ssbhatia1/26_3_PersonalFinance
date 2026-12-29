package com.personalfinance.features.taxplanning.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

public final class TaxPlanningDtos {
    private TaxPlanningDtos() { }

    public record UpsertTaxTagRequest(
            @NotBlank @Size(max = 128) String categoryId,
            @NotBlank
            @Pattern(regexp = "taxable_income|exempt_income|deductible_expense|tax_paid|non_taxable",
                    message = "Invalid tax classification")
            String taxClassification,
            @Size(max = 80) String sectionLabel,
            @Size(max = 500) String notes
    ) { }

    public record TaxTagResponse(
            String id,
            String categoryId,
            String categoryName,
            String taxClassification,
            String sectionLabel,
            String notes,
            Instant updatedAt
    ) { }

    public record TaxCategoryBreakdown(
            String categoryId,
            String categoryName,
            String taxClassification,
            String sectionLabel,
            long actualMinor,
            int transactionCount
    ) { }

    public record CurrencyTaxSummary(
            String currencyCode,
            long taxableIncomeMinor,
            long exemptIncomeMinor,
            long deductibleExpenseMinor,
            long taxPaidMinor,
            long nonTaxableMinor,
            long unclassifiedIncomeMinor,
            long unclassifiedExpenseMinor,
            long estimatedTaxableBaseMinor,
            Long estimatedTaxAtConfiguredRateMinor,
            Long estimatedBalanceDueMinor,
            Double illustrativeEffectiveRatePercent,
            List<TaxCategoryBreakdown> breakdowns,
            List<String> warnings
    ) { }

    public record TaxSummaryResponse(
            LocalDate financialYearStart,
            LocalDate financialYearEnd,
            boolean includesEstimate,
            String disclaimer,
            List<CurrencyTaxSummary> currencies
    ) { }
}
