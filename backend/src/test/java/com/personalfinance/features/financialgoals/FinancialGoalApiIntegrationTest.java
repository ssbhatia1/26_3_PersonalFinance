package com.personalfinance.features.financialgoals;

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

import java.time.LocalDate;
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
class FinancialGoalApiIntegrationTest {
    @Container
    private static final PostgreSQLContainer<?> POSTGRES = new PostgreSQLContainer<>("postgres:16-alpine")
            .withDatabaseName("personal_finance_goals_test")
            .withUsername("goals_test")
            .withPassword("goals_test_password");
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
    void supportsGoalCrudProgressSummaryAndSoftDeletionWithoutMovingAccountBalances() throws Exception {
        String token = register();
        String account = createAccount(token, "USD");
        String goalId = createGoal(token, goalBody("Emergency fund", 10_000, 2_500, "USD", account,
                LocalDate.now().plusDays(60)));
        String completeId = createGoal(token, goalBody("Vacation", 5_000, 5_000, "USD", null,
                LocalDate.now().plusDays(120)));

        mockMvc.perform(get("/api/v1/financial-goals").header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.length()").value(2));
        mockMvc.perform(get("/api/v1/financial-goals/{id}", goalId).header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.remainingMinor").value(7_500))
                .andExpect(jsonPath("$.data.percentageCompleted").value(25.0))
                .andExpect(jsonPath("$.data.status").value("active"));
        mockMvc.perform(get("/api/v1/financial-goals/{id}", completeId).header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.status").value("completed"));
        mockMvc.perform(get("/api/v1/financial-goals/summary").header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.goalCount").value(2))
                .andExpect(jsonPath("$.data.completedCount").value(1))
                .andExpect(jsonPath("$.data.byCurrency[0].targetMinor").value(15_000))
                .andExpect(jsonPath("$.data.byCurrency[0].currentMinor").value(7_500));

        ObjectNode update = goalBody("Emergency fund", 10_000, 10_000, "USD", account,
                LocalDate.now().plusDays(90));
        mockMvc.perform(put("/api/v1/financial-goals/{id}", goalId).header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(update.toString()))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.status").value("completed"))
                .andExpect(jsonPath("$.data.remainingMinor").value(0));
        assertEquals(0L, jdbcTemplate.queryForObject(
                "select current_balance_minor from accounts where id = ?", Long.class, account));

        mockMvc.perform(delete("/api/v1/financial-goals/{id}", completeId).header("Authorization", bearer(token)))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/v1/financial-goals").header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.length()").value(1));
        assertFalse(Boolean.TRUE.equals(jdbcTemplate.queryForObject(
                "select deleted_at is null from financial_goals where id = ?", Boolean.class, completeId)));
    }

    @Test
    void rejectsInvalidMoneyCurrencyAndForeignAccountAndIsolatesUsers() throws Exception {
        mockMvc.perform(get("/api/v1/financial-goals")).andExpect(status().isUnauthorized());
        mockMvc.perform(get("/api/v1/financial-goals").header("Authorization", "Bearer invalid.jwt.token"))
                .andExpect(status().isUnauthorized());
        String owner = register();
        String other = register();
        String foreignAccount = createAccount(other, "USD");

        mockMvc.perform(post("/api/v1/financial-goals").header("Authorization", bearer(owner))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(goalBody("Zero target", 0, 0, "USD", null, LocalDate.now().plusDays(1)).toString()))
                .andExpect(status().isBadRequest());
        mockMvc.perform(post("/api/v1/financial-goals").header("Authorization", bearer(owner))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(goalBody("Over target", 100, 101, "USD", null, LocalDate.now().plusDays(1)).toString()))
                .andExpect(status().isUnprocessableEntity());
        mockMvc.perform(post("/api/v1/financial-goals").header("Authorization", bearer(owner))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(goalBody("Bad currency", 100, 0, "usd", null, LocalDate.now().plusDays(1)).toString()))
                .andExpect(status().isBadRequest());
        mockMvc.perform(post("/api/v1/financial-goals").header("Authorization", bearer(owner))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(goalBody("Foreign account", 100, 0, "USD", foreignAccount,
                                LocalDate.now().plusDays(1)).toString()))
                .andExpect(status().isNotFound());
        assertEquals(0, jdbcTemplate.queryForObject("select count(*) from financial_goals where owner_id = ?",
                Integer.class, owner));

        String ownAccount = createAccount(owner, "USD");
        String goal = createGoal(owner, goalBody("Private goal", 10_000, 0, "USD", ownAccount,
                LocalDate.now().plusDays(30)));
        mockMvc.perform(get("/api/v1/financial-goals/{id}", goal).header("Authorization", bearer(other)))
                .andExpect(status().isNotFound());
        mockMvc.perform(delete("/api/v1/financial-goals/{id}", goal).header("Authorization", bearer(other)))
                .andExpect(status().isNotFound());
    }

    @Test
    void overdueStatusIsCalculatedFromTargetDate() throws Exception {
        String token = register();
        String goal = createGoal(token, goalBody("Old target", 2_000, 1_000, "USD", null,
                LocalDate.now().minusDays(1)));
        mockMvc.perform(get("/api/v1/financial-goals/{id}", goal).header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.status").value("overdue"));
        mockMvc.perform(get("/api/v1/financial-goals/summary").header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.overdueCount").value(1));
    }

    private String register() throws Exception {
        String unique = UUID.randomUUID().toString();
        ObjectNode body = objectMapper.createObjectNode().put("email", unique + "@example.test")
                .put("password", "a-strong-password-123").put("fullName", "Goal Test User");
        body.set("device", objectMapper.createObjectNode().put("deviceId", "goal-device-" + unique)
                .put("platform", "windows"));
        String response = mockMvc.perform(post("/api/v1/auth/register").contentType(MediaType.APPLICATION_JSON)
                        .content(body.toString())).andExpect(status().isCreated()).andReturn().getResponse()
                .getContentAsString();
        String token = objectMapper.readTree(response).path("data").path("accessToken").asText();
        assertFalse(token.isBlank());
        return token;
    }

    private String createAccount(String token, String currency) throws Exception {
        ObjectNode body = objectMapper.createObjectNode().put("name", "Savings account")
                .put("type", "Savings Account").put("currencyCode", currency);
        String response = mockMvc.perform(post("/api/v1/accounts").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private String createGoal(String token, ObjectNode body) throws Exception {
        String response = mockMvc.perform(post("/api/v1/financial-goals").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        JsonNode data = objectMapper.readTree(response).path("data");
        return data.path("id").asText();
    }

    private ObjectNode goalBody(String name, long target, long current, String currency,
                                String account, LocalDate targetDate) {
        ObjectNode body = objectMapper.createObjectNode().put("name", name).put("targetMinor", target)
                .put("currentMinor", current).put("currencyCode", currency).put("targetDate", targetDate.toString())
                .put("icon", "savings");
        if (account != null) body.put("linkedAccountId", account);
        return body;
    }

    private static String bearer(String token) { return "Bearer " + token; }
}
