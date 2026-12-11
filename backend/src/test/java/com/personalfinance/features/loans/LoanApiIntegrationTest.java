package com.personalfinance.features.loans;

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

import java.math.BigDecimal;
import java.time.LocalDate;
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
class LoanApiIntegrationTest {
    @Container
    private static final PostgreSQLContainer<?> POSTGRES = new PostgreSQLContainer<>("postgres:16-alpine")
            .withDatabaseName("personal_finance_loans_test")
            .withUsername("loans_test")
            .withPassword("loans_test_password");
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
    void createListGetUpdateAndSummarizeLoanAndRepayments() throws Exception {
        String token = register();
        String account = createAccount(token);
        String id = createLoan(token, loanBody(account, "borrowed", 50_000));
        mockMvc.perform(get("/api/v1/loans").header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.length()").value(1));
        mockMvc.perform(get("/api/v1/loans/{id}", id).header("Authorization", bearer(token)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.principalMinor").value(50_000))
                .andExpect(jsonPath("$.data.outstandingMinor").value(50_000))
                .andExpect(jsonPath("$.data.currencyCode").value("USD"))
                .andExpect(jsonPath("$.data.maturityDate").value("2028-01-31"));

        ObjectNode update = objectMapper.createObjectNode().put("borrowerLenderName", "Updated lender")
                .put("loanType", "lent").put("interestRate", new BigDecimal("9.250000"))
                .put("flexibleInterest", true).put("termMonths", 30).put("emiAmountMinor", 3_000)
                .put("startDate", "2026-02-01").put("status", "active");
        mockMvc.perform(put("/api/v1/loans/{id}", id).header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(update.toString()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.principalMinor").value(50_000))
                .andExpect(jsonPath("$.data.outstandingMinor").value(50_000))
                .andExpect(jsonPath("$.data.loanType").value("lent"));

        jdbcTemplate.update("""
                insert into loan_repayments (id, owner_id, loan_id, account_id, payment_minor,
                  principal_minor, interest_minor, currency_code, payment_date, notes)
                values (?, (select owner_id from loans where id = ?), ?, ?, 12500, 10000, 2500,
                  'USD', current_date, 'integration test')
                """, UUID.randomUUID().toString(), id, id, account);
        mockMvc.perform(get("/api/v1/loans/{id}/summary", id).header("Authorization", bearer(token)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.totalRepaidMinor").value(12_500))
                .andExpect(jsonPath("$.data.principalRepaidMinor").value(10_000))
                .andExpect(jsonPath("$.data.interestPaidMinor").value(2_500))
                .andExpect(jsonPath("$.data.outstandingPrincipalMinor").value(50_000));
        mockMvc.perform(delete("/api/v1/loans/{id}", id).header("Authorization", bearer(token)))
                .andExpect(status().isConflict());
    }

    @Test
    void validatesPrincipalRateDatesAndAccountOwnership() throws Exception {
        String token = register();
        String otherToken = register();
        String account = createAccount(token);
        String foreignAccount = createAccount(otherToken);
        ObjectNode invalidPrincipal = loanBody(account, "borrowed", 0);
        mockMvc.perform(post("/api/v1/loans").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(invalidPrincipal.toString()))
                .andExpect(status().isBadRequest());
        ObjectNode negativeRate = loanBody(account, "borrowed", 10_000).put("interestRate", -1);
        mockMvc.perform(post("/api/v1/loans").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(negativeRate.toString()))
                .andExpect(status().isBadRequest());
        ObjectNode overflowRate = loanBody(account, "borrowed", 10_000).put("interestRate", 1_000);
        mockMvc.perform(post("/api/v1/loans").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(overflowRate.toString()))
                .andExpect(status().isBadRequest());
        ObjectNode invalidDates = loanBody(account, "borrowed", 10_000).put("startDate", "9999-12-31")
                .put("termMonths", Integer.MAX_VALUE);
        mockMvc.perform(post("/api/v1/loans").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(invalidDates.toString()))
                .andExpect(status().isUnprocessableEntity());
        mockMvc.perform(post("/api/v1/loans").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(loanBody(foreignAccount, "lent", 10_000).toString()))
                .andExpect(status().isNotFound());
        assertFalse(jdbcTemplate.queryForObject("select exists(select 1 from loans where owner_id is null)", Boolean.class));
    }

    @Test
    void jwtIsRequiredCrossUserAccessRejectedAndUnreferencedLoanSoftDeletes() throws Exception {
        mockMvc.perform(get("/api/v1/loans")).andExpect(status().isUnauthorized());
        mockMvc.perform(get("/api/v1/loans").header("Authorization", "Bearer invalid.jwt.token"))
                .andExpect(status().isUnauthorized());
        String owner = register();
        String other = register();
        String account = createAccount(owner);
        String id = createLoan(owner, loanBody(account, "lent", 30_000));
        mockMvc.perform(get("/api/v1/loans/{id}", id).header("Authorization", bearer(other)))
                .andExpect(status().isNotFound());
        mockMvc.perform(delete("/api/v1/loans/{id}", id).header("Authorization", bearer(other)))
                .andExpect(status().isNotFound());
        mockMvc.perform(delete("/api/v1/loans/{id}", id).header("Authorization", bearer(owner)))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/v1/loans/{id}", id).header("Authorization", bearer(owner)))
                .andExpect(status().isNotFound());
        assertFalse(Boolean.TRUE.equals(jdbcTemplate.queryForObject(
                "select deleted_at is null from loans where id = ?", Boolean.class, id)));
    }

    private String register() throws Exception {
        String unique = UUID.randomUUID().toString();
        ObjectNode body = objectMapper.createObjectNode().put("email", unique + "@example.test")
                .put("password", "a-strong-password-123").put("fullName", "Loan Test User");
        body.set("device", objectMapper.createObjectNode().put("deviceId", "loan-device-" + unique)
                .put("platform", "windows"));
        String response = mockMvc.perform(post("/api/v1/auth/register").contentType(MediaType.APPLICATION_JSON)
                        .content(body.toString())).andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        String token = objectMapper.readTree(response).path("data").path("accessToken").asText();
        assertFalse(token.isBlank());
        return token;
    }

    private String createAccount(String token) throws Exception {
        ObjectNode body = objectMapper.createObjectNode().put("name", "Loan account")
                .put("type", "Bank Account").put("currencyCode", "USD");
        String response = mockMvc.perform(post("/api/v1/accounts").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private String createLoan(String token, ObjectNode body) throws Exception {
        String response = mockMvc.perform(post("/api/v1/loans").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        JsonNode data = objectMapper.readTree(response).path("data");
        return data.path("id").asText();
    }

    private ObjectNode loanBody(String accountId, String type, long principal) {
        return objectMapper.createObjectNode().put("accountId", accountId).put("borrowerLenderName", "Counterparty")
                .put("loanType", type).put("principalMinor", principal).put("interestRate", new BigDecimal("8.500000"))
                .put("flexibleInterest", false).put("termMonths", 24).put("emiAmountMinor", 2_500)
                .put("startDate", "2026-01-31").put("status", "active");
    }

    private static String bearer(String token) { return "Bearer " + token; }
}
