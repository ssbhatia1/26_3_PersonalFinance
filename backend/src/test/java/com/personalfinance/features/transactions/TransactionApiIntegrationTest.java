package com.personalfinance.features.transactions;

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
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;

import java.util.Base64;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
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
class TransactionApiIntegrationTest {
    @Container
    private static final PostgreSQLContainer<?> POSTGRES = new PostgreSQLContainer<>("postgres:16-alpine")
            .withDatabaseName("personal_finance_transactions_test")
            .withUsername("transactions_test")
            .withPassword("transactions_test_password");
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
    void incomeExpenseTransferEditAndDeleteKeepBalancesConsistent() throws Exception {
        String token = register();
        String accountA = createAccount(token, "A", 10_000);
        String accountB = createAccount(token, "B", 5_000);
        String expenseCategory = createCategory(token, "expense");

        String expenseId = createTransaction(token, transaction("expense", accountA, null, expenseCategory, 2_500));
        assertBalance(accountA, 7_500);
        String incomeId = createTransaction(token, transaction("income", accountA, null, null, 500));
        assertBalance(accountA, 8_000);
        String transferId = createTransaction(token, transaction("transfer", accountA, accountB, null, 1_000));
        assertBalance(accountA, 7_000);
        assertBalance(accountB, 6_000);

        ObjectNode editedExpense = transaction("expense", accountA, null, expenseCategory, 1_500);
        mockMvc.perform(put("/api/v1/transactions/{id}", expenseId)
                        .header("Authorization", bearer(token)).contentType(MediaType.APPLICATION_JSON)
                        .content(editedExpense.toString()))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.amountMinor").value(1_500));
        assertBalance(accountA, 8_000);

        mockMvc.perform(delete("/api/v1/transactions/{id}", expenseId)
                        .header("Authorization", bearer(token))).andExpect(status().isOk());
        assertBalance(accountA, 9_500);
        mockMvc.perform(get("/api/v1/transactions/{id}", expenseId).header("Authorization", bearer(token)))
                .andExpect(status().isNotFound());
        assertEquals(1, jdbcTemplate.queryForObject(
                "select count(*) from transactions where id = ? and deleted_at is not null", Integer.class, expenseId));

        mockMvc.perform(get("/api/v1/transactions").header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.length()").value(2));
        mockMvc.perform(get("/api/v1/transactions/{id}", transferId).header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.type").value("transfer"));
        mockMvc.perform(get("/api/v1/transactions/{id}", incomeId).header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.localDate").value("2026-12-10"));
    }

    @Test
    void rejectsInvalidAccountsCategoriesAndCrossUserTransactions() throws Exception {
        String ownerToken = register();
        String otherToken = register();
        String ownerAccount = createAccount(ownerToken, "Owner", 1_000);
        String otherAccount = createAccount(otherToken, "Other", 1_000);
        String id = createTransaction(ownerToken, transaction("expense", ownerAccount, null, null, 100));

        mockMvc.perform(post("/api/v1/transactions").header("Authorization", bearer(ownerToken))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(transaction("income", otherAccount, null, null, 100).toString()))
                .andExpect(status().isNotFound());
        mockMvc.perform(post("/api/v1/transactions").header("Authorization", bearer(ownerToken))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(transaction("expense", ownerAccount, null, "missing-category", 100).toString()))
                .andExpect(status().isNotFound());
        mockMvc.perform(get("/api/v1/transactions/{id}", id).header("Authorization", bearer(otherToken)))
                .andExpect(status().isNotFound());
        mockMvc.perform(delete("/api/v1/transactions/{id}", id).header("Authorization", bearer(otherToken)))
                .andExpect(status().isNotFound());
    }

    @Test
    void requiresJwtAndRejectsTransferCurrencyOrShapeViolations() throws Exception {
        mockMvc.perform(get("/api/v1/transactions")).andExpect(status().isUnauthorized());
        mockMvc.perform(get("/api/v1/transactions").header("Authorization", "Bearer invalid.jwt.token"))
                .andExpect(status().isUnauthorized());
        String token = register();
        String accountA = createAccount(token, "A", 1_000);
        String accountB = createAccount(token, "B", 1_000, "EUR");
        mockMvc.perform(post("/api/v1/transactions").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(transaction("transfer", accountA, accountB, null, 100).toString()))
                .andExpect(status().isUnprocessableEntity());
        mockMvc.perform(post("/api/v1/transactions").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(transaction("transfer", accountA, accountA, null, 100).toString()))
                .andExpect(status().isUnprocessableEntity());
    }

    private String register() throws Exception {
        String unique = UUID.randomUUID().toString();
        ObjectNode body = objectMapper.createObjectNode().put("email", unique + "@example.test")
                .put("password", "a-strong-password-123").put("fullName", "Transaction Test User");
        body.set("device", objectMapper.createObjectNode().put("deviceId", "transaction-device-" + unique)
                .put("platform", "windows"));
        String response = mockMvc.perform(post("/api/v1/auth/register").contentType(MediaType.APPLICATION_JSON)
                        .content(body.toString())).andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        String token = objectMapper.readTree(response).path("data").path("accessToken").asText();
        assertFalse(token.isBlank());
        return token;
    }

    private String createAccount(String token, String name, long balance) throws Exception {
        return createAccount(token, name, balance, "USD");
    }

    private String createAccount(String token, String name, long balance, String currency) throws Exception {
        ObjectNode body = objectMapper.createObjectNode().put("name", name).put("type", "Bank Account")
                .put("currencyCode", currency).put("openingBalanceMinor", balance);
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

    private ObjectNode transaction(String type, String source, String destination, String category, long amount) {
        ObjectNode body = objectMapper.createObjectNode().put("type", type).put("sourceAccountId", source)
                .put("amountMinor", amount).put("currencyCode", "USD")
                .put("occurredAtUtc", "2026-12-10T10:15:30Z").put("localDate", "2026-12-10")
                .put("timezoneId", "UTC").put("status", "completed");
        if (destination != null) body.put("destinationAccountId", destination);
        if (category != null) body.put("categoryId", category);
        return body;
    }

    private String createTransaction(String token, ObjectNode body) throws Exception {
        String response = mockMvc.perform(post("/api/v1/transactions").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private void assertBalance(String accountId, long expected) {
        Long actual = jdbcTemplate.queryForObject(
                "select current_balance_minor from accounts where id = ?", Long.class, accountId);
        assertEquals(expected, actual);
    }

    private static String bearer(String token) { return "Bearer " + token; }
}
