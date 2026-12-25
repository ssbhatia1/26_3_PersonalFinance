package com.personalfinance.features.accounts;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.personalfinance.database.PostgresTestDatabase;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;

import java.math.BigDecimal;
import java.util.Base64;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@AutoConfigureMockMvc
class AccountApiIntegrationTest {
    private static final String TEST_JWT_SECRET = Base64.getEncoder()
            .encodeToString("integration-test-secret-key-at-least-32-bytes".getBytes());

    @DynamicPropertySource
    static void configureProperties(DynamicPropertyRegistry registry) {
        PostgresTestDatabase.configure(registry, "AccountApiIntegrationTest");
        registry.add("app.security.jwt-secret-base64", () -> TEST_JWT_SECRET);
        registry.add("app.scheduler.enabled", () -> "false");
    }

    @Autowired
    private MockMvc mockMvc;
    @Autowired
    private ObjectMapper objectMapper;
    @Autowired
    private JdbcTemplate jdbcTemplate;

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
    void supportsCanonicalAccountTypesFiltersAndPagination() throws Exception {
        String token = registerAndGetAccessToken();

        mockMvc.perform(get("/api/v1/accounts/types")
                        .header("Authorization", bearer(token)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.length()").value(15));

        createTypedAccount(token, "Daily Cash", "cash", 2_000, "INR", "active");
        createTypedAccount(token, "HDFC Savings", "Savings Account", 50_000, "INR", "active");
        createTypedAccount(token, "Amex Card", "Credit Card", -1_500, "USD", "frozen");
        createTypedAccount(token, "PayTM Wallet", "Digital Wallet", 1_000, "INR", "active");
        createTypedAccount(token, "Biz Current", "Current Account", 10_000, "USD", "closed");

        // Unsupported account type must be rejected
        ObjectNode invalidType = objectMapper.createObjectNode()
                .put("name", "Invalid")
                .put("type", "UnknownPonziAccount")
                .put("openingBalanceMinor", 0)
                .put("currencyCode", "USD");
        mockMvc.perform(post("/api/v1/accounts")
                        .header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(invalidType.toString()))
                .andExpect(status().isUnprocessableEntity());

        // Filter list
        mockMvc.perform(get("/api/v1/accounts")
                        .header("Authorization", bearer(token))
                        .param("currencyCode", "INR")
                        .param("status", "active"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.length()").value(3));

        mockMvc.perform(get("/api/v1/accounts")
                        .header("Authorization", bearer(token))
                        .param("type", "wallet")
                        .param("search", "PayTM"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.length()").value(1))
                .andExpect(jsonPath("$.data[0].type").value("UPI / Digital Wallet"));

        // Paginated endpoint
        mockMvc.perform(get("/api/v1/accounts/paged")
                        .header("Authorization", bearer(token))
                        .param("page", "0")
                        .param("size", "2"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.items.length()").value(2))
                .andExpect(jsonPath("$.data.totalElements").value(5))
                .andExpect(jsonPath("$.data.totalPages").value(3))
                .andExpect(jsonPath("$.data.hasNext").value(true));

        mockMvc.perform(get("/api/v1/accounts/paged")
                        .header("Authorization", bearer(token))
                        .param("page", "-1")
                        .param("size", "2"))
                .andExpect(status().isUnprocessableEntity());
    }

    @Test
    void partialPatchAndStatusLifecycleProtectHistoryAndStopNewTransactionsWhenClosed() throws Exception {
        String token = registerAndGetAccessToken();
        String accountId = createAccount(token, 10_000, "USD");

        // Partial PATCH updates name and institution only, leaving status/balances intact
        ObjectNode patchReq = objectMapper.createObjectNode()
                .put("name", "Operating Bank")
                .put("institution", "Global Bank")
                .put("openingBalanceMinor", 999_999)
                .put("currencyCode", "EUR");
        mockMvc.perform(patch("/api/v1/accounts/{id}", accountId)
                        .header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(patchReq.toString()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.name").value("Operating Bank"))
                .andExpect(jsonPath("$.data.institution").value("Global Bank"))
                .andExpect(jsonPath("$.data.currencyCode").value("USD"))
                .andExpect(jsonPath("$.data.openingBalanceMinor").value(10_000))
                .andExpect(jsonPath("$.data.currentBalanceMinor").value(10_000))
                .andExpect(jsonPath("$.data.status").value("active"));

        // Archive / close account via PATCH /status
        mockMvc.perform(patch("/api/v1/accounts/{id}/status", accountId)
                        .header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.createObjectNode().put("status", "closed").toString()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.status").value("closed"));

        // New transaction against closed account must fail with 409 CONFLICT
        ObjectNode txBody = objectMapper.createObjectNode()
                .put("type", "expense")
                .put("sourceAccountId", accountId)
                .put("amountMinor", 500)
                .put("currencyCode", "USD")
                .put("occurredAtUtc", "2026-12-20T12:00:00Z")
                .put("localDate", "2026-12-20")
                .put("timezoneId", "UTC");
        mockMvc.perform(post("/api/v1/transactions")
                        .header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(txBody.toString()))
                .andExpect(status().isConflict());

        // Reactivating allows transactions again
        mockMvc.perform(patch("/api/v1/accounts/{id}/status", accountId)
                        .header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.createObjectNode().put("status", "active").toString()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.status").value("active"));
        mockMvc.perform(post("/api/v1/transactions")
                        .header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(txBody.toString()))
                .andExpect(status().isCreated());
    }

    @Test
    void deleteBlocksWhenActiveFinancialHistoryExistsAndSucceedsOnceReferencesDeleted() throws Exception {
        String token = registerAndGetAccessToken();
        String accountA = createAccount(token, 10_000, "USD");
        String accountB = createAccount(token, 5_000, "USD");

        // Record a transfer between A and B
        ObjectNode transfer = objectMapper.createObjectNode()
                .put("type", "transfer")
                .put("sourceAccountId", accountA)
                .put("destinationAccountId", accountB)
                .put("amountMinor", 2_500)
                .put("currencyCode", "USD")
                .put("occurredAtUtc", "2026-12-20T10:00:00Z")
                .put("localDate", "2026-12-20")
                .put("timezoneId", "UTC");
        String txBody = mockMvc.perform(post("/api/v1/transactions")
                        .header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(transfer.toString()))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        String txId = objectMapper.readTree(txBody).path("data").path("id").asText();

        // Neither source nor destination account can be deleted while active transfer exists
        mockMvc.perform(delete("/api/v1/accounts/{id}", accountA)
                        .header("Authorization", bearer(token)))
                .andExpect(status().isConflict());
        mockMvc.perform(delete("/api/v1/accounts/{id}", accountB)
                        .header("Authorization", bearer(token)))
                .andExpect(status().isConflict());

        // Account still accessible
        mockMvc.perform(get("/api/v1/accounts/{id}", accountA)
                        .header("Authorization", bearer(token)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.currentBalanceMinor").value(7_500));

        // Once the referencing transaction is soft-deleted, accounts can be safely soft-deleted
        mockMvc.perform(delete("/api/v1/transactions/{id}", txId)
                        .header("Authorization", bearer(token)))
                .andExpect(status().isOk());
        mockMvc.perform(delete("/api/v1/accounts/{id}", accountA)
                        .header("Authorization", bearer(token)))
                .andExpect(status().isOk());
        mockMvc.perform(delete("/api/v1/accounts/{id}", accountB)
                        .header("Authorization", bearer(token)))
                .andExpect(status().isOk());
    }

    @Test
    void adjustmentsAndReconciliationPreserveLedgerInvariantAndIdempotencyAndSyncFeed() throws Exception {
        String deviceId = "acc-adj-dev-" + UUID.randomUUID();
        AuthSession session = registerSession(deviceId);
        String accountId = createAccount(session.token(), 10_000, "USD");

        // Post an expense of 1_500 -> balance becomes 8_500
        ObjectNode expense = objectMapper.createObjectNode()
                .put("type", "expense")
                .put("sourceAccountId", accountId)
                .put("amountMinor", 1_500)
                .put("currencyCode", "USD")
                .put("occurredAtUtc", "2026-12-20T09:00:00Z")
                .put("localDate", "2026-12-20")
                .put("timezoneId", "UTC");
        mockMvc.perform(post("/api/v1/transactions")
                        .header("Authorization", bearer(session.token()))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(expense.toString()))
                .andExpect(status().isCreated());

        // Adjust balance up from 8_500 to 12_000 (+3_500 adjustment) with Idempotency-Key
        String idemKey = "adj-key-" + UUID.randomUUID();
        ObjectNode adjustUp = objectMapper.createObjectNode()
                .put("targetBalanceMinor", 12_000)
                .put("reason", "Bank interest and statement reconciliation")
                .put("occurredAtUtc", "2026-12-20T12:00:00Z")
                .put("localDate", "2026-12-20")
                .put("timezoneId", "UTC");

        String adj1 = mockMvc.perform(post("/api/v1/accounts/{id}/adjustments", accountId)
                        .header("Authorization", bearer(session.token()))
                        .header("Idempotency-Key", idemKey)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(adjustUp.toString()))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.data.previousBalanceMinor").value(8_500))
                .andExpect(jsonPath("$.data.newBalanceMinor").value(12_000))
                .andExpect(jsonPath("$.data.adjustmentDeltaMinor").value(3_500))
                .andExpect(jsonPath("$.data.adjustmentType").value("increase"))
                .andReturn().getResponse().getContentAsString();

        // Retry with same key & body must NOT adjust twice
        String adjReplay = mockMvc.perform(post("/api/v1/accounts/{id}/adjustments", accountId)
                        .header("Authorization", bearer(session.token()))
                        .header("Idempotency-Key", idemKey)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(adjustUp.toString()))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        assertEquals(
                objectMapper.readTree(adj1).path("data").path("id").asText(),
                objectMapper.readTree(adjReplay).path("data").path("id").asText());

        // Adjust downward from 12_000 to 9_000 (-3_000 reversal)
        ObjectNode adjustDown = objectMapper.createObjectNode()
                .put("targetBalanceMinor", 9_000)
                .put("reason", "Unrecorded bank fee")
                .put("adjustmentType", "correction");
        mockMvc.perform(post("/api/v1/accounts/{id}/adjustments", accountId)
                        .header("Authorization", bearer(session.token()))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(adjustDown.toString()))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.data.previousBalanceMinor").value(12_000))
                .andExpect(jsonPath("$.data.newBalanceMinor").value(9_000))
                .andExpect(jsonPath("$.data.adjustmentDeltaMinor").value(-3_000))
                .andExpect(jsonPath("$.data.adjustmentType").value("correction"));

        // Reconcile endpoint must confirm zero discrepancy: 10_000 - 1_500 + 3_500 - 3_000 = 9_000
        mockMvc.perform(get("/api/v1/accounts/{id}/reconciliation", accountId)
                        .header("Authorization", bearer(session.token())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.openingBalanceMinor").value(10_000))
                .andExpect(jsonPath("$.data.storedCurrentBalanceMinor").value(9_000))
                .andExpect(jsonPath("$.data.ledgerDeltaMinor").value(-1_000))
                .andExpect(jsonPath("$.data.expectedCurrentBalanceMinor").value(9_000))
                .andExpect(jsonPath("$.data.discrepancyMinor").value(0))
                .andExpect(jsonPath("$.data.reconciled").value(true))
                .andExpect(jsonPath("$.data.activeTransactionCount").value(3))
                .andExpect(jsonPath("$.data.adjustmentCount").value(2));

        mockMvc.perform(get("/api/v1/accounts/{id}/adjustments", accountId)
                        .header("Authorization", bearer(session.token())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.length()").value(2));

        // Pull sync feed on same owner confirms latest account balance is captured
        String pullBody = mockMvc.perform(get("/api/v1/sync/pull")
                        .header("Authorization", bearer(session.token()))
                        .header("X-Device-Id", deviceId)
                        .param("cursor", "0")
                        .param("limit", "50"))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        JsonNode changes = objectMapper.readTree(pullBody).path("data").path("changes");
        JsonNode lastChange = changes.get(changes.size() - 1);
        assertEquals("account", lastChange.path("entityType").asText());
        assertEquals(9_000L, lastChange.path("payload").path("currentBalanceMinor").asLong());
        assertTrue(jdbcTemplate.queryForObject(
                "SELECT COUNT(*) FROM account_adjustments WHERE owner_id = ? AND account_id = ?",
                Integer.class, session.userId(), accountId) == 2);
    }

    @Test
    void missingAndInvalidJwtAreRejected() throws Exception {
        mockMvc.perform(get("/api/v1/accounts"))
                .andExpect(status().isUnauthorized());
        mockMvc.perform(get("/api/v1/accounts")
                        .header("Authorization", "Bearer invalid.jwt.token"))
                .andExpect(status().isUnauthorized());
        mockMvc.perform(get("/api/v1/accounts/types"))
                .andExpect(status().isUnauthorized());
    }

    @Test
    void anotherUserCannotReadUpdatePatchArchiveAdjustOrDeleteAccount() throws Exception {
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
        mockMvc.perform(patch("/api/v1/accounts/{id}", accountId)
                        .header("Authorization", bearer(otherToken))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.createObjectNode().put("name", "Hijack").toString()))
                .andExpect(status().isNotFound());
        mockMvc.perform(patch("/api/v1/accounts/{id}/status", accountId)
                        .header("Authorization", bearer(otherToken))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.createObjectNode().put("status", "closed").toString()))
                .andExpect(status().isNotFound());
        mockMvc.perform(post("/api/v1/accounts/{id}/adjustments", accountId)
                        .header("Authorization", bearer(otherToken))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.createObjectNode().put("targetBalanceMinor", 100)
                                .put("reason", "Hijack").toString()))
                .andExpect(status().isNotFound());
        mockMvc.perform(get("/api/v1/accounts/{id}/reconciliation", accountId)
                        .header("Authorization", bearer(otherToken)))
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
        return registerSession("account-test-device-" + UUID.randomUUID()).token();
    }

    private AuthSession registerSession(String deviceId) throws Exception {
        String unique = UUID.randomUUID().toString();
        ObjectNode device = objectMapper.createObjectNode()
                .put("deviceId", deviceId)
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
        JsonNode data = objectMapper.readTree(response).path("data");
        String token = data.path("accessToken").asText();
        String userId = data.path("user").path("id").asText();
        assertFalse(token.isBlank());
        return new AuthSession(userId, token);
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

    private String createTypedAccount(
            String token, String name, String type, long openingBalanceMinor, String currencyCode, String status)
            throws Exception {
        ObjectNode body = objectMapper.createObjectNode()
                .put("name", name)
                .put("type", type)
                .put("openingBalanceMinor", openingBalanceMinor)
                .put("currencyCode", currencyCode)
                .put("status", status);
        String response = mockMvc.perform(post("/api/v1/accounts")
                        .header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body.toString()))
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

    private record AuthSession(String userId, String token) { }
}
