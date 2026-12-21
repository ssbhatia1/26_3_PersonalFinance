package com.personalfinance.features.dashboard;

import com.personalfinance.database.PostgresTestDatabase;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;

import java.util.Base64;
import java.util.UUID;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@AutoConfigureMockMvc
class DashboardApiIntegrationTest {
private static final String TEST_JWT_SECRET = Base64.getEncoder()
            .encodeToString("integration-test-secret-key-at-least-32-bytes".getBytes());

        @DynamicPropertySource
    static void configureProperties(DynamicPropertyRegistry registry) {
        PostgresTestDatabase.configure(registry, "DashboardApiIntegrationTest");
        registry.add("app.security.jwt-secret-base64", () -> TEST_JWT_SECRET);
    }

    @Autowired private MockMvc mockMvc;
    @Autowired private ObjectMapper objectMapper;

    @Test
    void dashboardUsesAuthenticatedOwnerAndAggregatesOnlyIncomeAndExpense() throws Exception {
        String owner = register();
        String other = register();
        String source = createAccount(owner, "USD");
        String destination = createAccount(owner, "USD");
        createTransaction(owner, "income", source, null, 5_000);
        createTransaction(owner, "expense", source, null, 1_500);
        createTransaction(owner, "refund", source, null, 300);
        createTransaction(owner, "reversal", source, null, 100);
        createTransaction(owner, "transfer", source, destination, 2_000);

        mockMvc.perform(get("/api/v1/dashboard/income-expenses")
                        .param("startDate", "2026-12-10").param("endDate", "2026-12-10")
                        .header("Authorization", bearer(owner)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.byCurrency[0].currencyCode").value("USD"))
                .andExpect(jsonPath("$.data.byCurrency[0].incomeMinor").value(5_300))
                .andExpect(jsonPath("$.data.byCurrency[0].expenseMinor").value(1_600))
                .andExpect(jsonPath("$.data.byCurrency[0].netCashFlowMinor").value(3_700))
                .andExpect(jsonPath("$.data.byCurrency[0].incomeTransactionCount").value(2))
                .andExpect(jsonPath("$.data.byCurrency[0].expenseTransactionCount").value(2));

        mockMvc.perform(get("/api/v1/dashboard/recent-transactions").param("startDate", "2026-12-10")
                        .param("endDate", "2026-12-10").param("limit", "2")
                        .header("Authorization", bearer(owner)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.returnedCount").value(2));

        mockMvc.perform(get("/api/v1/dashboard").param("startDate", "2026-12-10")
                        .param("endDate", "2026-12-10").header("Authorization", bearer(other)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.accounts.accountCount").value(0))
                .andExpect(jsonPath("$.data.incomeExpenses.byCurrency.length()").value(0))
                .andExpect(jsonPath("$.data.netWorthAvailable").value(false));
    }

    @Test
    void dashboardEndpointsRequireAValidJwt() throws Exception {
        mockMvc.perform(get("/api/v1/dashboard")).andExpect(status().isUnauthorized());
        mockMvc.perform(get("/api/v1/dashboard").header("Authorization", "Bearer invalid.jwt.token"))
                .andExpect(status().isUnauthorized());
    }

    private String register() throws Exception {
        String unique = UUID.randomUUID().toString();
        ObjectNode body = objectMapper.createObjectNode().put("email", unique + "@example.test")
                .put("password", "a-strong-password-123").put("fullName", "Dashboard Test User");
        body.set("device", objectMapper.createObjectNode().put("deviceId", "dashboard-device-" + unique)
                .put("platform", "windows"));
        String response = mockMvc.perform(post("/api/v1/auth/register").contentType(MediaType.APPLICATION_JSON)
                        .content(body.toString())).andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("accessToken").asText();
    }

    private String createAccount(String token, String currency) throws Exception {
        ObjectNode body = objectMapper.createObjectNode().put("name", "Dashboard account " + UUID.randomUUID())
                .put("type", "Bank Account").put("currencyCode", currency).put("openingBalanceMinor", 0);
        String response = mockMvc.perform(post("/api/v1/accounts").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private void createTransaction(String token, String type, String source, String destination, long amount)
            throws Exception {
        ObjectNode body = objectMapper.createObjectNode().put("type", type).put("sourceAccountId", source)
                .put("amountMinor", amount).put("currencyCode", "USD")
                .put("occurredAtUtc", "2026-12-10T10:15:30Z").put("localDate", "2026-12-10")
                .put("timezoneId", "UTC").put("status", "completed");
        if (destination != null) body.put("destinationAccountId", destination);
        mockMvc.perform(post("/api/v1/transactions").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated());
    }

    private static String bearer(String token) { return "Bearer " + token; }
}
