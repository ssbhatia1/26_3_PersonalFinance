package com.personalfinance.features.reports;

import com.personalfinance.features.reports.service.ReportsService;
import org.junit.jupiter.api.Test;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapper;

import java.math.BigInteger;
import java.sql.ResultSet;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class ReportsServiceTest {
    private final JdbcTemplate jdbcTemplate = mock(JdbcTemplate.class);
    private final ReportsService service = new ReportsService(jdbcTemplate);

    @Test
    void cashFlowPreservesMinorUnitsAndKeepsCurrenciesSeparate() throws Exception {
        stubRows(List.of(
                Map.of("currency_code", "INR", "income_minor", 250_000L, "expense_minor", 125_000L,
                        "income_count", 2L, "expense_count", 1L),
                Map.of("currency_code", "USD", "income_minor", 5_000L, "expense_minor", 2_000L,
                        "income_count", 1L, "expense_count", 2L)));

        var report = service.cashFlow("owner-1", LocalDate.parse("2026-01-01"), LocalDate.parse("2026-01-31"));

        assertEquals(2, report.currencies().size());
        assertEquals(BigInteger.valueOf(125_000), report.currencies().getFirst().netCashFlowMinor());
        assertEquals("USD", report.currencies().get(1).currencyCode());
        assertEquals(BigInteger.valueOf(3_000), report.currencies().get(1).netCashFlowMinor());
    }

    @Test
    void rejectsInvalidDateRangesAndUnsupportedCategoryTypesBeforeQuerying() {
        assertThrows(IllegalArgumentException.class, () -> service.cashFlow("owner-1",
                LocalDate.parse("2026-02-01"), LocalDate.parse("2026-01-01")));
        assertThrows(IllegalArgumentException.class, () -> service.categories("owner-1", "transfer",
                LocalDate.parse("2026-01-01"), LocalDate.parse("2026-01-31"), null));
    }

    @Test
    void mapsBudgetAndLoanSummariesWithoutCurrencyConversion() throws Exception {
        stubRows(List.of(Map.of("id", "budget-1", "name", "Food", "scope", "category",
                "period_type", "monthly", "currency_code", "INR", "amount_limit_minor", 100_000L,
                "actual_minor", 125_000L, "transaction_count", 3L)));
        var budget = service.budgets("owner-1", LocalDate.parse("2026-01-01"), LocalDate.parse("2026-01-31"));
        assertEquals(BigInteger.valueOf(-25_000), budget.budgets().getFirst().remainingMinor());
        assertEquals("INR", budget.budgets().getFirst().currencyCode());

        stubRows(List.of(Map.of("currency_code", "USD", "active_loans", 1L,
                "principal_minor", 500_000L, "outstanding_minor", 350_000L,
                "payments_minor", 175_000L, "principal_paid_minor", 150_000L,
                "interest_paid_minor", 25_000L, "repayment_count", 2L)));
        var loans = service.loans("owner-1", LocalDate.parse("2026-01-01"), LocalDate.parse("2026-01-31"));
        assertEquals(BigInteger.valueOf(25_000), loans.currencies().getFirst().interestPaidMinor());
        assertEquals("USD", loans.currencies().getFirst().currencyCode());
    }

    @Test
    void mapsInvestmentSnapshotAndClampsGoalRemainingAtZero() throws Exception {
        stubRows(List.of(Map.of("currency_code", "INR", "type", "mutual_fund", "status", "active",
                "invested_minor", 100_000L, "current_value_minor", 112_500L, "investment_count", 2L)));
        var investment = service.investments("owner-1").investments().getFirst();
        assertEquals(BigInteger.valueOf(12_500), investment.valueChangeMinor());

        stubRows(List.of(Map.of("currency_code", "INR", "goal_count", 1L, "completed_count", 0L,
                "target_minor", 100_000L, "current_minor", 120_000L, "overdue_count", 0L)));
        var goal = service.goals("owner-1", LocalDate.parse("2026-01-01"),
                LocalDate.parse("2026-12-31")).currencies().getFirst();
        assertEquals(BigInteger.ZERO, goal.remainingMinor());
    }

    @SuppressWarnings({"unchecked", "rawtypes"})
    private void stubRows(List<Map<String, Object>> rows) throws Exception {
        when(jdbcTemplate.query(anyString(), any(RowMapper.class), any(Object[].class))).thenAnswer(invocation -> {
            RowMapper mapper = invocation.getArgument(1);
            List<Object> results = new ArrayList<>();
            for (Map<String, Object> row : rows) {
                ResultSet resultSet = mock(ResultSet.class);
                when(resultSet.getObject(anyString())).thenAnswer(call -> row.get(call.getArgument(0)));
                when(resultSet.getString(anyString())).thenAnswer(call -> row.get(call.getArgument(0)));
                when(resultSet.getLong(anyString())).thenAnswer(call -> {
                    Object value = row.get(call.getArgument(0));
                    return value == null ? 0L : ((Number) value).longValue();
                });
                results.add(mapper.mapRow(resultSet, results.size()));
            }
            return results;
        });
    }
}
