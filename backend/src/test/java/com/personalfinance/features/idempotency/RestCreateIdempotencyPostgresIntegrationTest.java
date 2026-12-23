package com.personalfinance.features.idempotency;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.personalfinance.database.PostgresTestDatabase;
import com.personalfinance.features.accounts.dto.CreateAccountRequest;
import com.personalfinance.features.accounts.service.AccountService;
import com.personalfinance.features.categories.dto.CreateCategoryRequest;
import com.personalfinance.features.categories.entity.CategoryType;
import com.personalfinance.features.categories.service.CategoryService;
import com.personalfinance.features.transactions.dto.CreateTransactionRequest;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.service.TransactionService;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.Instant;
import java.time.LocalDate;
import java.util.Base64;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@AutoConfigureMockMvc
class RestCreateIdempotencyPostgresIntegrationTest {
    private static final String JWT_SECRET = Base64.getEncoder()
            .encodeToString("rest-idempotency-test-secret-key-at-least-32-bytes".getBytes());

    @DynamicPropertySource
    static void postgresProperties(DynamicPropertyRegistry registry) {
        PostgresTestDatabase.configure(registry, "RestCreateIdempotencyPostgresIntegrationTest");
        registry.add("app.security.jwt-secret-base64", () -> JWT_SECRET);
        registry.add("app.scheduler.enabled", () -> "false");
    }

    @Autowired private MockMvc mockMvc;
    @Autowired private ObjectMapper mapper;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private AccountService accounts;
    @Autowired private CategoryService categories;
    @Autowired private TransactionService transactions;
    @Autowired private PlatformTransactionManager transactionManager;

    @Test
    void accountCreateReplayMismatchOwnerScopeAndCursorAreCorrect() throws Exception {
        TestUser owner = register();
        String key = "account-key-" + UUID.randomUUID();
        ObjectNode request = accountBody("Keyed account");
        long before = latestRevision(owner.id());

        String first = create("/api/v1/accounts", owner.token(), key, request, 201);
        String replay = create("/api/v1/accounts", owner.token(), key, request, 201);
        String entityId = mapper.readTree(first).path("data").path("id").asText();
        assertEquals(entityId, mapper.readTree(replay).path("data").path("id").asText());
        assertEquals(latestRevision(owner.id()), before + 1);
        assertEquals(1, count("accounts", owner.id()));
        assertEquals(1, countChange(owner.id(), "account", entityId));
        assertEquals(1, countReceipt(owner.id(), "account_create", key));

        create("/api/v1/accounts", owner.token(), key, accountBody("Different account"), 409,
                "IDEMPOTENCY_KEY_REUSE");
        assertEquals(before + 1, latestRevision(owner.id()));
        assertEquals(1, count("accounts", owner.id()));
        assertEquals(1, countChange(owner.id(), "account", entityId));

        TestUser otherOwner = register();
        String other = create("/api/v1/accounts", otherOwner.token(), key, request, 201);
        assertNotEquals(entityId, mapper.readTree(other).path("data").path("id").asText());
        assertEquals(1, count("accounts", otherOwner.id()));
    }

    @Test
    void categoryCreateReplayAndEndpointScopeAreCorrect() throws Exception {
        TestUser owner = register();
        String key = "shared-key-" + UUID.randomUUID();
        ObjectNode request = categoryBody("Keyed category");
        long before = latestRevision(owner.id());
        String first = create("/api/v1/categories", owner.token(), key, request, 201);
        String replay = create("/api/v1/categories", owner.token(), key, request, 201);
        String entityId = mapper.readTree(first).path("data").path("id").asText();
        assertEquals(entityId, mapper.readTree(replay).path("data").path("id").asText());
        assertEquals(before + 1, latestRevision(owner.id()));
        assertEquals(1, count("categories", owner.id()));
        assertEquals(1, countChange(owner.id(), "category", entityId));

        create("/api/v1/categories", owner.token(), key, categoryBody("Different category"), 409,
                "IDEMPOTENCY_KEY_REUSE");
        // The same caller key is an independent namespace on the accounts endpoint.
        String account = create("/api/v1/accounts", owner.token(), key, accountBody("Other endpoint"), 201);
        assertNotEquals(entityId, mapper.readTree(account).path("data").path("id").asText());
        assertEquals(before + 2, latestRevision(owner.id()));
        assertEquals(1, countReceipt(owner.id(), "category_create", key));
        assertEquals(1, countReceipt(owner.id(), "account_create", key));
    }

    @Test
    void transactionCreateReplayDoesNotRepeatBalanceRevisionOrChange() throws Exception {
        TestUser owner = register();
        String accountBody = create("/api/v1/accounts", owner.token(), null, accountBody("Transaction account"), 201);
        String accountId = mapper.readTree(accountBody).path("data").path("id").asText();
        long balanceBefore = jdbc.queryForObject("select current_balance_minor from accounts where owner_id = ? and id = ?",
                Long.class, owner.id(), accountId);
        long revisionBefore = latestRevision(owner.id());
        String key = "transaction-key-" + UUID.randomUUID();
        ObjectNode request = transactionBody(accountId, 750);

        String first = create("/api/v1/transactions", owner.token(), key, request, 201);
        String replay = create("/api/v1/transactions", owner.token(), key, request, 201);
        String transactionId = mapper.readTree(first).path("data").path("id").asText();
        assertEquals(transactionId, mapper.readTree(replay).path("data").path("id").asText());
        assertEquals(revisionBefore + 1, latestRevision(owner.id()));
        assertEquals(balanceBefore - 750, jdbc.queryForObject(
                "select current_balance_minor from accounts where owner_id = ? and id = ?", Long.class, owner.id(), accountId));
        assertEquals(1, count("transactions", owner.id()));
        assertEquals(1, countChange(owner.id(), "transaction", transactionId));
        assertEquals(1, countReceipt(owner.id(), "transaction_create", key));
    }

    @Test
    void concurrentSameKeyRequestsForAllEntityTypesCreateOnce() throws Exception {
        TestUser owner = register();
        String accountKey = "concurrent-account-" + UUID.randomUUID();
        var accountResponses = concurrentCreates("/api/v1/accounts", owner.token(), accountKey,
                accountBody("Concurrent account"));
        assertEquals(accountResponses.get(0).path("data").path("id").asText(),
                accountResponses.get(1).path("data").path("id").asText());

        String accountId = accountResponses.get(0).path("data").path("id").asText();
        String categoryKey = "concurrent-category-" + UUID.randomUUID();
        var categoryResponses = concurrentCreates("/api/v1/categories", owner.token(), categoryKey,
                categoryBody("Concurrent category"));
        assertEquals(categoryResponses.get(0).path("data").path("id").asText(),
                categoryResponses.get(1).path("data").path("id").asText());

        String transactionKey = "concurrent-transaction-" + UUID.randomUUID();
        var transactionResponses = concurrentCreates("/api/v1/transactions", owner.token(), transactionKey,
                transactionBody(accountId, 125));
        assertEquals(transactionResponses.get(0).path("data").path("id").asText(),
                transactionResponses.get(1).path("data").path("id").asText());
        assertEquals(1, count("accounts", owner.id()));
        assertEquals(1, count("categories", owner.id()));
        assertEquals(1, count("transactions", owner.id()));
        assertEquals(3, jdbc.queryForObject("select count(*) from sync_change_log where owner_id = ?", Integer.class, owner.id()));
        assertEquals(3, jdbc.queryForObject("select latest_revision from owner_sync_cursors where owner_id = ?", Integer.class, owner.id()));
    }

    @Test
    void failedValidationAndRollbackLeaveNoReceiptEntityOrChange() throws Exception {
        TestUser owner = register();
        String badKey = "invalid-" + UUID.randomUUID();
        create("/api/v1/accounts", owner.token(), badKey, accountBody("Invalid currency", "BAD"), 422,
                "INVALID_OPERATION");
        assertEquals(0, countReceipt(owner.id(), "account_create", badKey));

        String accountKey = "rollback-account-" + UUID.randomUUID();
        String categoryKey = "rollback-category-" + UUID.randomUUID();
        String transactionKey = "rollback-transaction-" + UUID.randomUUID();
        try {
            new TransactionTemplate(transactionManager).execute(status -> {
                var account = accounts.create(owner.id(), new CreateAccountRequest("Rollback account", "Checking",
                        null, null, 2_000L, "INR", null, 0L, null, null, null), accountKey);
                categories.create(owner.id(), new CreateCategoryRequest("Rollback category", CategoryType.EXPENSE,
                        "tag", "blue", null), categoryKey);
                transactions.create(owner.id(), new CreateTransactionRequest(TransactionType.EXPENSE, account.id(),
                        null, null, 100L, "INR", Instant.parse("2026-12-22T00:00:00Z"),
                        LocalDate.of(2026, 12, 22), "UTC", null, null, null, null, null, null), transactionKey);
                throw new IllegalStateException("force outer rollback");
            });
        } catch (IllegalStateException expected) {
            assertEquals("force outer rollback", expected.getMessage());
        }
        assertEquals(0, count("accounts", owner.id()));
        assertEquals(0, count("categories", owner.id()));
        assertEquals(0, count("transactions", owner.id()));
        assertEquals(0, jdbc.queryForObject("select count(*) from idempotency_receipts where owner_id = ?", Integer.class, owner.id()));
        assertEquals(0, jdbc.queryForObject("select count(*) from sync_change_log where owner_id = ?", Integer.class, owner.id()));
        assertEquals(0L, latestRevision(owner.id()));
    }

    private List<JsonNode> concurrentCreates(String path, String token, String key, ObjectNode body) throws Exception {
        CountDownLatch ready = new CountDownLatch(2);
        CountDownLatch start = new CountDownLatch(1);
        try (var executor = Executors.newFixedThreadPool(2)) {
            var first = executor.submit(() -> concurrentCreate(path, token, key, body, ready, start));
            var second = executor.submit(() -> concurrentCreate(path, token, key, body, ready, start));
            ready.await();
            start.countDown();
            return List.of(mapper.readTree(first.get()), mapper.readTree(second.get()));
        }
    }

    private String concurrentCreate(String path, String token, String key, ObjectNode body,
                                    CountDownLatch ready, CountDownLatch start) throws Exception {
        ready.countDown();
        start.await();
        return mockMvc.perform(post(path).header("Authorization", "Bearer " + token)
                        .header("Idempotency-Key", key).contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andReturn().getResponse().getContentAsString();
    }

    private String create(String path, String token, String key, ObjectNode body, int expectedStatus) throws Exception {
        return create(path, token, key, body, expectedStatus, null);
    }

    private String create(String path, String token, String key, ObjectNode body, int expectedStatus,
                          String expectedCode) throws Exception {
        var request = post(path).header("Authorization", "Bearer " + token)
                .contentType(MediaType.APPLICATION_JSON).content(body.toString());
        if (key != null) request.header("Idempotency-Key", key);
        var result = mockMvc.perform(request)
                .andExpect(status().is(expectedStatus));
        if (expectedCode != null) result.andExpect(jsonPath("$.code").value(expectedCode));
        return result.andReturn().getResponse().getContentAsString();
    }

    private ObjectNode accountBody(String name) { return accountBody(name, "INR"); }
    private ObjectNode accountBody(String name, String currency) {
        return mapper.createObjectNode().put("name", name).put("type", "Checking")
                .put("currencyCode", currency).put("openingBalanceMinor", 2_000);
    }
    private ObjectNode categoryBody(String name) {
        return mapper.createObjectNode().put("name", name).put("type", "expense").put("icon", "tag").put("color", "blue");
    }
    private ObjectNode transactionBody(String accountId, long amount) {
        return mapper.createObjectNode().put("type", "expense").put("sourceAccountId", accountId)
                .put("amountMinor", amount).put("currencyCode", "INR")
                .put("occurredAtUtc", "2026-12-22T00:00:00Z").put("localDate", "2026-12-22")
                .put("timezoneId", "UTC").put("description", "Keyed transaction");
    }

    private int count(String table, String ownerId) {
        if (!List.of("accounts", "categories", "transactions").contains(table)) throw new IllegalArgumentException();
        return jdbc.queryForObject("select count(*) from " + table + " where owner_id = ?", Integer.class, ownerId);
    }
    private int countChange(String ownerId, String type, String entityId) {
        return jdbc.queryForObject("select count(*) from sync_change_log where owner_id = ? and entity_type = ? and entity_id = ?",
                Integer.class, ownerId, type, entityId);
    }
    private int countReceipt(String ownerId, String operation, String key) {
        return jdbc.queryForObject("select count(*) from idempotency_receipts where owner_id = ? and operation = ? and idempotency_key = ?",
                Integer.class, ownerId, operation, key);
    }
    private long latestRevision(String ownerId) {
        return jdbc.queryForObject("select coalesce((select latest_revision from owner_sync_cursors where owner_id = ?), 0)",
                Long.class, ownerId);
    }

    private TestUser register() throws Exception {
        String email = UUID.randomUUID() + "@example.test";
        String device = "idem-device-" + UUID.randomUUID();
        ObjectNode body = mapper.createObjectNode().put("email", email).put("password", "StrongPassword#2026")
                .put("fullName", "Idempotency User");
        body.set("device", mapper.createObjectNode().put("deviceId", device).put("platform", "windows"));
        String response = mockMvc.perform(post("/api/v1/auth/register").contentType(MediaType.APPLICATION_JSON)
                        .content(body.toString())).andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        JsonNode data = mapper.readTree(response).path("data");
        return new TestUser(data.path("user").path("id").asText(), data.path("accessToken").asText());
    }

    private record TestUser(String id, String token) { }
}
