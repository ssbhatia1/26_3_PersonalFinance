package com.personalfinance.features.reports;

import com.personalfinance.database.PostgresTestDatabase;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;

import java.time.LocalDate;
import java.util.Base64;
import java.util.UUID;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@AutoConfigureMockMvc
class ReportsApiPostgresIntegrationTest {
private static final String TEST_JWT_SECRET = Base64.getEncoder()
            .encodeToString("integration-test-secret-key-at-least-32-bytes".getBytes());

        @DynamicPropertySource
    static void configureProperties(DynamicPropertyRegistry registry) {
        PostgresTestDatabase.configure(registry, "ReportsApiPostgresIntegrationTest");
        registry.add("app.security.jwt-secret-base64", () -> TEST_JWT_SECRET);
    }

    @Autowired private MockMvc mockMvc;
    @Autowired private ObjectMapper objectMapper;
    @Autowired private JdbcTemplate jdbcTemplate;

    @Test
    void authenticatedOwnerReportsAggregateAllSupportedDomainsAndKeepCurrenciesSeparate() throws Exception {
        TestUser owner = register();
        String suffix = UUID.randomUUID().toString();
        String account = "rpt-account-" + suffix;
        String destination = "rpt-destination-" + suffix;
        String incomeCategory = "rpt-income-category-" + suffix;
        String expenseCategory = "rpt-expense-category-" + suffix;
        LocalDate start = LocalDate.of(2026, 1, 1);
        LocalDate end = LocalDate.of(2026, 1, 31);
        seedOwnerData(owner.id(), suffix, account, destination, incomeCategory, expenseCategory, start, end);

        mockMvc.perform(get("/api/v1/reports/cash-flow").header("Authorization", bearer(owner.token()))
                        .param("startDate", start.toString()).param("endDate", end.toString()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.currencies.length()").value(1))
                .andExpect(jsonPath("$.data.currencies[0].currencyCode").value("INR"))
                .andExpect(jsonPath("$.data.currencies[0].incomeMinor").value(10_000))
                .andExpect(jsonPath("$.data.currencies[0].expenseMinor").value(2_500))
                .andExpect(jsonPath("$.data.currencies[0].netCashFlowMinor").value(7_500));

        mockMvc.perform(get("/api/v1/reports/categories").header("Authorization", bearer(owner.token()))
                        .param("type", "expense").param("startDate", start.toString())
                        .param("endDate", end.toString()).param("accountId", account))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.categories[0].amountMinor").value(2_500));
        mockMvc.perform(get("/api/v1/reports/monthly").header("Authorization", bearer(owner.token()))
                        .param("startDate", start.toString()).param("endDate", end.toString()))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.months[0].netCashFlowMinor").value(7_500));
        mockMvc.perform(get("/api/v1/reports/accounts").header("Authorization", bearer(owner.token()))
                        .param("startDate", start.toString()).param("endDate", end.toString()))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.accounts.length()").value(2));
        mockMvc.perform(get("/api/v1/reports/budgets").header("Authorization", bearer(owner.token()))
                        .param("startDate", start.toString()).param("endDate", end.toString()))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.budgets[0].actualMinor").value(2_500));
        mockMvc.perform(get("/api/v1/reports/loans").header("Authorization", bearer(owner.token()))
                        .param("startDate", start.toString()).param("endDate", end.toString()))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.currencies[0].interestPaidMinor").value(500));
        mockMvc.perform(get("/api/v1/reports/investments").header("Authorization", bearer(owner.token())))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.investments[0].valueChangeMinor").value(1_000));
        mockMvc.perform(get("/api/v1/reports/goals").header("Authorization", bearer(owner.token()))
                        .param("startDate", start.toString()).param("endDate", end.toString()))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.currencies[0].remainingMinor").value(7_000));
    }

    @Test
    void monthlyReportIncludesBothDateBoundariesAndKeepsCurrenciesSeparate() throws Exception {
        TestUser owner = register();
        String suffix = UUID.randomUUID().toString();
        String account = "rpt-monthly-account-" + suffix;
        String usdAccount = "rpt-monthly-usd-account-" + suffix;
        insertAccount(owner.id(), account, "Monthly report account");
        insertAccount(owner.id(), usdAccount, "Monthly report USD account", "USD");
        insertTransaction(owner.id(), "rpt-monthly-inr-start-" + suffix, account, null, null,
                "income", 1_000, "INR", LocalDate.of(2026, 1, 31), false);
        insertTransaction(owner.id(), "rpt-monthly-usd-end-" + suffix, usdAccount, null, null,
                "expense", 250, "USD", LocalDate.of(2026, 1, 1), false);
        insertTransaction(owner.id(), "rpt-monthly-before-" + suffix, usdAccount, null, null,
                "income", 700, "USD", LocalDate.of(2025, 12, 31), false);
        insertTransaction(owner.id(), "rpt-monthly-after-" + suffix, account, null, null,
                "expense", 900, "INR", LocalDate.of(2026, 2, 1), false);

        mockMvc.perform(get("/api/v1/reports/monthly")
                        .header("Authorization", bearer(owner.token()))
                        .param("startDate", "2026-01-01").param("endDate", "2026-01-31"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.months.length()").value(2))
                .andExpect(jsonPath("$.data.months[0].month").value("2026-01"))
                .andExpect(jsonPath("$.data.months[0].currencyCode").value("INR"))
                .andExpect(jsonPath("$.data.months[0].incomeMinor").value(1_000))
                .andExpect(jsonPath("$.data.months[0].expenseMinor").value(0))
                .andExpect(jsonPath("$.data.months[1].month").value("2026-01"))
                .andExpect(jsonPath("$.data.months[1].currencyCode").value("USD"))
                .andExpect(jsonPath("$.data.months[1].incomeMinor").value(0))
                .andExpect(jsonPath("$.data.months[1].expenseMinor").value(250));
    }

    @Test
    void reportsRequireAuthenticationAndRejectForeignAccountFiltersAndInvalidRanges() throws Exception {
        mockMvc.perform(get("/api/v1/reports/cash-flow").param("startDate", "2026-01-01")
                        .param("endDate", "2026-01-31"))
                .andExpect(status().isUnauthorized());

        TestUser owner = register();
        TestUser other = register();
        String suffix = UUID.randomUUID().toString();
        String foreignAccount = "rpt-foreign-account-" + suffix;
        insertAccount(other.id(), foreignAccount, "Foreign account");
        mockMvc.perform(get("/api/v1/reports/categories").header("Authorization", bearer(owner.token()))
                        .param("type", "expense").param("startDate", "2026-01-01")
                        .param("endDate", "2026-01-31").param("accountId", foreignAccount))
                .andExpect(status().isUnprocessableEntity())
                .andExpect(jsonPath("$.status").value(422))
                .andExpect(jsonPath("$.code").value("INVALID_OPERATION"));
        mockMvc.perform(get("/api/v1/reports/monthly").header("Authorization", bearer(owner.token()))
                        .param("startDate", "2026-02-01").param("endDate", "2026-01-01"))
                .andExpect(status().isUnprocessableEntity())
                .andExpect(jsonPath("$.status").value(422))
                .andExpect(jsonPath("$.code").value("INVALID_OPERATION"));
    }

    private void seedOwnerData(String ownerId, String suffix, String account, String destination,
                               String incomeCategory, String expenseCategory,
                               LocalDate start, LocalDate end) {
        insertAccount(ownerId, account, "Reports account");
        insertAccount(ownerId, destination, "Reports destination");
        jdbcTemplate.update("insert into categories(id, owner_id, name, type, icon, color) values (?, ?, ?, ?, ?, ?)",
                incomeCategory, ownerId, "Salary", "income", "salary", "#00AA00");
        jdbcTemplate.update("insert into categories(id, owner_id, name, type, icon, color) values (?, ?, ?, ?, ?, ?)",
                expenseCategory, ownerId, "Food", "expense", "food", "#AA0000");
        insertTransaction(ownerId, "rpt-income-" + suffix, account, null, incomeCategory,
                "income", 10_000, "INR", start.plusDays(4), false);
        insertTransaction(ownerId, "rpt-expense-" + suffix, account, null, expenseCategory,
                "expense", 2_500, "INR", start.plusDays(5), false);
        insertTransaction(ownerId, "rpt-deleted-expense-" + suffix, account, null, expenseCategory,
                "expense", 9_000, "INR", start.plusDays(6), true);
        insertTransaction(ownerId, "rpt-transfer-" + suffix, account, destination, null,
                "transfer", 3_000, "INR", start.plusDays(7), false);

        String budget = "rpt-budget-" + suffix;
        jdbcTemplate.update("""
                insert into budgets(id, owner_id, name, scope, period_type, amount_limit_minor,
                                    currency_code, start_date, end_date)
                values (?, ?, 'Food', 'overall', 'monthly', 8_000, 'INR', ?, ?)
                """, budget, ownerId, start, end);
        String loan = "rpt-loan-" + suffix;
        jdbcTemplate.update("""
                insert into loans(id, owner_id, account_id, borrower_lender_name, loan_type,
                                  principal_minor, outstanding_minor, currency_code, start_date)
                values (?, ?, ?, 'Test lender', 'borrowed', 20_000, 15_000, 'INR', ?)
                """, loan, ownerId, account, start);
        jdbcTemplate.update("""
                insert into loan_repayments(id, owner_id, loan_id, account_id, payment_minor,
                                            principal_minor, interest_minor, currency_code, payment_date)
                values (?, ?, ?, ?, 5_000, 4_500, 500, 'INR', ?)
                """, "rpt-repayment-" + suffix, ownerId, loan, account, start.plusDays(8));
        jdbcTemplate.update("""
                insert into investments(id, owner_id, name, type, invested_minor, current_value_minor,
                                        currency_code, start_date)
                values (?, ?, 'Test fund', 'mutual_fund', 5_000, 6_000, 'INR', ?)
                """, "rpt-investment-" + suffix, ownerId, start);
        jdbcTemplate.update("""
                insert into financial_goals(id, owner_id, name, target_minor, current_minor,
                                            currency_code, target_date)
                values (?, ?, 'Emergency reserve', 10_000, 3_000, 'INR', ?)
                """, "rpt-goal-" + suffix, ownerId, start.plusDays(10));
    }

    private void insertAccount(String ownerId, String id, String name) {
        insertAccount(ownerId, id, name, "INR");
    }

    private void insertAccount(String ownerId, String id, String name, String currencyCode) {
        jdbcTemplate.update("""
                insert into accounts(id, owner_id, name, type, currency_code)
                values (?, ?, ?, 'checking', ?)
                """, id, ownerId, name, currencyCode);
    }

    private void insertTransaction(String ownerId, String id, String sourceAccount, String destinationAccount,
                                   String categoryId, String type, long amount, String currency,
                                   LocalDate date, boolean deleted) {
        jdbcTemplate.update("""
                insert into transactions(id, owner_id, source_account_id, destination_account_id,
                                         category_id, type, amount_minor, currency_code, occurred_at_utc,
                                         local_date, timezone_id, status, deleted_at)
                values (?, ?, ?, ?, ?, ?, ?, ?, (?::date)::timestamptz, ?, 'UTC', 'completed',
                        case when ? then current_timestamp else null end)
                """, id, ownerId, sourceAccount, destinationAccount, categoryId, type,
                amount, currency, date, date, deleted);
    }

    private TestUser register() throws Exception {
        String unique = UUID.randomUUID().toString();
        ObjectNode body = objectMapper.createObjectNode().put("email", unique + "@example.test")
                .put("password", "a-strong-password-123").put("fullName", "Reports Test User");
        body.set("device", objectMapper.createObjectNode().put("deviceId", "reports-device-" + unique)
                .put("platform", "windows"));
        String response = mockMvc.perform(post("/api/v1/auth/register").contentType(MediaType.APPLICATION_JSON)
                        .content(body.toString())).andExpect(status().isCreated()).andReturn().getResponse()
                .getContentAsString();
        String token = objectMapper.readTree(response).path("data").path("accessToken").asText();
        String[] parts = token.split("\\.");
        JsonNode claims = objectMapper.readTree(Base64.getUrlDecoder().decode(parts[1]));
        return new TestUser(token, claims.path("sub").asText());
    }

    private static String bearer(String token) { return "Bearer " + token; }

    private record TestUser(String token, String id) { }
}
