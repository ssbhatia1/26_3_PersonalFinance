package com.personalfinance.features.support;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.personalfinance.database.PostgresTestDatabase;
import com.personalfinance.features.support.service.SupportSlaScheduler;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;

import java.time.Instant;
import java.util.Base64;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.multipart;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@AutoConfigureMockMvc
class HelpdeskApiPostgresIntegrationTest {
    private static final String TEST_JWT_SECRET = Base64.getEncoder()
            .encodeToString("integration-test-secret-key-at-least-32-bytes".getBytes());

    @DynamicPropertySource
    static void configureProperties(DynamicPropertyRegistry registry) {
        PostgresTestDatabase.configure(registry, "HelpdeskApiPostgresIntegrationTest");
        registry.add("app.security.jwt-secret-base64", () -> TEST_JWT_SECRET);
        registry.add("app.support.sla-scan-interval", () -> "PT1H");
    }

    @Autowired private MockMvc mockMvc;
    @Autowired private ObjectMapper objectMapper;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private SupportSlaScheduler slaScheduler;

    @Test
    void ticketLifecycleProtectsOwnershipAndInternalNotesAndProcessesDurableSla() throws Exception {
        TestUser customer = register();
        TestUser other = register();
        TestUser agent = register();
        TestUser admin = register();
        grant(agent.id(), admin.id(), "agent");
        grant(admin.id(), admin.id(), "admin");

        String createJson = """
                {
                  "subject":"Cannot sync budget",
                  "category":"bug_report",
                  "message":"The sync screen shows an error.",
                  "includeSanitizedDiagnostics":true,
                  "diagnostics":{
                    "schemaVersion":20,
                    "activeAccountCount":2,
                    "sqliteIntegrityResult":"ok",
                    "email":"do-not-include@example.test",
                    "passwordHash":"DO_NOT_INCLUDE_SECRET"
                  }
                }
                """;
        String created = mockMvc.perform(post("/api/v1/support/tickets")
                        .header("Authorization", bearer(customer.token()))
                        .contentType(MediaType.APPLICATION_JSON).content(createJson))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.data.ticket.status").value("open"))
                .andExpect(jsonPath("$.data.ticket.priority").value("normal"))
                .andExpect(jsonPath("$.data.diagnostics.email").doesNotExist())
                .andExpect(jsonPath("$.data.diagnostics.passwordHash").doesNotExist())
                .andReturn().getResponse().getContentAsString();
        String ticketId = objectMapper.readTree(created).path("data").path("ticket").path("id").asText();

        mockMvc.perform(get("/api/v1/support/tickets/{id}", ticketId)
                        .header("Authorization", bearer(other.token())))
                .andExpect(status().isNotFound());
        mockMvc.perform(get("/api/v1/support/agent/tickets")
                        .header("Authorization", bearer(customer.token())))
                .andExpect(status().isForbidden());
        mockMvc.perform(get("/api/v1/support/tickets")
                        .header("Authorization", bearer(customer.token()))
                        .param("page", "0").param("size", "10"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.totalElements").value(1));

        mockMvc.perform(post("/api/v1/support/agent/tickets/{id}/messages", ticketId)
                        .header("Authorization", bearer(agent.token()))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"message\":\"Internal review only\",\"visibility\":\"internal\"}"))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/v1/support/tickets/{id}", ticketId)
                        .header("Authorization", bearer(customer.token())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.messages.length()").value(1))
                .andExpect(jsonPath("$.data.messages[0].body").value("The sync screen shows an error."));

        mockMvc.perform(patch("/api/v1/support/agent/tickets/{id}", ticketId)
                        .header("Authorization", bearer(agent.token()))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"status\":\"waiting_customer\",\"assignedAgentId\":\""
                                + agent.id() + "\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.ticket.status").value("waiting_customer"));
        mockMvc.perform(post("/api/v1/support/tickets/{id}/replies", ticketId)
                        .header("Authorization", bearer(customer.token()))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"message\":\"I have added the requested detail.\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.ticket.status").value("in_progress"));

        MockMultipartFile file = new MockMultipartFile(
                "file", "support-note.txt", "text/plain", "safe attachment".getBytes());
        String attachmentResponse = mockMvc.perform(multipart(
                        "/api/v1/support/tickets/{id}/attachments", ticketId)
                        .file(file).header("Authorization", bearer(customer.token())))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        String attachmentId = objectMapper.readTree(attachmentResponse)
                .path("data").path("id").asText();
        mockMvc.perform(get("/api/v1/support/tickets/{ticket}/attachments/{attachment}",
                        ticketId, attachmentId)
                        .header("Authorization", bearer(other.token())))
                .andExpect(status().isNotFound());
        mockMvc.perform(get("/api/v1/support/tickets/{ticket}/attachments/{attachment}",
                        ticketId, attachmentId)
                        .header("Authorization", bearer(customer.token())))
                .andExpect(status().isOk());
        MockMultipartFile spoofed = new MockMultipartFile(
                "file", "not-a-pdf.pdf", "application/pdf", "plain text".getBytes());
        mockMvc.perform(multipart("/api/v1/support/tickets/{id}/attachments", ticketId)
                        .file(spoofed).header("Authorization", bearer(customer.token())))
                .andExpect(status().isUnprocessableEntity());

        jdbc.update("UPDATE support_tickets SET resolution_due_at = ? WHERE id = ?",
                java.sql.Timestamp.from(Instant.now().minusSeconds(86_400)), ticketId);
        assertThat(slaScheduler).isNotNull();
        slaScheduler.processOverdue();
        assertThat(jdbc.queryForObject("""
                SELECT count(*) FROM support_sla_breaches
                WHERE ticket_id = ? AND breach_type = 'resolution'
                """, Integer.class, ticketId)).isGreaterThan(0);
        assertThat(jdbc.queryForObject(
                "SELECT escalation_level FROM support_tickets WHERE id = ?", Integer.class, ticketId))
                .isEqualTo(1);

        mockMvc.perform(get("/api/v1/support/agent/sla/report")
                        .header("Authorization", bearer(agent.token())))
                .andExpect(status().isForbidden());
        mockMvc.perform(get("/api/v1/support/agent/sla/report")
                        .header("Authorization", bearer(admin.token())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.resolutionBreaches").isNumber());
        mockMvc.perform(get("/api/v1/support/notifications/provider-status")
                        .header("Authorization", bearer(customer.token())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.status").value("unconfigured"));
    }

    @Test
    void slaPolicyAndTicketOperationsRequireAuthenticatedAuthorizedRoles() throws Exception {
        mockMvc.perform(get("/api/v1/support/agent/sla/policies"))
                .andExpect(status().isUnauthorized());
        TestUser customer = register();
        TestUser admin = register();
        grant(admin.id(), admin.id(), "admin");
        mockMvc.perform(put("/api/v1/support/agent/agents/{userId}", customer.id())
                        .header("Authorization", bearer(customer.token()))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"userId\":\"" + customer.id() + "\",\"role\":\"agent\",\"active\":true}"))
                .andExpect(status().isForbidden());

        mockMvc.perform(put("/api/v1/support/agent/categories/data_request")
                        .header("Authorization", bearer(admin.token()))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"key\":\"data_request\",\"label\":\"Data request\",\"active\":true}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.label").value("Data request"));
        mockMvc.perform(get("/api/v1/support/categories")
                        .header("Authorization", bearer(customer.token())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data[?(@.key == 'data_request')]").exists());
        mockMvc.perform(put("/api/v1/support/agent/sla/holidays/2027-01-01")
                        .header("Authorization", bearer(admin.token()))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"date\":\"2027-01-01\",\"name\":\"New Year\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.name").value("New Year"));
        mockMvc.perform(delete("/api/v1/support/agent/sla/holidays/2027-01-01")
                        .header("Authorization", bearer(admin.token())))
                .andExpect(status().isOk());

        mockMvc.perform(get("/api/v1/support/agent/sla/policies")
                        .header("Authorization", bearer(customer.token())))
                .andExpect(status().isForbidden());
        mockMvc.perform(put("/api/v1/support/agent/sla/policies/urgent")
                        .header("Authorization", bearer(admin.token()))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "firstResponseMinutes":45,
                                  "resolutionMinutes":180,
                                  "timezoneId":"UTC",
                                  "businessStart":"09:00:00",
                                  "businessEnd":"17:00:00",
                                  "businessDaysMask":62,
                                  "escalationAfterMinutes":30
                                }
                                """))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.firstResponseMinutes").value(45));
    }

    private void grant(String userId, String grantorId, String role) {
        jdbc.update("""
                INSERT INTO support_agents (user_id, role, active, granted_by_user_id)
                VALUES (?, ?, TRUE, ?)
                """, userId, role, grantorId);
    }

    private TestUser register() throws Exception {
        String unique = UUID.randomUUID().toString();
        ObjectNode body = objectMapper.createObjectNode()
                .put("email", unique + "@example.test")
                .put("password", "a-strong-password-123")
                .put("fullName", "Helpdesk Integration User");
        body.set("device", objectMapper.createObjectNode()
                .put("deviceId", "helpdesk-device-" + unique).put("platform", "windows"));
        String response = mockMvc.perform(post("/api/v1/auth/register")
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        JsonNode node = objectMapper.readTree(response).path("data");
        String token = node.path("accessToken").asText();
        String[] parts = token.split("\\.");
        JsonNode claims = objectMapper.readTree(Base64.getUrlDecoder().decode(parts[1]));
        return new TestUser(token, claims.path("sub").asText());
    }

    private static String bearer(String token) {
        return "Bearer " + token;
    }

    private record TestUser(String token, String id) { }
}
