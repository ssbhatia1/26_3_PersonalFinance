package com.personalfinance.features.automation.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.PrePersist;
import jakarta.persistence.Table;

import java.time.Instant;

@Entity
@Table(name = "automation_rule_executions")
public class AutomationRuleExecutionEntity {
    @Id
    @Column(name = "id", nullable = false, length = 128)
    private String id;

    @Column(name = "rule_id", nullable = false, length = 128, updatable = false)
    private String ruleId;

    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;

    @Column(name = "target_entity_type", nullable = false, length = 48)
    private String targetEntityType;

    @Column(name = "target_entity_id", nullable = false, length = 128)
    private String targetEntityId;

    @Column(name = "dedup_key", nullable = false, length = 200)
    private String dedupKey;

    @Column(name = "status", nullable = false, length = 24)
    private String status;

    @Column(name = "summary", nullable = false, length = 500)
    private String summary;

    @Column(name = "error_message", length = 1000)
    private String errorMessage;

    @Column(name = "executed_at", nullable = false, updatable = false)
    private Instant executedAt;

    protected AutomationRuleExecutionEntity() { }

    public AutomationRuleExecutionEntity(
            String id,
            String ruleId,
            String ownerId,
            String targetEntityType,
            String targetEntityId,
            String dedupKey,
            String status,
            String summary,
            String errorMessage) {
        this.id = id;
        this.ruleId = ruleId;
        this.ownerId = ownerId;
        this.targetEntityType = targetEntityType;
        this.targetEntityId = targetEntityId;
        this.dedupKey = dedupKey;
        this.status = status;
        this.summary = summary;
        this.errorMessage = errorMessage;
    }

    @PrePersist
    void beforeInsert() {
        if (executedAt == null) executedAt = Instant.now();
    }

    public String getId() { return id; }
    public String getRuleId() { return ruleId; }
    public String getOwnerId() { return ownerId; }
    public String getTargetEntityType() { return targetEntityType; }
    public String getTargetEntityId() { return targetEntityId; }
    public String getDedupKey() { return dedupKey; }
    public String getStatus() { return status; }
    public String getSummary() { return summary; }
    public String getErrorMessage() { return errorMessage; }
    public Instant getExecutedAt() { return executedAt; }
}
