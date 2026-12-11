package com.personalfinance.features.recurringtransactions;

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
class RecurringTransactionApiIntegrationTest {
    @Container
    private static final PostgreSQLContainer<?> POSTGRES = new PostgreSQLContainer<>("postgres:16-alpine")
            .withDatabaseName("personal_finance_recurring_test")
            .withUsername("recurring_test")
            .withPassword("recurring_test_password");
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
    void createReadUpdatePauseResumeAndSoftCancel() throws Exception {
        String token = register();
        String account = createAccount(token);
        LocalDate start = LocalDate.now(ZoneOffset.UTC).plusDays(10);
        String id = createSchedule(token, schedule(account, "monthly", start, start.plusMonths(3), start));

        mockMvc.perform(get("/api/v1/recurring-transactions").header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.length()").value(1));
        mockMvc.perform(get("/api/v1/recurring-transactions/{id}", id).header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.frequency").value("monthly"));

        ObjectNode update = schedule(account, "custom", start, start.plusMonths(3), start);
        update.put("intervalCount", 2).put("intervalUnit", "weeks");
        mockMvc.perform(put("/api/v1/recurring-transactions/{id}", id)
                        .header("Authorization", bearer(token)).contentType(MediaType.APPLICATION_JSON)
                        .content(update.toString()))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.intervalCount").value(2));
        mockMvc.perform(post("/api/v1/recurring-transactions/{id}/pause", id)
                        .header("Authorization", bearer(token))).andExpect(status().isOk())
                .andExpect(jsonPath("$.data.active").value(false));
        mockMvc.perform(post("/api/v1/recurring-transactions/{id}/resume", id)
                        .header("Authorization", bearer(token))).andExpect(status().isOk())
                .andExpect(jsonPath("$.data.active").value(true));
        mockMvc.perform(delete("/api/v1/recurring-transactions/{id}", id)
                        .header("Authorization", bearer(token))).andExpect(status().isOk());
        mockMvc.perform(get("/api/v1/recurring-transactions/{id}", id).header("Authorization", bearer(token)))
                .andExpect(status().isNotFound());
        assertEquals(1, jdbcTemplate.queryForObject(
                "select count(*) from recurring_transactions where id = ? and deleted_at is not null and is_active = false",
                Integer.class, id));
    }

    @Test
    void processesMissedOccurrencesOnceAndUsesTransactionBalanceRules() throws Exception {
        String token = register();
        String account = createAccount(token);
        LocalDate today = LocalDate.now(ZoneOffset.UTC);
        LocalDate firstDue = today.minusDays(2);
        ObjectNode request = schedule(account, "daily", firstDue, today, firstDue);
        String id = createSchedule(token, request);

        mockMvc.perform(post("/api/v1/recurring-transactions/{id}/process-due", id)
                        .header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.generatedCount").value(3))
                .andExpect(jsonPath("$.data.moreDue").value(false));
        assertEquals(3, jdbcTemplate.queryForObject(
                "select count(*) from payment_records where recurring_transaction_id = ? and status = 'completed'",
                Integer.class, id));
        assertEquals(3, jdbcTemplate.queryForObject(
                "select count(*) from transactions where reference_number = ? and deleted_at is null", Integer.class, id));
        assertEquals(8_500L, jdbcTemplate.queryForObject(
                "select current_balance_minor from accounts where id = ?", Long.class, account));

        mockMvc.perform(post("/api/v1/recurring-transactions/{id}/process-due", id)
                        .header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.generatedCount").value(0));
        assertEquals(3, jdbcTemplate.queryForObject(
                "select count(*) from transactions where reference_number = ?", Integer.class, id));
    }

    @Test
    void rejectsForeignAccountsAndSchedulesAreOwnerScopedAndJwtProtected() throws Exception {
        String ownerToken = register();
        String otherToken = register();
        String foreignAccount = createAccount(otherToken);
        LocalDate future = LocalDate.now(ZoneOffset.UTC).plusDays(1);
        mockMvc.perform(post("/api/v1/recurring-transactions").header("Authorization", bearer(ownerToken))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(schedule(foreignAccount, "monthly", future, null, future).toString()))
                .andExpect(status().isNotFound());
        mockMvc.perform(get("/api/v1/recurring-transactions")).andExpect(status().isUnauthorized());
        mockMvc.perform(get("/api/v1/recurring-transactions").header("Authorization", "Bearer invalid.jwt.token"))
                .andExpect(status().isUnauthorized());

        String ownAccount = createAccount(ownerToken);
        String id = createSchedule(ownerToken, schedule(ownAccount, "monthly", future, null, future));
        mockMvc.perform(get("/api/v1/recurring-transactions/{id}", id).header("Authorization", bearer(otherToken)))
                .andExpect(status().isNotFound());
    }

    private String register() throws Exception {
        String unique = UUID.randomUUID().toString();
        ObjectNode body = objectMapper.createObjectNode().put("email", unique + "@example.test")
                .put("password", "a-strong-password-123").put("fullName", "Recurring Test User");
        body.set("device", objectMapper.createObjectNode().put("deviceId", "recurring-device-" + unique)
                .put("platform", "windows"));
        String response = mockMvc.perform(post("/api/v1/auth/register").contentType(MediaType.APPLICATION_JSON)
                        .content(body.toString())).andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        String token = objectMapper.readTree(response).path("data").path("accessToken").asText();
        assertFalse(token.isBlank());
        return token;
    }

    private String createAccount(String token) throws Exception {
        ObjectNode body = objectMapper.createObjectNode().put("name", "Recurring account")
                .put("type", "Bank Account").put("currencyCode", "USD").put("openingBalanceMinor", 10_000);
        String response = mockMvc.perform(post("/api/v1/accounts").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private String createSchedule(String token, ObjectNode body) throws Exception {
        String response = mockMvc.perform(post("/api/v1/recurring-transactions")
                        .header("Authorization", bearer(token)).contentType(MediaType.APPLICATION_JSON)
                        .content(body.toString())).andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private ObjectNode schedule(String account, String frequency, LocalDate start, LocalDate end, LocalDate next) {
        ObjectNode body = objectMapper.createObjectNode().put("title", "Monthly payment")
                .put("sourceAccountId", account).put("type", "expense").put("amountMinor", 500)
                .put("currencyCode", "USD").put("frequency", frequency).put("intervalCount", 1)
                .put("intervalUnit", "months").put("startDate", start.toString())
                .put("nextExecutionDate", next.toString()).put("flexibleAmount", false);
        if (end != null) body.put("endDate", end.toString());
        return body;
    }

    private static String bearer(String token) { return "Bearer " + token; }
}
