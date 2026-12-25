package com.personalfinance.features.authentication;

import com.personalfinance.database.PostgresTestDatabase;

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

import java.util.Base64;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

@SpringBootTest
@AutoConfigureMockMvc
class AuthenticationApiIntegrationTest {
private static final String TEST_JWT_SECRET = Base64.getEncoder()
            .encodeToString("integration-test-secret-key-at-least-32-bytes".getBytes());

        @DynamicPropertySource
    static void configureProperties(DynamicPropertyRegistry registry) {
        PostgresTestDatabase.configure(registry, "AuthenticationApiIntegrationTest");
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

    @Test
    void registrationRejectsDuplicateUsernameCaseInsensitively() throws Exception {
        String suffix = java.util.UUID.randomUUID().toString().replace("-", "");
        String username = "unique_" + suffix.substring(0, 8);
        registerForProfileTest("username-first-" + suffix + "@example.test", username,
                "username-device-a-" + suffix);
        String body = objectMapper.createObjectNode()
                .put("email", "username-second-" + suffix + "@example.test")
                .put("username", username.toUpperCase(java.util.Locale.ROOT))
                .put("password", "profile-password-123")
                .put("fullName", "Second Username Test")
                .set("device", objectMapper.createObjectNode()
                        .put("deviceId", "username-device-b-" + suffix)
                        .put("platform", "windows")).toString();

        mockMvc.perform(post("/api/v1/auth/register")
                        .contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.code").value("CONFLICT"));
    }

    @Test
    void profileUpdateSupportsPartialFieldsAndPasswordChangeRevokesRefreshTokens() throws Exception {
        String email = "profile-" + java.util.UUID.randomUUID() + "@example.test";
        String username = "profile_" + java.util.UUID.randomUUID().toString().substring(0, 8);
        String originalPassword = "original-profile-password-123";
        String registration = mockMvc.perform(post("/api/v1/auth/register")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.createObjectNode().put("email", email)
                                .put("username", username).put("password", originalPassword)
                                .put("fullName", "Profile User")
                                .set("device", objectMapper.createObjectNode()
                                        .put("deviceId", "profile-device-" + java.util.UUID.randomUUID())
                                        .put("platform", "windows")).toString()))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        JsonNode auth = objectMapper.readTree(registration).path("data");
        String accessToken = auth.path("accessToken").asText();
        String refreshToken = auth.path("refreshToken").asText();
        String bearer = "Bearer " + accessToken;

        mockMvc.perform(get("/api/v1/users/me").header("Authorization", bearer))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.username").value(username));
        mockMvc.perform(put("/api/v1/users/me").header("Authorization", bearer)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"fullName\":\"Updated Profile\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.fullName").value("Updated Profile"))
                .andExpect(jsonPath("$.data.email").value(email));

        String changedEmail = "changed-" + java.util.UUID.randomUUID() + "@example.test";
        String changedUsername = "changed_" + java.util.UUID.randomUUID().toString().substring(0, 8);
        mockMvc.perform(put("/api/v1/users/me").header("Authorization", bearer)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.createObjectNode().put("email", changedEmail)
                                .put("username", changedUsername).toString()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.email").value(changedEmail))
                .andExpect(jsonPath("$.data.username").value(changedUsername));

        mockMvc.perform(post("/api/v1/users/me/password").header("Authorization", bearer)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"currentPassword\":\"wrong-current-password\",\"newPassword\":\"new-profile-password-456\",\"confirmPassword\":\"new-profile-password-456\"}"))
                .andExpect(status().isUnprocessableEntity());
        mockMvc.perform(post("/api/v1/users/me/password").header("Authorization", bearer)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.createObjectNode().put("currentPassword", originalPassword)
                                .put("newPassword", "new-profile-password-456")
                                .put("confirmPassword", "different-profile-password-789").toString()))
                .andExpect(status().isUnprocessableEntity());
        String nextPassword = "new-profile-password-456";
        mockMvc.perform(post("/api/v1/users/me/password").header("Authorization", bearer)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.createObjectNode().put("currentPassword", originalPassword)
                                .put("newPassword", nextPassword).put("confirmPassword", nextPassword).toString()))
                .andExpect(status().isOk());
        mockMvc.perform(post("/api/v1/auth/refresh").contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.createObjectNode().put("refreshToken", refreshToken).toString()))
                .andExpect(status().isUnauthorized());
        mockMvc.perform(post("/api/v1/auth/login").contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.createObjectNode().put("email", changedEmail)
                                .put("password", nextPassword).set("device", objectMapper.createObjectNode()
                                        .put("deviceId", "profile-device-" + java.util.UUID.randomUUID())
                                        .put("platform", "windows")).toString()))
                .andExpect(status().isOk());
    }

    @Test
    void profileEmailAndUsernameConflictsReturnConflictWithoutChangingTheProfile() throws Exception {
        String suffix = java.util.UUID.randomUUID().toString().replace("-", "");
        String firstEmail = "first-" + suffix + "@example.test";
        String firstUsername = "first_" + suffix.substring(0, 8);
        String secondEmail = "second-" + suffix + "@example.test";
        String secondUsername = "second_" + suffix.substring(0, 8);
        String firstToken = registerForProfileTest(firstEmail, firstUsername, "profile-device-a-" + suffix);
        registerForProfileTest(secondEmail, secondUsername, "profile-device-b-" + suffix);

        mockMvc.perform(put("/api/v1/users/me").header("Authorization", "Bearer " + firstToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.createObjectNode().put("email", secondEmail).toString()))
                .andExpect(status().isConflict());
        mockMvc.perform(put("/api/v1/users/me").header("Authorization", "Bearer " + firstToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.createObjectNode().put("username", secondUsername).toString()))
                .andExpect(status().isConflict());
        mockMvc.perform(get("/api/v1/users/me").header("Authorization", "Bearer " + firstToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.email").value(firstEmail))
                .andExpect(jsonPath("$.data.username").value(firstUsername));
    }

    private String registerForProfileTest(String email, String username, String deviceId) throws Exception {
        String body = objectMapper.createObjectNode().put("email", email)
                .put("username", username).put("password", "profile-password-123")
                .put("fullName", "Profile Test")
                .set("device", objectMapper.createObjectNode().put("deviceId", deviceId)
                        .put("platform", "windows")).toString();
        String response = mockMvc.perform(post("/api/v1/auth/register")
                        .contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("accessToken").asText();
    }
}
