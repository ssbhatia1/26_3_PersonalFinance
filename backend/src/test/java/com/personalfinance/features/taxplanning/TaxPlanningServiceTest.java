package com.personalfinance.features.taxplanning;

import com.personalfinance.features.categories.entity.CategoryEntity;
import com.personalfinance.features.categories.entity.CategoryType;
import com.personalfinance.features.categories.repository.CategoryRepository;
import com.personalfinance.features.taxplanning.dto.TaxPlanningDtos.CurrencyTaxSummary;
import com.personalfinance.features.taxplanning.dto.TaxPlanningDtos.TaxSummaryResponse;
import com.personalfinance.features.taxplanning.entity.TaxCategoryTagEntity;
import com.personalfinance.features.taxplanning.repository.TaxCategoryTagRepository;
import com.personalfinance.features.taxplanning.service.TaxPlanningService;
import com.personalfinance.features.transactions.entity.TransactionEntity;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import org.junit.jupiter.api.Test;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class TaxPlanningServiceTest {
    private final TaxCategoryTagRepository tagRepository = mock(TaxCategoryTagRepository.class);
    private final CategoryRepository categoryRepository = mock(CategoryRepository.class);
    private final TransactionRepository transactionRepository = mock(TransactionRepository.class);
    private final TaxPlanningService service =
            new TaxPlanningService(tagRepository, categoryRepository, transactionRepository);

    @Test
    void buildsSummaryWithActualsEstimateAndWarnings() {
        CategoryEntity sal = new CategoryEntity("c_sal", "u1", "Salary", CategoryType.INCOME, "work", "#00aa00", null);
        CategoryEntity ded = new CategoryEntity("c_ded", "u1", "PPF", CategoryType.EXPENSE, "savings", "#0000aa", null);
        TaxCategoryTagEntity salTag = new TaxCategoryTagEntity("t1", "u1", "c_sal", "taxable_income", null, null);
        TaxCategoryTagEntity dedTag = new TaxCategoryTagEntity("t2", "u1", "c_ded", "deductible_expense", "80C", null);

        TransactionEntity txIncome = new TransactionEntity(
                "tx1", "u1", "a1", null, "c_sal", TransactionType.INCOME, 10000000L, "INR",
                Instant.parse("2025-05-01T10:00:00Z"), LocalDate.of(2025, 5, 1), "UTC",
                "Salary", null, null, null, TransactionStatus.COMPLETED, null);
        TransactionEntity txDed = new TransactionEntity(
                "tx2", "u1", "a1", null, "c_ded", TransactionType.EXPENSE, 2000000L, "INR",
                Instant.parse("2025-06-01T10:00:00Z"), LocalDate.of(2025, 6, 1), "UTC",
                "PPF", null, null, null, TransactionStatus.COMPLETED, null);
        TransactionEntity txUntagged = new TransactionEntity(
                "tx3", "u1", "a1", null, null, TransactionType.EXPENSE, 500000L, "INR",
                Instant.parse("2025-07-01T10:00:00Z"), LocalDate.of(2025, 7, 1), "UTC",
                "Unknown", null, null, null, TransactionStatus.COMPLETED, null);

        when(categoryRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByNameAsc("u1"))
                .thenReturn(List.of(sal, ded));
        when(tagRepository.findAllByOwnerId("u1")).thenReturn(List.of(salTag, dedTag));
        when(transactionRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc("u1"))
                .thenReturn(List.of(txIncome, txDed, txUntagged));

        TaxSummaryResponse response = service.buildSummary(
                "u1", LocalDate.of(2025, 4, 1), LocalDate.of(2026, 3, 31), 10.0);

        assertThat(response.includesEstimate()).isTrue();
        assertThat(response.currencies()).hasSize(1);
        CurrencyTaxSummary inr = response.currencies().get(0);
        assertThat(inr.taxableIncomeMinor()).isEqualTo(10000000L);
        assertThat(inr.deductibleExpenseMinor()).isEqualTo(2000000L);
        assertThat(inr.estimatedTaxableBaseMinor()).isEqualTo(8000000L);
        assertThat(inr.estimatedTaxAtConfiguredRateMinor()).isEqualTo(800000L);
        assertThat(inr.warnings()).isNotEmpty();
    }

    @Test
    void rejectsInvalidDateRangeAndRate() {
        assertThatThrownBy(() -> service.buildSummary(
                "u1", LocalDate.of(2026, 4, 1), LocalDate.of(2025, 3, 31), null))
                .isInstanceOf(IllegalArgumentException.class);
        assertThatThrownBy(() -> service.buildSummary(
                "u1", LocalDate.of(2025, 4, 1), LocalDate.of(2026, 3, 31), 150.0))
                .isInstanceOf(IllegalArgumentException.class);
    }
}
