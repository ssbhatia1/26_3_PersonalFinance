package com.personalfinance.features.investments;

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
class InvestmentApiIntegrationTest {
    @Container
    private static final PostgreSQLContainer<?> POSTGRES = new PostgreSQLContainer<>("postgres:16-alpine")
            .withDatabaseName("personal_finance_investments_test")
            .withUsername("investments_test")
            .withPassword("investments_test_password");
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
    void crudFiltersAndCurrencySummaryKeepLinkedAccountBalanceUnchanged() throws Exception {
        String token = register();
        String account = createAccount(token);
        String usd = createInvestment(token, investmentBody("Index ETF", "etf", account, "USD", 10_000, 12_500));
        String inr = createInvestment(token, investmentBody("Gold holding", "gold", null, "INR", 20_000, 19_000));

        mockMvc.perform(get("/api/v1/investments").header("Authorization", bearer(token))
                        .param("type", "exchange traded fund").param("status", "active"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.length()").value(1))
                .andExpect(jsonPath("$.data[0].type").value("etf"));
        mockMvc.perform(get("/api/v1/investments/{id}", usd).header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.gainLossMinor").value(2_500))
                .andExpect(jsonPath("$.data.returnPercentage").value(25.0));
        mockMvc.perform(get("/api/v1/investments/summary").header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.investmentCount").value(2))
                .andExpect(jsonPath("$.data.activeCount").value(2))
                .andExpect(jsonPath("$.data.byCurrency.length()").value(2))
                .andExpect(jsonPath("$.data.byCurrency[0].currencyCode").value("INR"));

        ObjectNode update = investmentBody("Updated ETF", "etf", account, "USD", 15_000, 14_000)
                .put("expectedReturnRate", 9.5).put("startDate", "2025-02-01").put("status", "matured");
        update.remove("currencyCode");
        mockMvc.perform(put("/api/v1/investments/{id}", usd).header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(update.toString()))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.currencyCode").value("USD"))
                .andExpect(jsonPath("$.data.gainLossMinor").value(-1_000));
        mockMvc.perform(get("/api/v1/investments").header("Authorization", bearer(token)).param("status", "matured"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.length()").value(1))
                .andExpect(jsonPath("$.data[0].id").value(usd));
        assertEquals(0L, jdbcTemplate.queryForObject(
                "select current_balance_minor from accounts where id = ?", Long.class, account));

        mockMvc.perform(delete("/api/v1/investments/{id}", inr).header("Authorization", bearer(token)))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/v1/investments").header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.length()").value(1));
        mockMvc.perform(get("/api/v1/investments/{id}", inr).header("Authorization", bearer(token)))
                .andExpect(status().isNotFound());
        assertFalse(Boolean.TRUE.equals(jdbcTemplate.queryForObject(
                "select deleted_at is null from investments where id = ?", Boolean.class, inr)));
    }

    @Test
    void validatesAuthenticationInvestmentFieldsAndAccountOwnership() throws Exception {
        mockMvc.perform(get("/api/v1/investments")).andExpect(status().isUnauthorized());
        mockMvc.perform(get("/api/v1/investments").header("Authorization", "Bearer invalid.jwt.token"))
                .andExpect(status().isUnauthorized());
        String owner = register();
        String other = register();
        String foreignAccount = createAccount(other);

        mockMvc.perform(post("/api/v1/investments").header("Authorization", bearer(owner))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(investmentBody("Invalid currency", "stock", null, "usd", 10, 10).toString()))
                .andExpect(status().isBadRequest());
        mockMvc.perform(post("/api/v1/investments").header("Authorization", bearer(owner))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(investmentBody("Negative value", "stock", null, "USD", 10, -1).toString()))
                .andExpect(status().isBadRequest());
        mockMvc.perform(post("/api/v1/investments").header("Authorization", bearer(owner))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(investmentBody("Invalid type", "collectible", null, "USD", 10, 10).toString()))
                .andExpect(status().isBadRequest());
        mockMvc.perform(post("/api/v1/investments").header("Authorization", bearer(owner))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(investmentBody("Foreign account", "stock", foreignAccount, "USD", 10, 10).toString()))
                .andExpect(status().isNotFound());

        String ownAccount = createAccount(owner);
        String investment = createInvestment(owner,
                investmentBody("Private holding", "stock", ownAccount, "USD", 1_000, 1_000));
        mockMvc.perform(get("/api/v1/investments/{id}", investment).header("Authorization", bearer(other)))
                .andExpect(status().isNotFound());
        mockMvc.perform(put("/api/v1/investments/{id}", investment).header("Authorization", bearer(other))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(investmentBody("Changed", "stock", ownAccount, "USD", 1_000, 2_000).toString()))
                .andExpect(status().isNotFound());
    }

    private String register() throws Exception {
        String unique = UUID.randomUUID().toString();
        ObjectNode body = objectMapper.createObjectNode().put("email", unique + "@example.test")
                .put("password", "a-strong-password-123").put("fullName", "Investment Test User");
        body.set("device", objectMapper.createObjectNode().put("deviceId", "investment-device-" + unique)
                .put("platform", "windows"));
        String response = mockMvc.perform(post("/api/v1/auth/register").contentType(MediaType.APPLICATION_JSON)
                        .content(body.toString())).andExpect(status().isCreated()).andReturn().getResponse()
                .getContentAsString();
        String token = objectMapper.readTree(response).path("data").path("accessToken").asText();
        assertFalse(token.isBlank());
        return token;
    }

    private String createAccount(String token) throws Exception {
        ObjectNode body = objectMapper.createObjectNode().put("name", "Investment account")
                .put("type", "Investment Account").put("currencyCode", "USD");
        String response = mockMvc.perform(post("/api/v1/accounts").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private String createInvestment(String token, ObjectNode body) throws Exception {
        String response = mockMvc.perform(post("/api/v1/investments").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        JsonNode data = objectMapper.readTree(response).path("data");
        return data.path("id").asText();
    }

    private ObjectNode investmentBody(String name, String type, String account, String currency,
                                      long invested, long current) {
        ObjectNode body = objectMapper.createObjectNode().put("name", name).put("type", type)
                .put("investedMinor", invested).put("currentValueMinor", current).put("currencyCode", currency)
                .put("expectedReturnRate", 7.5).put("startDate", "2025-01-01").put("frequency", "monthly")
                .put("notes", "Manual valuation").put("status", "active");
        if (account != null) body.put("accountId", account);
        return body;
    }

    private static String bearer(String token) { return "Bearer " + token; }
}
