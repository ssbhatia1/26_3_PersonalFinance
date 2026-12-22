package com.personalfinance.features.scheduling;

import com.personalfinance.database.PostgresTestDatabase;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.Base64;
import java.util.UUID;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;

@SpringBootTest
@AutoConfigureMockMvc
class ScheduledTaskServiceIntegrationTest {
private static final String TEST_JWT_SECRET = Base64.getEncoder()
            .encodeToString("scheduler-integration-test-secret-key-32-bytes".getBytes());

        @DynamicPropertySource
    static void configureProperties(DynamicPropertyRegistry registry) {
        PostgresTestDatabase.configure(registry, "ScheduledTaskServiceIntegrationTest");
        registry.add("app.security.jwt-secret-base64", () -> TEST_JWT_SECRET);
    }

    @Autowired private MockMvc mockMvc;
    @Autowired private ObjectMapper objectMapper;
    @Autowired private JdbcTemplate jdbcTemplate;
    @Autowired private ScheduledTaskService scheduledTaskService;

    @Test
    void schedulerGeneratesMissedOccurrencesOnceAndPreservesBalances() throws Exception {
        String token = register();
        String accountId = createAccount(token);
        LocalDate today = LocalDate.now(ZoneOffset.UTC);
        LocalDate firstDue = today.minusDays(2);
        String scheduleId = createSchedule(token, schedule(accountId, firstDue, today));

        scheduledTaskService.processDueSchedules();
        scheduledTaskService.processDueSchedules();

        assertEquals(3, jdbcTemplate.queryForObject(
                "select count(*) from payment_records where recurring_transaction_id = ? and status = 'completed'",
                Integer.class, scheduleId));
        assertEquals(3, jdbcTemplate.queryForObject(
                "select count(*) from transactions where reference_number = ? and deleted_at is null",
                Integer.class, scheduleId));
        assertEquals(8_500L, jdbcTemplate.queryForObject(
                "select current_balance_minor from accounts where id = ?", Long.class, accountId));
    }

    private String register() throws Exception {
        String unique = UUID.randomUUID().toString();
        ObjectNode body = objectMapper.createObjectNode().put("email", unique + "@example.test")
                .put("password", "a-strong-password-123").put("fullName", "Scheduler Test User");
        body.set("device", objectMapper.createObjectNode().put("deviceId", "scheduler-device-" + unique)
                .put("platform", "windows"));
        String response = mockMvc.perform(post("/api/v1/auth/register").contentType("application/json")
                        .content(body.toString())).andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        String token = objectMapper.readTree(response).path("data").path("accessToken").asText();
        assertFalse(token.isBlank());
        return token;
    }

    private String createAccount(String token) throws Exception {
        ObjectNode body = objectMapper.createObjectNode().put("name", "Scheduler account")
                .put("type", "Bank Account").put("currencyCode", "USD").put("openingBalanceMinor", 10_000);
        String response = mockMvc.perform(post("/api/v1/accounts").header("Authorization", bearer(token))
                        .contentType("application/json").content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private String createSchedule(String token, ObjectNode body) throws Exception {
        String response = mockMvc.perform(post("/api/v1/recurring-transactions")
                        .header("Authorization", bearer(token)).contentType("application/json")
                        .content(body.toString())).andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private ObjectNode schedule(String accountId, LocalDate firstDue, LocalDate endDate) {
        return objectMapper.createObjectNode().put("title", "Scheduler payment")
                .put("sourceAccountId", accountId).put("type", "expense").put("amountMinor", 500)
                .put("currencyCode", "USD").put("frequency", "daily").put("intervalCount", 1)
                .put("intervalUnit", "days").put("startDate", firstDue.toString())
                .put("endDate", endDate.toString()).put("nextExecutionDate", firstDue.toString())
                .put("flexibleAmount", false);
    }

    private static String bearer(String token) { return "Bearer " + token; }
}
