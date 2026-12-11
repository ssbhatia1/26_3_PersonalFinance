package com.personalfinance.features.accounts;

import com.fasterxml.jackson.databind.JsonNode;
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
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;

import java.math.BigDecimal;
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
class AccountApiIntegrationTest {
    @Container
    private static final PostgreSQLContainer<?> POSTGRES =
            new PostgreSQLContainer<>("postgres:16-alpine")
                    .withDatabaseName("personal_finance_accounts_test")
                    .withUsername("accounts_test")
                    .withPassword("accounts_test_password");

    private static final String TEST_JWT_SECRET = Base64.getEncoder()
            .encodeToString("integration-test-secret-key-at-least-32-bytes".getBytes());

    @DynamicPropertySource
    static void configureProperties(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", POSTGRES::getJdbcUrl);
        registry.add("spring.datasource.username", POSTGRES::getUsername);
        registry.add("spring.datasource.password", POSTGRES::getPassword);
        registry.add("app.security.jwt-secret-base64", () -> TEST_JWT_SECRET);
    }

    @Autowired
    private MockMvc mockMvc;
    @Autowired
    private ObjectMapper objectMapper;

    @Test
    void createListGetUpdateAndSoftDeletePreserveExactMinorUnits() throws Exception {
        String token = registerAndGetAccessToken();
        long exactOpeningBalance = 9_007_199_254_740_993L;
        ObjectNode createRequest = createRequest(exactOpeningBalance, "USD");

        String createdBody = mockMvc.perform(post("/api/v1/accounts")
                        .header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(createRequest.toString()))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.success").value(true))
                .andReturn().getResponse().getContentAsString();
        JsonNode created = objectMapper.readTree(createdBody).path("data");
        String accountId = created.path("id").asText();
        assertEquals(exactOpeningBalance, created.path("openingBalanceMinor").longValue());
        assertEquals(exactOpeningBalance, created.path("currentBalanceMinor").longValue());
        assertEquals("USD", created.path("currencyCode").asText());

        mockMvc.perform(get("/api/v1/accounts")
                        .header("Authorization", bearer(token)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.length()").value(1));
        mockMvc.perform(get("/api/v1/accounts/{id}", accountId)
                        .header("Authorization", bearer(token)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.id").value(accountId));

        ObjectNode updateRequest = objectMapper.createObjectNode()
                .put("name", "Updated account")
                .put("type", "Bank Account")
                .put("status", "frozen")
                .put("creditLimitMinor", 5_000)
                .put("openedAt", "2026-12-10")
                .put("notes", "metadata update");
        updateRequest.put("interestRate", new BigDecimal("0.125000"));
        String updatedBody = mockMvc.perform(put("/api/v1/accounts/{id}", accountId)
                        .header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(updateRequest.toString()))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        JsonNode updated = objectMapper.readTree(updatedBody).path("data");
        assertEquals(exactOpeningBalance, updated.path("openingBalanceMinor").longValue());
        assertEquals(exactOpeningBalance, updated.path("currentBalanceMinor").longValue());
        assertEquals("USD", updated.path("currencyCode").asText());
        assertEquals("frozen", updated.path("status").asText());

        mockMvc.perform(delete("/api/v1/accounts/{id}", accountId)
                        .header("Authorization", bearer(token)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true));
        mockMvc.perform(get("/api/v1/accounts")
                        .header("Authorization", bearer(token)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.length()").value(0));
        mockMvc.perform(get("/api/v1/accounts/{id}", accountId)
                        .header("Authorization", bearer(token)))
                .andExpect(status().isNotFound());
    }

    @Test
    void missingAndInvalidJwtAreRejected() throws Exception {
        mockMvc.perform(get("/api/v1/accounts"))
                .andExpect(status().isUnauthorized());
        mockMvc.perform(get("/api/v1/accounts")
                        .header("Authorization", "Bearer invalid.jwt.token"))
                .andExpect(status().isUnauthorized());
    }

    @Test
    void anotherUserCannotReadUpdateOrDeleteAccount() throws Exception {
        String ownerToken = registerAndGetAccessToken();
        String otherToken = registerAndGetAccessToken();
        String accountId = createAccount(ownerToken, 2500, "EUR");

        mockMvc.perform(get("/api/v1/accounts/{id}", accountId)
                        .header("Authorization", bearer(otherToken)))
                .andExpect(status().isNotFound());
        mockMvc.perform(put("/api/v1/accounts/{id}", accountId)
                        .header("Authorization", bearer(otherToken))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(updateRequest().toString()))
                .andExpect(status().isNotFound());
        mockMvc.perform(delete("/api/v1/accounts/{id}", accountId)
                        .header("Authorization", bearer(otherToken)))
                .andExpect(status().isNotFound());
        mockMvc.perform(get("/api/v1/accounts/{id}", accountId)
                        .header("Authorization", bearer(ownerToken)))
                .andExpect(status().isOk());
    }

    @Test
    void invalidCurrencyAndNegativeCreditLimitAreRejected() throws Exception {
        String token = registerAndGetAccessToken();

        mockMvc.perform(post("/api/v1/accounts")
                        .header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(createRequest(0, "usd").toString()))
                .andExpect(status().isBadRequest());
        mockMvc.perform(post("/api/v1/accounts")
                        .header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(createRequest(0, "ZZZ").toString()))
                .andExpect(status().isUnprocessableEntity());

        ObjectNode invalidCreditLimit = createRequest(0, "USD").put("creditLimitMinor", -1);
        mockMvc.perform(post("/api/v1/accounts")
                        .header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(invalidCreditLimit.toString()))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("VALIDATION_ERROR"));
    }

    private String registerAndGetAccessToken() throws Exception {
        String unique = UUID.randomUUID().toString();
        ObjectNode device = objectMapper.createObjectNode()
                .put("deviceId", "account-test-device-" + unique)
                .put("platform", "windows");
        ObjectNode registration = objectMapper.createObjectNode()
                .put("email", unique + "@example.test")
                .put("password", "a-strong-password-123")
                .put("fullName", "Account Test User");
        registration.set("device", device);

        String response = mockMvc.perform(post("/api/v1/auth/register")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(registration.toString()))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        String token = objectMapper.readTree(response).path("data").path("accessToken").asText();
        assertFalse(token.isBlank());
        return token;
    }

    private String createAccount(String token, long openingBalanceMinor, String currencyCode)
            throws Exception {
        String response = mockMvc.perform(post("/api/v1/accounts")
                        .header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(createRequest(openingBalanceMinor, currencyCode).toString()))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private ObjectNode createRequest(long openingBalanceMinor, String currencyCode) {
        return objectMapper.createObjectNode()
                .put("name", "Main account")
                .put("type", "Bank Account")
                .put("openingBalanceMinor", openingBalanceMinor)
                .put("currencyCode", currencyCode);
    }

    private ObjectNode updateRequest() {
        ObjectNode update = objectMapper.createObjectNode()
                .put("name", "Updated account")
                .put("type", "Bank Account")
                .put("status", "active")
                .put("creditLimitMinor", 0);
        update.put("interestRate", new BigDecimal("0.000000"));
        return update;
    }

    private static String bearer(String token) {
        return "Bearer " + token;
    }
}
