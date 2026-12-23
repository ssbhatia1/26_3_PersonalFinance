package com.personalfinance.common.idempotency;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.util.Optional;
import java.util.UUID;

@Repository
public class IdempotencyReceiptRepository {
    private final JdbcTemplate jdbc;

    public IdempotencyReceiptRepository(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public void lock(String ownerId, String operation, String key) {
        jdbc.query("select pg_advisory_xact_lock(hashtextextended(?, 0))",
                ps -> ps.setString(1, ownerId + ":" + operation + ":" + key), rs -> {
                    while (rs.next()) { /* consume advisory-lock result */ }
                    return null;
                });
    }

    public Optional<Receipt> find(String ownerId, String operation, String key) {
        return jdbc.query("""
                select payload_sha256, response_status, response_json::text
                from idempotency_receipts
                where owner_id = ? and operation = ? and idempotency_key = ?
                """, rs -> rs.next()
                ? Optional.of(new Receipt(rs.getBytes(1), rs.getInt(2), rs.getString(3)))
                : Optional.empty(), ownerId, operation, key);
    }

    public void save(String ownerId, String operation, String key, byte[] requestHash,
                     int status, String responseJson) {
        jdbc.update("""
                insert into idempotency_receipts
                  (id, owner_id, idempotency_key, operation, payload_sha256, response_status, response_json)
                values (?, ?, ?, ?, ?, ?, cast(? as jsonb))
                """, UUID.randomUUID().toString(), ownerId, key, operation, requestHash, status, responseJson);
    }

    public record Receipt(byte[] requestHash, int status, String responseJson) { }
}
