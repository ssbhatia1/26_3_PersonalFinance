package com.personalfinance.features.budgets;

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
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;

import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.Base64;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@Testcontainers(disabledWithoutDocker = true)
@SpringBootTest
@AutoConfigureMockMvc
class BudgetApiIntegrationTest {
    @Container
    private static final PostgreSQLContainer<?> POSTGRES = new PostgreSQLContainer<>("postgres:16-alpine")
            .withDatabaseName("personal_finance_budgets_test")
            .withUsername("budgets_test")
            .withPassword("budgets_test_password");
    private static final String JWT_SECRET = Base64.getEncoder()
            .encodeToString("integration-test-secret-key-at-least-32-bytes".getBytes());

    @DynamicPropertySource
    static void properties(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", POSTGRES::getJdbcUrl);
        registry.add("spring.datasource.username", POSTGRES::getUsername);
        registry.add("spring.datasource.password", POSTGRES::getPassword);
        registry.add("app.security.jwt-secret-base64", () -> JWT_SECRET);
    }

    @Autowired private MockMvc mockMvc;
    @Autowired private ObjectMapper objectMapper;
    @Autowired private JdbcTemplate jdbcTemplate;

    @Test
    void categoryBudgetSummaryCountsOnlyCompletedExpensesAndAllowsOverlaps() throws Exception {
        String token = register();
        String account = createAccount(token);
        String destinationAccount = createAccount(token);
        String expenseCategory = createCategory(token, "expense");
        String otherCategory = createCategory(token, "expense");
        LocalDate today = LocalDate.now(ZoneOffset.UTC);
        LocalDate monthStart = today.withDayOfMonth(1);
        LocalDate monthEnd = today.withDayOfMonth(today.lengthOfMonth());
        String budgetId = createBudget(token, categoryBudget(expenseCategory, monthStart, monthEnd, 10_000));
        createBudget(token, categoryBudget(expenseCategory, monthStart, monthEnd, 20_000));

        createTransaction(token, transaction("expense", account, expenseCategory, 2_000, today, "completed"));
        createTransaction(token, transaction("expense", account, expenseCategory, 800, today, "pending"));
        createTransaction(token, transaction("income", account, expenseCategory, 700, today, "completed"));
        ObjectNode transfer = transaction("transfer", account, expenseCategory, 1_200, today, "completed");
        transfer.put("destinationAccountId", destinationAccount);
        createTransaction(token, transfer);
        createTransaction(token, transaction("expense", account, otherCategory, 900, today, "completed"));
        createTransaction(token, transaction("expense", account, expenseCategory, 600, monthStart.minusDays(1), "completed"));

        mockMvc.perform(get("/api/v1/budgets/{id}/summary", budgetId).header("Authorization", bearer(token)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.spentMinor").value(2_000))
                .andExpect(jsonPath("$.data.remainingMinor").value(8_000))
                .andExpect(jsonPath("$.data.utilizationPercent").value(20.0));
        mockMvc.perform(get("/api/v1/budgets").header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.length()").value(2));
    }

    @Test
    void crudSoftDeleteAndOwnerScopedCategoryValidation() throws Exception {
        String ownerToken = register();
        String otherToken = register();
        String ownerCategory = createCategory(ownerToken, "expense");
        String foreignCategory = createCategory(otherToken, "expense");
        LocalDate start = LocalDate.of(2026, 2, 1);
        LocalDate end = LocalDate.of(2026, 2, 28);
        ObjectNode invalid = categoryBudget(foreignCategory, start, end, 8_000);
        mockMvc.perform(post("/api/v1/budgets").header("Authorization", bearer(ownerToken))
                        .contentType(MediaType.APPLICATION_JSON).content(invalid.toString()))
                .andExpect(status().isNotFound());

        String id = createBudget(ownerToken, categoryBudget(ownerCategory, start, end, 8_000));
        ObjectNode update = categoryBudget(ownerCategory, start, end, 9_000);
        mockMvc.perform(put("/api/v1/budgets/{id}", id).header("Authorization", bearer(ownerToken))
                        .contentType(MediaType.APPLICATION_JSON).content(update.toString()))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.amountLimitMinor").value(9_000));
        mockMvc.perform(get("/api/v1/budgets/{id}", id).header("Authorization", bearer(otherToken)))
                .andExpect(status().isNotFound());
        mockMvc.perform(delete("/api/v1/budgets/{id}", id).header("Authorization", bearer(ownerToken)))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/v1/budgets/{id}", id).header("Authorization", bearer(ownerToken)))
                .andExpect(status().isNotFound());
        assertFalse(Boolean.TRUE.equals(jdbcTemplate.queryForObject(
                "select deleted_at is null from budgets where id = ?", Boolean.class, id)));
    }

    @Test
    void rejectsInvalidMonthlyRangesAndRequiresJwt() throws Exception {
        mockMvc.perform(get("/api/v1/budgets")).andExpect(status().isUnauthorized());
        mockMvc.perform(get("/api/v1/budgets").header("Authorization", "Bearer invalid.jwt.token"))
                .andExpect(status().isUnauthorized());
        String token = register();
        String category = createCategory(token, "expense");
        ObjectNode invalid = categoryBudget(category, LocalDate.of(2026, 2, 2),
                LocalDate.of(2026, 2, 28), 1_000);
        mockMvc.perform(post("/api/v1/budgets").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(invalid.toString()))
                .andExpect(status().isUnprocessableEntity());
    }

    private String register() throws Exception {
        String unique = UUID.randomUUID().toString();
        ObjectNode body = objectMapper.createObjectNode().put("email", unique + "@example.test")
                .put("password", "a-strong-password-123").put("fullName", "Budget Test User");
        body.set("device", objectMapper.createObjectNode().put("deviceId", "budget-device-" + unique)
                .put("platform", "windows"));
        String response = mockMvc.perform(post("/api/v1/auth/register").contentType(MediaType.APPLICATION_JSON)
                        .content(body.toString())).andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        String token = objectMapper.readTree(response).path("data").path("accessToken").asText();
        assertFalse(token.isBlank());
        return token;
    }

    private String createAccount(String token) throws Exception {
        ObjectNode body = objectMapper.createObjectNode().put("name", "Budget account")
                .put("type", "Bank Account").put("currencyCode", "USD");
        String response = mockMvc.perform(post("/api/v1/accounts").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private String createCategory(String token, String type) throws Exception {
        ObjectNode body = objectMapper.createObjectNode().put("name", "Category " + UUID.randomUUID())
                .put("type", type).put("icon", "tag").put("color", "blue");
        String response = mockMvc.perform(post("/api/v1/categories").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private String createBudget(String token, ObjectNode body) throws Exception {
        String response = mockMvc.perform(post("/api/v1/budgets").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private void createTransaction(String token, ObjectNode body) throws Exception {
        mockMvc.perform(post("/api/v1/transactions").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated());
    }

    private ObjectNode categoryBudget(String category, LocalDate start, LocalDate end, long limit) {
        return objectMapper.createObjectNode().put("scope", "category").put("periodType", "monthly")
                .put("categoryId", category).put("amountLimitMinor", limit).put("currencyCode", "USD")
                .put("startDate", start.toString()).put("endDate", end.toString()).put("recurring", false);
    }

    private ObjectNode transaction(String type, String account, String category, long amount,
                                   LocalDate date, String status) {
        return objectMapper.createObjectNode().put("type", type).put("sourceAccountId", account)
                .put("amountMinor", amount).put("currencyCode", "USD")
                .put("occurredAtUtc", date + "T10:00:00Z").put("localDate", date.toString())
                .put("timezoneId", "UTC").put("categoryId", category).put("status", status);
    }

    private static String bearer(String token) { return "Bearer " + token; }
}
