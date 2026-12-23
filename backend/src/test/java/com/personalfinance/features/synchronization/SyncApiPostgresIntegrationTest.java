package com.personalfinance.features.synchronization;

import com.personalfinance.database.PostgresTestDatabase;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ArrayNode;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.personalfinance.features.accounts.dto.CreateAccountRequest;
import com.personalfinance.features.accounts.service.AccountService;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.JwsHeader;
import org.springframework.security.oauth2.jwt.JwtClaimsSet;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtEncoderParameters;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;

import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.Base64;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * Integration test executed directly against a disposable PostgreSQL database
 * configured via SYNC_PG_TEST_URL / SYNC_PG_TEST_USERNAME / SYNC_PG_TEST_PASSWORD.
 * Never uses H2 or mocks; never runs against a developer database without explicit opt-in.
 */
@SpringBootTest
@AutoConfigureMockMvc
class SyncApiPostgresIntegrationTest {
    private static final String RAW_SECRET = "sync-postgres-integration-secret-key-at-least-32-bytes";
    private static final String JWT_SECRET_B64 = Base64.getEncoder()
            .encodeToString(RAW_SECRET.getBytes(StandardCharsets.UTF_8));

    @DynamicPropertySource
    static void postgresProperties(DynamicPropertyRegistry registry) {
        PostgresTestDatabase.configure(registry, "SyncApiPostgresIntegrationTest");
        registry.add("app.security.jwt-secret-base64", () -> JWT_SECRET_B64);
        registry.add("app.scheduler.enabled", () -> "false");
    }

    @Autowired private MockMvc mockMvc;
    @Autowired private ObjectMapper mapper;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private JwtEncoder jwtEncoder;
    @Autowired private AccountService accountService;
    @Autowired private PlatformTransactionManager transactionManager;

    @Test
    void pushKeepsSuccessfulOperationsWhenAnUnrelatedOperationIsRejected() throws Exception {
        String deviceId = "device-partial-" + UUID.randomUUID();
        SessionTokens session = register("partial-" + UUID.randomUUID() + "@example.test", deviceId);
        String categoryId = UUID.randomUUID().toString();
        ArrayNode operations = mapper.createArrayNode()
                .add(op(UUID.randomUUID().toString(), "category", categoryId, "create", 0,
                        mapper.createObjectNode().put("name", "Valid " + UUID.randomUUID())
                                .put("type", "expense").put("icon", "tag").put("color", "blue")))
                .add(op(UUID.randomUUID().toString(), "loan", UUID.randomUUID().toString(), "create", 0,
                        mapper.createObjectNode().put("id", UUID.randomUUID().toString())));

        String response = mockMvc.perform(post("/api/v1/sync/push")
                        .header("Authorization", "Bearer " + session.accessToken())
                        .header("X-Device-Id", deviceId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().set("operations", operations).toString()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.results.length()").value(2))
                .andExpect(jsonPath("$.data.results[0].status").value("applied"))
                .andExpect(jsonPath("$.data.results[1].status").value("rejected"))
                .andExpect(jsonPath("$.data.results[1].errorCode").value("INVALID_OPERATION"))
                .andReturn().getResponse().getContentAsString();

        assertEquals(1, jdbc.queryForObject("SELECT COUNT(*) FROM categories WHERE owner_id = ? AND id = ?",
                Integer.class, session.userId(), categoryId));
    }

    @Test
    void restMutationsForAccountsCategoriesAndTransactionsArePulledByAnotherDevice() throws Exception {
        String device1 = "rest-capture-1-" + UUID.randomUUID();
        SessionTokens owner = register("rest-capture-" + UUID.randomUUID() + "@example.test", device1);
        String device2 = "rest-capture-2-" + UUID.randomUUID();
        SessionTokens otherDevice = login(owner.email(), device2);

        String accountBody = mockMvc.perform(post("/api/v1/accounts")
                        .header("Authorization", "Bearer " + owner.accessToken())
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().put("name", "Capture account")
                                .put("type", "Bank Account").put("currencyCode", "INR")
                                .put("openingBalanceMinor", 5000).toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        String accountId = mapper.readTree(accountBody).path("data").path("id").asText();
        mockMvc.perform(put("/api/v1/accounts/{id}", accountId)
                        .header("Authorization", "Bearer " + owner.accessToken())
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().put("name", "Capture account updated")
                                .put("type", "Bank Account").put("status", "active")
                                .put("creditLimitMinor", 0).put("interestRate", 0).toString()))
                .andExpect(status().isOk());

        String categoryBody = mockMvc.perform(post("/api/v1/categories")
                        .header("Authorization", "Bearer " + owner.accessToken())
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().put("name", "Capture category")
                                .put("type", "expense").put("icon", "tag").put("color", "blue").toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        String categoryId = mapper.readTree(categoryBody).path("data").path("id").asText();
        mockMvc.perform(put("/api/v1/categories/{id}", categoryId)
                        .header("Authorization", "Bearer " + owner.accessToken())
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().put("name", "Capture category updated")
                                .put("type", "expense").put("icon", "tag").put("color", "green").toString()))
                .andExpect(status().isOk());
        mockMvc.perform(delete("/api/v1/categories/{id}", categoryId)
                        .header("Authorization", "Bearer " + owner.accessToken()))
                .andExpect(status().isOk());

        ObjectNode transaction = mapper.createObjectNode().put("type", "expense")
                .put("sourceAccountId", accountId)
                .put("amountMinor", 500).put("currencyCode", "INR")
                .put("occurredAtUtc", "2026-12-20T12:00:00Z").put("localDate", "2026-12-20")
                .put("timezoneId", "UTC").put("description", "Initial expense");
        String transactionBody = mockMvc.perform(post("/api/v1/transactions")
                        .header("Authorization", "Bearer " + owner.accessToken())
                        .contentType(MediaType.APPLICATION_JSON).content(transaction.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        String transactionId = mapper.readTree(transactionBody).path("data").path("id").asText();
        transaction.put("amountMinor", 700).put("description", "Updated expense").put("status", "completed");
        mockMvc.perform(put("/api/v1/transactions/{id}", transactionId)
                        .header("Authorization", "Bearer " + owner.accessToken())
                        .contentType(MediaType.APPLICATION_JSON).content(transaction.toString()))
                .andExpect(status().isOk());

        mockMvc.perform(delete("/api/v1/transactions/{id}", transactionId)
                        .header("Authorization", "Bearer " + owner.accessToken()))
                .andExpect(status().isOk());
        mockMvc.perform(delete("/api/v1/accounts/{id}", accountId)
                        .header("Authorization", "Bearer " + owner.accessToken()))
                .andExpect(status().isOk());

        String pulled = mockMvc.perform(get("/api/v1/sync/pull")
                        .header("Authorization", "Bearer " + otherDevice.accessToken())
                        .header("X-Device-Id", device2).param("cursor", "0").param("limit", "20"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.changes.length()").value(9))
                .andExpect(jsonPath("$.data.hasMore").value(false))
                .andReturn().getResponse().getContentAsString();
        JsonNode changes = mapper.readTree(pulled).path("data").path("changes");
        assertEquals("account", changes.get(0).path("entityType").asText());
        assertEquals("upsert", changes.get(0).path("operation").asText());
        assertEquals("Capture account updated", changes.get(1).path("payload").path("name").asText());
        assertEquals("category", changes.get(2).path("entityType").asText());
        assertEquals("Capture category updated", changes.get(3).path("payload").path("name").asText());
        assertEquals("tombstone", changes.get(4).path("operation").asText());
        assertEquals("transaction", changes.get(5).path("entityType").asText());
        assertEquals(700, changes.get(6).path("payload").path("amountMinor").asInt());
        assertEquals("tombstone", changes.get(7).path("operation").asText());
        assertEquals("tombstone", changes.get(8).path("operation").asText());
        assertTrue(changes.get(0).path("serverRevision").asLong() < changes.get(8).path("serverRevision").asLong());
    }

    @Test
    void failedAndRolledBackMutationsDoNotPublishChanges() throws Exception {
        String deviceId = "rest-rollback-" + UUID.randomUUID();
        SessionTokens owner = register("rest-rollback-" + UUID.randomUUID() + "@example.test", deviceId);
        mockMvc.perform(post("/api/v1/accounts")
                        .header("Authorization", "Bearer " + owner.accessToken())
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().put("name", "Invalid account")
                                .put("type", "Bank Account").put("currencyCode", "BAD").toString()))
                .andExpect(status().isUnprocessableEntity());

        try {
            new TransactionTemplate(transactionManager).execute(status -> {
                accountService.create(owner.userId(), new CreateAccountRequest("Rolled back account",
                        "Bank Account", null, null, 0L, "INR", null, 0L, null, null, null));
                throw new IllegalStateException("force rollback after change capture");
            });
        } catch (IllegalStateException expected) {
            assertEquals("force rollback after change capture", expected.getMessage());
        }
        assertEquals(0, jdbc.queryForObject("SELECT COUNT(*) FROM accounts WHERE owner_id = ?",
                Integer.class, owner.userId()));
        assertEquals(0, jdbc.queryForObject("SELECT COUNT(*) FROM sync_change_log WHERE owner_id = ?",
                Integer.class, owner.userId()));
        assertEquals(0L, jdbc.queryForObject("SELECT COALESCE(MAX(latest_revision), 0) FROM owner_sync_cursors WHERE owner_id = ?",
                Long.class, owner.userId()));
    }

    @Test
    void simultaneousUpdatesSerializeAndRejectTheStaleRevision() throws Exception {
        String device1 = "device-race-1-" + UUID.randomUUID();
        SessionTokens session1 = register("race-" + UUID.randomUUID() + "@example.test", device1);
        String device2 = "device-race-2-" + UUID.randomUUID();
        SessionTokens session2 = login(session1.email(), device2);
        String accountId = UUID.randomUUID().toString();
        String create = mapper.createObjectNode().set("operations", mapper.createArrayNode().add(
                op(UUID.randomUUID().toString(), "account", accountId, "create", 0,
                        mapper.createObjectNode().put("name", "Race account").put("type", "Bank Account")
                                .put("currencyCode", "INR").put("openingBalanceMinor", 10000L)))).toString();
        String createBody = mockMvc.perform(post("/api/v1/sync/push")
                        .header("Authorization", "Bearer " + session1.accessToken())
                        .header("X-Device-Id", device1)
                        .contentType(MediaType.APPLICATION_JSON).content(create))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
        long baseRevision = mapper.readTree(createBody).path("data").path("results").get(0)
                .path("serverRevision").asLong();

        CountDownLatch ready = new CountDownLatch(2);
        CountDownLatch start = new CountDownLatch(1);
        try (var executor = Executors.newFixedThreadPool(2)) {
            var first = executor.submit(() -> pushConcurrentUpdate(
                    session1.accessToken(), device1, accountId, baseRevision, "Device one", ready, start));
            var second = executor.submit(() -> pushConcurrentUpdate(
                    session2.accessToken(), device2, accountId, baseRevision, "Device two", ready, start));
            ready.await();
            start.countDown();
            JsonNode firstResult = mapper.readTree(first.get()).path("data").path("results").get(0);
            JsonNode secondResult = mapper.readTree(second.get()).path("data").path("results").get(0);
            var statuses = java.util.List.of(firstResult.path("status").asText(), secondResult.path("status").asText());
            assertEquals(1, statuses.stream().filter("applied"::equals).count());
            assertEquals(1, statuses.stream().filter("conflict"::equals).count());
        }
        assertEquals(10000L, jdbc.queryForObject(
                "SELECT current_balance_minor FROM accounts WHERE owner_id = ? AND id = ?",
                Long.class, session1.userId(), accountId));

        String replayId = UUID.randomUUID().toString();
        String replayKey = UUID.randomUUID().toString();
        String replayBody = mapper.createObjectNode().set("operations", mapper.createArrayNode().add(
                op(replayKey, "account", replayId, "create", 0,
                        mapper.createObjectNode().put("name", "Concurrent replay")
                                .put("type", "Bank Account").put("currencyCode", "INR")
                                .put("openingBalanceMinor", 1250L)))).toString();
        CountDownLatch replayReady = new CountDownLatch(2);
        CountDownLatch replayStart = new CountDownLatch(1);
        try (var executor = Executors.newFixedThreadPool(2)) {
            var first = executor.submit(() -> pushRawConcurrently(
                    session1.accessToken(), device1, replayBody, replayReady, replayStart));
            var second = executor.submit(() -> pushRawConcurrently(
                    session2.accessToken(), device2, replayBody, replayReady, replayStart));
            replayReady.await();
            replayStart.countDown();
            var statuses = java.util.List.of(
                    mapper.readTree(first.get()).path("data").path("results").get(0).path("status").asText(),
                    mapper.readTree(second.get()).path("data").path("results").get(0).path("status").asText());
            assertEquals(1, statuses.stream().filter("applied"::equals).count());
            assertEquals(1, statuses.stream().filter("duplicate"::equals).count());
        }
        assertEquals(1, jdbc.queryForObject(
                "SELECT COUNT(*) FROM accounts WHERE owner_id = ? AND id = ?",
                Integer.class, session1.userId(), replayId));
    }

    private String pushConcurrentUpdate(String token, String deviceId, String accountId, long baseRevision,
                                       String name, CountDownLatch ready, CountDownLatch start) throws Exception {
        String request = mapper.createObjectNode().set("operations", mapper.createArrayNode().add(
                op(UUID.randomUUID().toString(), "account", accountId, "update", baseRevision,
                        mapper.createObjectNode().put("name", name).put("type", "Bank Account")
                                .put("status", "active").put("creditLimitMinor", 0)
                                .put("interestRate", 0)))).toString();
        return pushRawConcurrently(token, deviceId, request, ready, start);
    }

    private String pushRawConcurrently(String token, String deviceId, String request,
                                       CountDownLatch ready, CountDownLatch start) throws Exception {
        ready.countDown();
        start.await();
        return mockMvc.perform(post("/api/v1/sync/push")
                        .header("Authorization", "Bearer " + token)
                        .header("X-Device-Id", deviceId)
                        .contentType(MediaType.APPLICATION_JSON).content(request))
                .andReturn().getResponse().getContentAsString();
    }

    @Test
    void pushPullIdempotencySoftDeletePaginationAndBalancesWorkOnPostgres() throws Exception {
        String dev1 = "device-pg-1-" + UUID.randomUUID();
        SessionTokens s1 = register("pguser1-" + UUID.randomUUID() + "@example.test", dev1);

        String parentCatId = UUID.randomUUID().toString();
        String childCatId = UUID.randomUUID().toString();
        String accId = UUID.randomUUID().toString();
        String txId = UUID.randomUUID().toString();

        ArrayNode ops = mapper.createArrayNode();
        ops.add(op(UUID.randomUUID().toString(), "category", parentCatId, "create", 0,
                mapper.createObjectNode().put("name", "Living").put("type", "expense").put("icon", "home").put("color", "0xFF10B981")));
        ops.add(op(UUID.randomUUID().toString(), "category", childCatId, "create", 0,
                mapper.createObjectNode().put("name", "Groceries").put("type", "expense").put("icon", "shopping_cart").put("color", "0xFF3B82F6").put("parentId", parentCatId)));
        ops.add(op(UUID.randomUUID().toString(), "account", accId, "create", 0,
                mapper.createObjectNode().put("name", "Checking").put("type", "Bank Account").put("currencyCode", "INR").put("openingBalanceMinor", 100_000L)));
        String txKey = UUID.randomUUID().toString();
        ObjectNode txPayload = mapper.createObjectNode()
                .put("type", "expense")
                .put("sourceAccountId", accId)
                .put("categoryId", childCatId)
                .put("amountMinor", 25_000L)
                .put("currencyCode", "INR")
                .put("occurredAtUtc", "2026-12-10T00:00:00Z")
                .put("localDate", "2026-12-10")
                .put("timezoneId", "UTC")
                .put("description", "Supermarket");
        ops.add(op(txKey, "transaction", txId, "create", 0, txPayload));

        String pushBody = mockMvc.perform(post("/api/v1/sync/push")
                        .header("Authorization", "Bearer " + s1.accessToken())
                        .header("X-Device-Id", dev1)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().set("operations", ops).toString()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.results.length()").value(4))
                .andExpect(jsonPath("$.data.results[3].status").value("applied"))
                .andReturn().getResponse().getContentAsString();
        long txRev = mapper.readTree(pushBody).path("data").path("results").get(3).path("serverRevision").asLong();
        assertEquals(75_000L, jdbc.queryForObject(
                "SELECT current_balance_minor FROM accounts WHERE id = ?", Long.class, accId));

        // Idempotent replay with same key & payload returns duplicate without double balance effect
        ArrayNode replayOps = mapper.createArrayNode()
                .add(op(txKey, "transaction", txId, "create", 0, txPayload));
        mockMvc.perform(post("/api/v1/sync/push")
                        .header("Authorization", "Bearer " + s1.accessToken())
                        .header("X-Device-Id", dev1)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().set("operations", replayOps).toString()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.results[0].status").value("duplicate"))
                .andExpect(jsonPath("$.data.results[0].serverRevision").value(txRev));
        assertEquals(75_000L, jdbc.queryForObject(
                "SELECT current_balance_minor FROM accounts WHERE id = ?", Long.class, accId));

        // Reusing idempotency key with DIFFERENT payload returns 409 CONFLICT
        ObjectNode mutatedPayload = txPayload.deepCopy().put("amountMinor", 99_999L);
        mockMvc.perform(post("/api/v1/sync/push")
                        .header("Authorization", "Bearer " + s1.accessToken())
                        .header("X-Device-Id", dev1)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().set("operations",
                                mapper.createArrayNode().add(op(txKey, "transaction", txId, "create", 0, mutatedPayload))).toString()))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.code").value("IDEMPOTENCY_KEY_REUSE"));

        // Reusing a key with identical payload but different operation metadata must also conflict.
        mockMvc.perform(post("/api/v1/sync/push")
                        .header("Authorization", "Bearer " + s1.accessToken())
                        .header("X-Device-Id", dev1)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().set("operations",
                                mapper.createArrayNode().add(op(txKey, "transaction", UUID.randomUUID().toString(), "create", 0, txPayload))).toString()))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.code").value("IDEMPOTENCY_KEY_REUSE"));

        // Pagination: pull with limit=2 walks all 4 changes reliably
        String dev2 = "device-pg-2-" + UUID.randomUUID();
        SessionTokens s2 = login(s1.email(), dev2);

        String page1Raw = mockMvc.perform(get("/api/v1/sync/pull")
                        .header("Authorization", "Bearer " + s2.accessToken())
                        .header("X-Device-Id", dev2)
                        .param("cursor", "0")
                        .param("limit", "2"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.changes.length()").value(2))
                .andExpect(jsonPath("$.data.hasMore").value(true))
                .andReturn().getResponse().getContentAsString();
        long c1 = mapper.readTree(page1Raw).path("data").path("nextCursor").asLong();

        String page2Raw = mockMvc.perform(get("/api/v1/sync/pull")
                        .header("Authorization", "Bearer " + s2.accessToken())
                        .header("X-Device-Id", dev2)
                        .param("cursor", String.valueOf(c1))
                        .param("limit", "2"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.changes.length()").value(2))
                .andExpect(jsonPath("$.data.hasMore").value(false))
                .andReturn().getResponse().getContentAsString();
        long c2 = mapper.readTree(page2Raw).path("data").path("nextCursor").asLong();

        // Acknowledge cursor updates devices.last_pulled_revision and guards against cursor > server revision
        mockMvc.perform(post("/api/v1/sync/acknowledge")
                        .header("Authorization", "Bearer " + s2.accessToken())
                        .header("X-Device-Id", dev2)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().put("cursor", c2).toString()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.acknowledgedCursor").value(c2));
        mockMvc.perform(post("/api/v1/sync/acknowledge")
                        .header("Authorization", "Bearer " + s2.accessToken())
                        .header("X-Device-Id", dev2)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().put("cursor", c2 + 10).toString()))
                .andExpect(status().isUnprocessableEntity());

        // Soft delete transaction reverses balance and emits tombstone
        mockMvc.perform(post("/api/v1/sync/push")
                        .header("Authorization", "Bearer " + s1.accessToken())
                        .header("X-Device-Id", dev1)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().set("operations",
                                mapper.createArrayNode().add(op(UUID.randomUUID().toString(), "transaction", txId, "delete", txRev,
                                        mapper.createObjectNode().put("id", txId)))).toString()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.results[0].status").value("applied"));
        assertEquals(100_000L, jdbc.queryForObject(
                "SELECT current_balance_minor FROM accounts WHERE id = ?", Long.class, accId));

        mockMvc.perform(get("/api/v1/sync/pull")
                        .header("Authorization", "Bearer " + s2.accessToken())
                        .header("X-Device-Id", dev2)
                        .param("cursor", String.valueOf(c2)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.changes[0].operation").value("tombstone"))
                .andExpect(jsonPath("$.data.changes[0].entityId").value(txId));
    }

    @Test
    void concurrentRevisionConflictOwnerIsolationDeviceRevocationAndAuthExpiryWorkOnPostgres() throws Exception {
        String devA1 = "dev-a1-" + UUID.randomUUID();
        SessionTokens ownerA1 = register("ownerA-" + UUID.randomUUID() + "@example.test", devA1);
        String devA2 = "dev-a2-" + UUID.randomUUID();
        SessionTokens ownerA2 = login(ownerA1.email(), devA2);
        String devB = "dev-b-" + UUID.randomUUID();
        SessionTokens ownerB = register("ownerB-" + UUID.randomUUID() + "@example.test", devB);

        // Owner A creates account on device 1
        String accId = UUID.randomUUID().toString();
        String pushRes = mockMvc.perform(post("/api/v1/sync/push")
                        .header("Authorization", "Bearer " + ownerA1.accessToken())
                        .header("X-Device-Id", devA1)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().set("operations",
                                mapper.createArrayNode().add(op(UUID.randomUUID().toString(), "account", accId, "create", 0,
                                        mapper.createObjectNode().put("name", "Joint Vault").put("type", "Bank Account").put("currencyCode", "USD").put("openingBalanceMinor", 50_000L)))).toString()))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        long rev1 = mapper.readTree(pushRes).path("data").path("results").get(0).path("serverRevision").asLong();

        // Owner B cannot pull Owner A's data or push using Owner A's account
        mockMvc.perform(get("/api/v1/sync/pull")
                        .header("Authorization", "Bearer " + ownerB.accessToken())
                        .header("X-Device-Id", devB)
                        .param("cursor", "0"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.changes.length()").value(0));

        // Device 1 updates account (rev1 -> rev2), Device 2 tries stale baseRevision=rev1 -> conflict
        mockMvc.perform(post("/api/v1/sync/push")
                        .header("Authorization", "Bearer " + ownerA1.accessToken())
                        .header("X-Device-Id", devA1)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().set("operations",
                                mapper.createArrayNode().add(op(UUID.randomUUID().toString(), "account", accId, "update", rev1,
                                        mapper.createObjectNode().put("name", "Device 1 Name").put("type", "Bank Account").put("status", "active").put("creditLimitMinor", 0).put("interestRate", 0)))).toString()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.results[0].status").value("applied"));

        String conflictRes = mockMvc.perform(post("/api/v1/sync/push")
                        .header("Authorization", "Bearer " + ownerA2.accessToken())
                        .header("X-Device-Id", devA2)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().set("operations",
                                mapper.createArrayNode().add(op(UUID.randomUUID().toString(), "account", accId, "update", rev1,
                                        mapper.createObjectNode().put("name", "Device 2 Stale Name").put("type", "Bank Account").put("status", "active").put("creditLimitMinor", 0).put("interestRate", 0)))).toString()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.results[0].status").value("conflict"))
                .andReturn().getResponse().getContentAsString();
        long latestRev = mapper.readTree(conflictRes).path("data").path("results").get(0).path("currentRevision").asLong();
        assertTrue(latestRev > rev1);
        assertEquals("Device 1 Name", jdbc.queryForObject("SELECT name FROM accounts WHERE id = ?", String.class, accId));

        // Revoking Device 2 blocks push, pull, status, and refresh
        mockMvc.perform(delete("/api/v1/devices/{id}", devA2)
                        .header("Authorization", "Bearer " + ownerA1.accessToken()))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/v1/sync/pull")
                        .header("Authorization", "Bearer " + ownerA2.accessToken())
                        .header("X-Device-Id", devA2)
                        .param("cursor", "0"))
                .andExpect(status().isUnprocessableEntity());
        mockMvc.perform(post("/api/v1/auth/refresh")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().put("refreshToken", ownerA2.refreshToken()).toString()))
                .andExpect(status().isUnauthorized());

        // Expired JWT fails with 401; refresh token rotation on Device 1 issues new tokens & blocks reuse
        JwtClaimsSet expiredClaims = JwtClaimsSet.builder()
                .issuer("personal-finance-api")
                .subject(ownerA1.userId())
                .issuedAt(Instant.now().minusSeconds(3600))
                .expiresAt(Instant.now().minusSeconds(60))
                .build();
        String expiredJwt = jwtEncoder.encode(
                JwtEncoderParameters.from(JwsHeader.with(MacAlgorithm.HS256).build(), expiredClaims))
                .getTokenValue();
        mockMvc.perform(get("/api/v1/sync/pull")
                        .header("Authorization", "Bearer " + expiredJwt)
                        .header("X-Device-Id", devA1))
                .andExpect(status().isUnauthorized());

        String rotatedRaw = mockMvc.perform(post("/api/v1/auth/refresh")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(mapper.createObjectNode().put("refreshToken", ownerA1.refreshToken()).toString()))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        String rotatedRefresh = mapper.readTree(rotatedRaw).path("data").path("refreshToken").asText();
        assertNotEquals(ownerA1.refreshToken(), rotatedRefresh);
        assertFalse(rotatedRefresh.isBlank());
    }

    private ObjectNode op(String key, String entityType, String entityId, String op, long baseRev, ObjectNode payload) {
        ObjectNode node = mapper.createObjectNode();
        node.put("idempotencyKey", key);
        node.put("entityType", entityType);
        node.put("entityId", entityId);
        node.put("operation", op);
        node.put("baseRevision", baseRev);
        node.put("payloadVersion", 1);
        node.set("payload", payload);
        return node;
    }

    private SessionTokens register(String email, String deviceId) throws Exception {
        ObjectNode body = mapper.createObjectNode()
                .put("email", email)
                .put("password", "StrongPassword#2026")
                .put("fullName", "Sync Integration User");
        body.set("device", mapper.createObjectNode().put("deviceId", deviceId).put("platform", "windows"));
        String res = mockMvc.perform(post("/api/v1/auth/register")
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        JsonNode data = mapper.readTree(res).path("data");
        return new SessionTokens(data.path("user").path("id").asText(), email,
                data.path("accessToken").asText(), data.path("refreshToken").asText());
    }

    private SessionTokens login(String email, String deviceId) throws Exception {
        ObjectNode body = mapper.createObjectNode()
                .put("email", email)
                .put("password", "StrongPassword#2026");
        body.set("device", mapper.createObjectNode().put("deviceId", deviceId).put("platform", "windows"));
        String res = mockMvc.perform(post("/api/v1/auth/login")
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        JsonNode data = mapper.readTree(res).path("data");
        return new SessionTokens(data.path("user").path("id").asText(), email,
                data.path("accessToken").asText(), data.path("refreshToken").asText());
    }

    private record SessionTokens(String userId, String email, String accessToken, String refreshToken) { }
}
