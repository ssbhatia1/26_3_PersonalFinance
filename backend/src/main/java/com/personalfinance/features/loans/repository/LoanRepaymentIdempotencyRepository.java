package com.personalfinance.features.loans.repository;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.util.Optional;

@Repository
public class LoanRepaymentIdempotencyRepository {
    private final JdbcTemplate jdbcTemplate;

    public LoanRepaymentIdempotencyRepository(JdbcTemplate jdbcTemplate) {
        this.jdbcTemplate = jdbcTemplate;
    }

    public Optional<Receipt> find(String ownerId, String operation, String key) {
        return jdbcTemplate.query("""
                select operation, payload_sha256, response_json::text
                from idempotency_receipts where owner_id = ? and operation = ? and idempotency_key = ?
                """, rs -> rs.next()
                ? Optional.of(new Receipt(rs.getString(1), rs.getBytes(2), rs.getString(3)))
                : Optional.empty(), ownerId, operation, key);
    }

    public void save(String id, String ownerId, String key, String operation, byte[] payloadHash,
                     int responseStatus, String responseJson) {
        jdbcTemplate.update("""
                insert into idempotency_receipts
                  (id, owner_id, idempotency_key, operation, payload_sha256, response_status, response_json)
                values (?, ?, ?, ?, ?, ?, ?::jsonb)
                """, id, ownerId, key, operation, payloadHash, responseStatus, responseJson);
    }

    public record Receipt(String operation, byte[] payloadHash, String responseJson) { }
}
