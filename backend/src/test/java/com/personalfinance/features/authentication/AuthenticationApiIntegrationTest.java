package com.personalfinance.features.authentication;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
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

import java.util.Base64;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@Testcontainers(disabledWithoutDocker = true)
@SpringBootTest
@AutoConfigureMockMvc
class AuthenticationApiIntegrationTest {
    @Container
    private static final PostgreSQLContainer<?> POSTGRES =
            new PostgreSQLContainer<>("postgres:16-alpine")
                    .withDatabaseName("personal_finance_api_test")
                    .withUsername("api_test")
                    .withPassword("api_test_password");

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
    void registrationLoginRefreshRotationAndProtectedProfileWork() throws Exception {
        String registerBody = """
                {
                  "email": "finance.user@example.test",
                  "password": "a-strong-password-123",
                  "fullName": "Finance User",
                  "device": {
                    "deviceId": "integration-device",
                    "platform": "windows",
                    "displayName": "Integration test"
                  }
                }
                """;
        String registration = mockMvc.perform(post("/api/v1/auth/register")
                        .contentType(MediaType.APPLICATION_JSON).content(registerBody))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.success").value(true))
                .andReturn().getResponse().getContentAsString();
        JsonNode registered = objectMapper.readTree(registration).path("data");
        String accessToken = registered.path("accessToken").asText();
        String firstRefreshToken = registered.path("refreshToken").asText();
        org.junit.jupiter.api.Assertions.assertFalse(accessToken.isBlank());
        org.junit.jupiter.api.Assertions.assertFalse(firstRefreshToken.isBlank());

        mockMvc.perform(get("/api/v1/users/me"))
                .andExpect(status().isUnauthorized());
        mockMvc.perform(get("/api/v1/users/me")
                        .header("Authorization", "Bearer " + accessToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.email").value("finance.user@example.test"));
        mockMvc.perform(get("/api/v1/audit")
                        .header("Authorization", "Bearer " + accessToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data[0].action").value("register"));

        String loginBody = """
                {
                  "email": "FINANCE.USER@example.test",
                  "password": "a-strong-password-123",
                  "device": {
                    "deviceId": "integration-device",
                    "platform": "windows",
                    "displayName": "Integration test"
                  }
                }
                """;
        mockMvc.perform(post("/api/v1/auth/login")
                        .contentType(MediaType.APPLICATION_JSON).content(loginBody))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.accessToken").isNotEmpty());

        String rotation = mockMvc.perform(post("/api/v1/auth/refresh")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.createObjectNode().put("refreshToken", firstRefreshToken).toString()))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        String secondRefreshToken = objectMapper.readTree(rotation).path("data").path("refreshToken").asText();
        org.junit.jupiter.api.Assertions.assertNotEquals(firstRefreshToken, secondRefreshToken);

        mockMvc.perform(post("/api/v1/auth/refresh")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.createObjectNode().put("refreshToken", firstRefreshToken).toString()))
                .andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.code").value("REFRESH_TOKEN_REUSE"));
        mockMvc.perform(post("/api/v1/auth/refresh")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.createObjectNode().put("refreshToken", secondRefreshToken).toString()))
                .andExpect(status().isUnauthorized());
    }

    @Test
    void registrationRejectsWeakPasswords() throws Exception {
        String weakPassword = """
                {
                  "email": "duplicate@example.test",
                  "password": "short",
                  "fullName": "Test",
                  "device": {"deviceId":"weak-device","platform":"windows"}
                }
                """;
        mockMvc.perform(post("/api/v1/auth/register")
                        .contentType(MediaType.APPLICATION_JSON).content(weakPassword))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("VALIDATION_ERROR"));
    }

    @Test
    void registrationRejectsDuplicateEmail() throws Exception {
        String requestBody = """
                {
                  "email": "duplicate@example.test",
                  "password": "a-strong-password-123",
                  "fullName": "Test",
                  "device": {"deviceId":"duplicate-device","platform":"windows"}
                }
                """;
        mockMvc.perform(post("/api/v1/auth/register")
                        .contentType(MediaType.APPLICATION_JSON).content(requestBody))
                .andExpect(status().isCreated());
        mockMvc.perform(post("/api/v1/auth/register")
                        .contentType(MediaType.APPLICATION_JSON).content(requestBody))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.code").value("CONFLICT"));
    }
}
