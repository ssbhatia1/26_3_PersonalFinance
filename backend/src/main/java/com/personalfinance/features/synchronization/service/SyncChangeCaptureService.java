package com.personalfinance.features.synchronization.service;

import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.persistence.EntityManager;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;

/** Publishes supported entity mutations in the transaction that changed the entity. */
@Service
public class SyncChangeCaptureService {
    private final JdbcTemplate jdbc;
    private final EntityManager entityManager;
    private final ObjectMapper mapper;

    public SyncChangeCaptureService(JdbcTemplate jdbc, EntityManager entityManager, ObjectMapper mapper) {
        this.jdbc = jdbc;
        this.entityManager = entityManager;
        this.mapper = mapper;
    }

    public long upsert(String ownerId, String entityType, String entityId, Object payload) {
        return capture(ownerId, entityType, entityId, "upsert", payload);
    }

    public long tombstone(String ownerId, String entityType, String entityId) {
        return capture(ownerId, entityType, entityId, "tombstone", null);
    }

    private long capture(String ownerId, String entityType, String entityId, String operation, Object payload) {
        String table = table(entityType);
        entityManager.flush();
        long revision = jdbc.queryForObject("""
                insert into owner_sync_cursors(owner_id, latest_revision) values (?, 1)
                on conflict (owner_id) do update set latest_revision = owner_sync_cursors.latest_revision + 1
                returning latest_revision
                """, Long.class, ownerId);
        int updated = jdbc.update("update " + table + " set server_revision = ? where owner_id = ? and id = ?",
                revision, ownerId, entityId);
        if (updated != 1) {
            throw new IllegalStateException("Changed sync entity was not found for its owner");
        }
        String payloadJson = null;
        if (payload != null) {
            try {
                payloadJson = mapper.writeValueAsString(payload);
            } catch (Exception ex) {
                throw new IllegalStateException("Could not serialize sync change payload", ex);
            }
        }
        final String serializedPayload = payloadJson;
        jdbc.update(connection -> {
            var statement = connection.prepareStatement("""
                    insert into sync_change_log(owner_id, server_revision, entity_type, entity_id,
                                                operation, payload_version, payload_json)
                    values (?, ?, ?, ?, ?, 1, cast(? as jsonb))
                    """);
            statement.setString(1, ownerId);
            statement.setLong(2, revision);
            statement.setString(3, entityType);
            statement.setString(4, entityId);
            statement.setString(5, operation);
            statement.setString(6, serializedPayload);
            return statement;
        });
        return revision;
    }

    private static String table(String entityType) {
        return switch (entityType) {
            case "account" -> "accounts";
            case "category" -> "categories";
            case "transaction" -> "transactions";
            case "budget" -> "budgets";
            case "loan" -> "loans";
            case "loan_repayment" -> "loan_repayments";
            case "recurring_transaction" -> "recurring_transactions";
            case "financial_goal" -> "financial_goals";
            case "investment" -> "investments";
            default -> throw new IllegalArgumentException("Unsupported sync entity type");
        };
    }
}
