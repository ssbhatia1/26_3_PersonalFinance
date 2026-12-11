package com.personalfinance.features.categories;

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
class CategoryApiIntegrationTest {
    @Container
    private static final PostgreSQLContainer<?> POSTGRES = new PostgreSQLContainer<>("postgres:16-alpine")
            .withDatabaseName("personal_finance_categories_test")
            .withUsername("categories_test")
            .withPassword("categories_test_password");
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
    void crudSupportsTypesParentsAndSoftDelete() throws Exception {
        String token = register();
        String parentId = createCategory(token, "Household", "expense", null);
        String childId = createCategory(token, "Groceries", "expense", parentId);
        createCategory(token, "Salary", "income", null);
        createCategory(token, "Transfers", "transfer", null);

        mockMvc.perform(get("/api/v1/categories").header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.length()").value(4));
        mockMvc.perform(get("/api/v1/categories/{id}", childId).header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.parentId").value(parentId));

        ObjectNode update = categoryBody("Groceries at home", "expense", null);
        mockMvc.perform(put("/api/v1/categories/{id}", childId).header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(update.toString()))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.name").value("Groceries at home"));

        mockMvc.perform(delete("/api/v1/categories/{id}", childId).header("Authorization", bearer(token)))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/v1/categories/{id}", childId).header("Authorization", bearer(token)))
                .andExpect(status().isNotFound());
        mockMvc.perform(get("/api/v1/categories").header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.length()").value(3));
        // Parent has no active children after child soft deletion and can also be soft-deleted.
        mockMvc.perform(delete("/api/v1/categories/{id}", parentId).header("Authorization", bearer(token)))
                .andExpect(status().isOk());
    }

    @Test
    void rejectsInvalidTypesDuplicatesForeignParentsAndCrossUserAccess() throws Exception {
        String tokenA = register();
        String tokenB = register();
        String categoryId = createCategory(tokenA, "Food", "expense", null);
        mockMvc.perform(post("/api/v1/categories").header("Authorization", bearer(tokenA))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(categoryBody("Wrong", "savings", null).toString()))
                .andExpect(status().isBadRequest());
        mockMvc.perform(post("/api/v1/categories").header("Authorization", bearer(tokenA))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(categoryBody("Food", "expense", null).toString()))
                .andExpect(status().isConflict());
        mockMvc.perform(post("/api/v1/categories").header("Authorization", bearer(tokenB))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(categoryBody("Child", "expense", categoryId).toString()))
                .andExpect(status().isUnprocessableEntity());
        mockMvc.perform(get("/api/v1/categories/{id}", categoryId).header("Authorization", bearer(tokenB)))
                .andExpect(status().isNotFound());
    }

    @Test
    void jwtIsRequiredAndCategoryReferencedByTransactionCannotBeDeleted() throws Exception {
        mockMvc.perform(get("/api/v1/categories")).andExpect(status().isUnauthorized());
        mockMvc.perform(get("/api/v1/categories").header("Authorization", "Bearer invalid.jwt.token"))
                .andExpect(status().isUnauthorized());

        String token = register();
        String accountId = createAccount(token);
        String categoryId = createCategory(token, "Used", "expense", null);
        // Insert a minimal valid transaction to exercise the existing restrictive FK behavior.
        String ownerId = jdbcTemplate.queryForObject(
                "select owner_id from accounts where id = ?", String.class, accountId);
        jdbcTemplate.update("""
                insert into transactions (id, owner_id, source_account_id, category_id, type, amount_minor,
                  currency_code, occurred_at_utc, local_date, timezone_id)
                values (?, ?, ?, ?, 'expense', 100, 'USD', current_timestamp, current_date, 'UTC')
                """, UUID.randomUUID().toString(), ownerId, accountId, categoryId);
        mockMvc.perform(delete("/api/v1/categories/{id}", categoryId).header("Authorization", bearer(token)))
                .andExpect(status().isConflict());
        mockMvc.perform(get("/api/v1/categories/{id}", categoryId).header("Authorization", bearer(token)))
                .andExpect(status().isOk());
    }

    private String register() throws Exception {
        String id = UUID.randomUUID().toString();
        ObjectNode body = objectMapper.createObjectNode().put("email", id + "@example.test")
                .put("password", "a-strong-password-123").put("fullName", "Category Test User");
        body.set("device", objectMapper.createObjectNode().put("deviceId", "category-device-" + id)
                .put("platform", "windows"));
        String response = mockMvc.perform(post("/api/v1/auth/register").contentType(MediaType.APPLICATION_JSON)
                        .content(body.toString())).andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        String token = objectMapper.readTree(response).path("data").path("accessToken").asText();
        assertFalse(token.isBlank());
        return token;
    }

    private String createAccount(String token) throws Exception {
        ObjectNode body = objectMapper.createObjectNode().put("name", "Main")
                .put("type", "Bank Account").put("currencyCode", "USD");
        String response = mockMvc.perform(post("/api/v1/accounts").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private String createCategory(String token, String name, String type, String parentId) throws Exception {
        ObjectNode body = categoryBody(name, type, parentId);
        String response = mockMvc.perform(post("/api/v1/categories").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private ObjectNode categoryBody(String name, String type, String parentId) {
        ObjectNode body = objectMapper.createObjectNode().put("name", name).put("type", type)
                .put("icon", "tag").put("color", "blue");
        if (parentId != null) body.put("parentId", parentId);
        return body;
    }

    private static String bearer(String token) { return "Bearer " + token; }
}
