package com.personalfinance.features.attachments;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.personalfinance.database.PostgresTestDatabase;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Base64;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.multipart;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@AutoConfigureMockMvc
class AttachmentApiIntegrationTest {
    private static final String TEST_JWT_SECRET = Base64.getEncoder()
            .encodeToString("integration-test-secret-key-at-least-32-bytes".getBytes());
    private static final Path STORAGE_DIRECTORY = createStorageDirectory();

    @DynamicPropertySource
    static void configureProperties(DynamicPropertyRegistry registry) {
        PostgresTestDatabase.configure(registry, "AttachmentApiIntegrationTest");
        registry.add("app.security.jwt-secret-base64", () -> TEST_JWT_SECRET);
        registry.add("app.attachments.storage-directory", STORAGE_DIRECTORY::toString);
    }

    @Autowired private MockMvc mockMvc;
    @Autowired private ObjectMapper objectMapper;
    @Autowired private JdbcTemplate jdbcTemplate;

    @AfterAll
    static void cleanStorageDirectory() throws Exception {
        if (!Files.exists(STORAGE_DIRECTORY)) return;
        try (var paths = Files.walk(STORAGE_DIRECTORY)) {
            for (Path path : paths.sorted(java.util.Comparator.reverseOrder()).toList()) {
                Files.deleteIfExists(path);
            }
        }
    }

    @Test
    void authenticatedOwnerCanUploadDownloadAndDeleteTransactionAttachment() throws Exception {
        String ownerToken = register();
        String otherToken = register();
        String accountId = createAccount(ownerToken);
        String transactionId = createTransaction(ownerToken, accountId);
        byte[] pdf = "%PDF-1.7\nreceipt".getBytes(java.nio.charset.StandardCharsets.US_ASCII);

        String upload = mockMvc.perform(multipart("/api/v1/attachments")
                        .file(new MockMultipartFile("file", "receipt.pdf", "application/pdf", pdf))
                        .param("transactionId", transactionId)
                        .header("Authorization", bearer(ownerToken)))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.data.transactionId").value(transactionId))
                .andExpect(jsonPath("$.data.contentType").value("application/pdf"))
                .andReturn().getResponse().getContentAsString();
        String attachmentId = objectMapper.readTree(upload).path("data").path("id").asText();
        String storageRef = jdbcTemplate.queryForObject(
                "select storage_ref from attachments where id = ?", String.class, attachmentId);
        Path storedFile = STORAGE_DIRECTORY.resolve(storageRef);
        org.junit.jupiter.api.Assertions.assertTrue(Files.exists(storedFile));

        mockMvc.perform(get("/api/v1/attachments").header("Authorization", bearer(ownerToken)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.length()").value(1));
        mockMvc.perform(get("/api/v1/attachments/{id}/content", attachmentId)
                        .header("Authorization", bearer(ownerToken)))
                .andExpect(status().isOk())
                .andExpect(header().string("X-Content-Type-Options", "nosniff"))
                .andExpect(header().string("Cache-Control", org.hamcrest.Matchers.containsString("no-store")))
                .andExpect(result -> assertArrayEquals(pdf, result.getResponse().getContentAsByteArray()));
        mockMvc.perform(get("/api/v1/attachments/{id}/content", attachmentId)
                        .header("Authorization", bearer(otherToken)))
                .andExpect(status().isNotFound());

        mockMvc.perform(delete("/api/v1/attachments/{id}", attachmentId)
                        .header("Authorization", bearer(ownerToken)))
                .andExpect(status().isOk());
        assertFalse(Files.exists(storedFile));
        assertEquals(0, jdbcTemplate.queryForObject(
                "select count(*) from attachments where id = ?", Integer.class, attachmentId));
    }

    @Test
    void rejectsUnauthenticatedCrossOwnerAndInvalidContentRequests() throws Exception {
        mockMvc.perform(get("/api/v1/attachments")).andExpect(status().isUnauthorized());

        String owner = register();
        String other = register();
        String accountId = createAccount(other);
        String transactionId = createTransaction(other, accountId);
        mockMvc.perform(multipart("/api/v1/attachments")
                        .file(new MockMultipartFile("file", "receipt.pdf", "application/pdf", "%PDF-1.7".getBytes()))
                        .param("transactionId", transactionId)
                        .header("Authorization", bearer(owner)))
                .andExpect(status().isNotFound());

        String ownAccount = createAccount(owner);
        String ownTransaction = createTransaction(owner, ownAccount);
        mockMvc.perform(multipart("/api/v1/attachments")
                        .file(new MockMultipartFile("file", "invoice.pdf", "application/pdf", "not a pdf".getBytes()))
                        .param("transactionId", ownTransaction)
                        .header("Authorization", bearer(owner)))
                .andExpect(status().isUnprocessableEntity());
    }

    private String register() throws Exception {
        String unique = UUID.randomUUID().toString();
        ObjectNode body = objectMapper.createObjectNode()
                .put("email", unique + "@example.test")
                .put("password", "a-strong-password-123")
                .put("fullName", "Attachment Test")
                .put("username", "att_" + unique.substring(0, 8));
        body.set("device", objectMapper.createObjectNode()
                .put("deviceId", "attachment-device-" + unique)
                .put("platform", "windows"));
        String response = mockMvc.perform(post("/api/v1/auth/register")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body.toString()))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("accessToken").asText();
    }

    private String createAccount(String token) throws Exception {
        ObjectNode body = objectMapper.createObjectNode()
                .put("name", "Attachment Account")
                .put("type", "Bank Account")
                .put("currencyCode", "USD")
                .put("openingBalanceMinor", 10_000);
        String response = mockMvc.perform(post("/api/v1/accounts")
                        .header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body.toString()))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        JsonNode result = objectMapper.readTree(response).path("data");
        return result.path("id").asText();
    }

    private String createTransaction(String token, String accountId) throws Exception {
        ObjectNode body = objectMapper.createObjectNode()
                .put("type", "expense")
                .put("sourceAccountId", accountId)
                .put("amountMinor", 100)
                .put("currencyCode", "USD")
                .put("occurredAtUtc", "2026-12-10T10:15:30Z")
                .put("localDate", "2026-12-10")
                .put("timezoneId", "UTC")
                .put("status", "completed");
        String response = mockMvc.perform(post("/api/v1/transactions")
                        .header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body.toString()))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private static String bearer(String token) {
        return "Bearer " + token;
    }

    private static Path createStorageDirectory() {
        try {
            return Files.createTempDirectory("pf-attachment-api-test-");
        } catch (Exception ex) {
            throw new IllegalStateException("Could not create attachment API test storage.", ex);
        }
    }
}
