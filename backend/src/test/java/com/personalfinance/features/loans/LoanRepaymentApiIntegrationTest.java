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

import java.util.Base64;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@Testcontainers(disabledWithoutDocker = true)
@SpringBootTest
@AutoConfigureMockMvc
class LoanRepaymentApiIntegrationTest {
    @Container
    private static final PostgreSQLContainer<?> POSTGRES = new PostgreSQLContainer<>("postgres:16-alpine")
            .withDatabaseName("personal_finance_repayments_test")
            .withUsername("repayments_test")
            .withPassword("repayments_test_password");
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
    void createUpdateListSummaryAndReverseKeepTransactionsAndBalancesConsistent() throws Exception {
        String token = register();
        String account = createAccount(token);
        String loan = createLoan(token, account, "borrowed", 50_000);
        String idempotencyKey = UUID.randomUUID().toString();
        String repayment = createRepayment(token, loan, account, 10_000, 5_000, idempotencyKey);
        assertEquals(-15_000L, balance(account));
        assertEquals(40_000L, outstanding(loan));
        mockMvc.perform(post("/api/v1/loans/{loanId}/repayments", loan)
                        .header("Authorization", bearer(token)).header("X-Idempotency-Key", idempotencyKey)
                        .contentType(MediaType.APPLICATION_JSON).content(repaymentBody(account, 10_000, 5_000).toString()))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.data.id").value(repayment));
        assertEquals(-15_000L, balance(account));
        assertEquals(1, jdbcTemplate.queryForObject("select count(*) from loan_repayments where loan_id = ?",
                Integer.class, loan));
        mockMvc.perform(post("/api/v1/loans/{loanId}/repayments", loan)
                        .header("Authorization", bearer(token)).header("X-Idempotency-Key", idempotencyKey)
                        .contentType(MediaType.APPLICATION_JSON).content(repaymentBody(account, 9_000, 5_000).toString()))
                .andExpect(status().isConflict());
        assertEquals(-15_000L, balance(account));

        mockMvc.perform(get("/api/v1/loans/{loanId}/repayments", loan).header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.length()").value(1))
                .andExpect(jsonPath("$.data[0].paymentMinor").value(15_000));
        mockMvc.perform(get("/api/v1/loans/{loanId}/repayments/{repaymentId}", loan, repayment)
                        .header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.status").value("completed"));

        ObjectNode update = repaymentBody(account, 5_000, 2_000).put("paymentDate", "2026-04-01");
        mockMvc.perform(put("/api/v1/loans/{loanId}/repayments/{repaymentId}", loan, repayment)
                        .header("Authorization", bearer(token)).contentType(MediaType.APPLICATION_JSON)
                        .content(update.toString()))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.paymentMinor").value(7_000));
        assertEquals(-7_000L, balance(account));
        assertEquals(45_000L, outstanding(loan));

        mockMvc.perform(get("/api/v1/loans/{loanId}/repayments/summary", loan)
                        .header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.totalPaymentMinor").value(7_000))
                .andExpect(jsonPath("$.data.totalPrincipalRepaidMinor").value(5_000))
                .andExpect(jsonPath("$.data.totalInterestPaidMinor").value(2_000));

        mockMvc.perform(delete("/api/v1/loans/{loanId}/repayments/{repaymentId}", loan, repayment)
                        .header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.status").value("reversed"));
        assertEquals(0L, balance(account));
        assertEquals(50_000L, outstanding(loan));
        assertEquals(1, jdbcTemplate.queryForObject("select count(*) from loan_repayments where id = ?", Integer.class,
                repayment));
        mockMvc.perform(get("/api/v1/loans/{loanId}/repayments/summary", loan)
                        .header("Authorization", bearer(token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.data.totalPaymentMinor").value(0))
                .andExpect(jsonPath("$.data.repaymentCount").value(0));
        mockMvc.perform(delete("/api/v1/loans/{loanId}/repayments/{repaymentId}", loan, repayment)
                        .header("Authorization", bearer(token)))
                .andExpect(status().isConflict());
    }

    @Test
    void enforcesAuthenticationOwnershipCurrencyAndOutstandingPrincipal() throws Exception {
        mockMvc.perform(get("/api/v1/loans/any/repayments")).andExpect(status().isUnauthorized());
        mockMvc.perform(get("/api/v1/loans/any/repayments")
                .header("Authorization", "Bearer invalid.jwt.token")).andExpect(status().isUnauthorized());
        String owner = register();
        String other = register();
        String account = createAccount(owner);
        String foreignAccount = createAccount(other);
        String loan = createLoan(owner, account, "lent", 10_000);
        mockMvc.perform(post("/api/v1/loans/{loanId}/repayments", loan).header("Authorization", bearer(owner))
                        .header("X-Idempotency-Key", UUID.randomUUID().toString())
                        .contentType(MediaType.APPLICATION_JSON).content(repaymentBody(account, 10_001, 0).toString()))
                .andExpect(status().isConflict());
        mockMvc.perform(post("/api/v1/loans/{loanId}/repayments", loan).header("Authorization", bearer(owner))
                        .header("X-Idempotency-Key", UUID.randomUUID().toString())
                        .contentType(MediaType.APPLICATION_JSON).content(repaymentBody(foreignAccount, 1_000, 500).toString()))
                .andExpect(status().isNotFound());
        String repayment = createRepayment(owner, loan, account, 5_000, 1_000);
        mockMvc.perform(get("/api/v1/loans/{loanId}/repayments/{repaymentId}", loan, repayment)
                        .header("Authorization", bearer(other))).andExpect(status().isNotFound());
        mockMvc.perform(delete("/api/v1/loans/{loanId}/repayments/{repaymentId}", loan, repayment)
                        .header("Authorization", bearer(other))).andExpect(status().isNotFound());
        assertFalse(Boolean.TRUE.equals(jdbcTemplate.queryForObject(
                "select exists(select 1 from loan_repayments where owner_id is null)", Boolean.class)));
    }

    private String register() throws Exception {
        String unique = UUID.randomUUID().toString();
        ObjectNode body = objectMapper.createObjectNode().put("email", unique + "@example.test")
                .put("password", "a-strong-password-123").put("fullName", "Repayment User");
        body.set("device", objectMapper.createObjectNode().put("deviceId", "repayment-device-" + unique)
                .put("platform", "windows"));
        String response = mockMvc.perform(post("/api/v1/auth/register").contentType(MediaType.APPLICATION_JSON)
                        .content(body.toString())).andExpect(status().isCreated()).andReturn().getResponse()
                .getContentAsString();
        String token = objectMapper.readTree(response).path("data").path("accessToken").asText();
        assertFalse(token.isBlank());
        return token;
    }

    private String createAccount(String token) throws Exception {
        ObjectNode body = objectMapper.createObjectNode().put("name", "Payment account").put("type", "Bank Account")
                .put("currencyCode", "USD");
        String response = mockMvc.perform(post("/api/v1/accounts").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private String createLoan(String token, String account, String type, long principal) throws Exception {
        ObjectNode body = objectMapper.createObjectNode().put("accountId", account)
                .put("borrowerLenderName", "Counterparty").put("loanType", type).put("principalMinor", principal)
                .put("interestRate", 0).put("flexibleInterest", false).put("termMonths", 12)
                .put("emiAmountMinor", 0).put("startDate", "2026-01-01").put("status", "active");
        String response = mockMvc.perform(post("/api/v1/loans").header("Authorization", bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content(body.toString()))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        JsonNode data = objectMapper.readTree(response).path("data");
        return data.path("id").asText();
    }

    private String createRepayment(String token, String loan, String account, long principal, long interest)
            throws Exception {
        return createRepayment(token, loan, account, principal, interest, UUID.randomUUID().toString());
    }

    private String createRepayment(String token, String loan, String account, long principal, long interest,
                                   String idempotencyKey) throws Exception {
        String response = mockMvc.perform(post("/api/v1/loans/{loanId}/repayments", loan)
                        .header("Authorization", bearer(token)).header("X-Idempotency-Key", idempotencyKey)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(repaymentBody(account, principal, interest).toString()))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.data.paymentMinor").value(principal + interest))
                .andReturn().getResponse().getContentAsString();
        return objectMapper.readTree(response).path("data").path("id").asText();
    }

    private ObjectNode repaymentBody(String account, long principal, long interest) {
        return objectMapper.createObjectNode().put("accountId", account).put("principalMinor", principal)
                .put("interestMinor", interest).put("paymentDate", "2026-03-01").put("notes", "repayment");
    }

    private long balance(String account) {
        return jdbcTemplate.queryForObject("select current_balance_minor from accounts where id = ?", Long.class, account);
    }

    private long outstanding(String loan) {
        return jdbcTemplate.queryForObject("select outstanding_minor from loans where id = ?", Long.class, loan);
    }

    private static String bearer(String token) { return "Bearer " + token; }
}
