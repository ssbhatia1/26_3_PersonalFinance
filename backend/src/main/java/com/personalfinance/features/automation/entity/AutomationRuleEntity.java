package com.personalfinance.features.automation.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.PrePersist;
import jakarta.persistence.PreUpdate;
import jakarta.persistence.Table;

import java.time.Instant;

@Entity
@Table(name = "automation_rules")
public class AutomationRuleEntity {
    @Id
    @Column(name = "id", nullable = false, length = 128)
    private String id;

    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;

    @Column(name = "name", nullable = false, length = 120)
    private String name;

    @Column(name = "trigger_type", nullable = false, length = 32)
    private String triggerType;

    @Column(name = "condition_json", nullable = false, columnDefinition = "TEXT")
    private String conditionJson;

    @Column(name = "action_type", nullable = false, length = 32)
    private String actionType;

    @Column(name = "action_json", nullable = false, columnDefinition = "TEXT")
    private String actionJson;

    @Column(name = "priority", nullable = false)
    private int priority;

    @Column(name = "enabled", nullable = false)
    private boolean enabled;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;

    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;

    protected AutomationRuleEntity() { }

    public AutomationRuleEntity(
            String id,
            String ownerId,
            String name,
            String triggerType,
            String conditionJson,
            String actionType,
            String actionJson,
            int priority,
            boolean enabled) {
        this.id = id;
        this.ownerId = ownerId;
        this.name = name;
        this.triggerType = triggerType;
        this.conditionJson = conditionJson;
        this.actionType = actionType;
        this.actionJson = actionJson;
        this.priority = priority;
        this.enabled = enabled;
    }

    public void setEnabled(boolean enabled) { this.enabled = enabled; }

    @PrePersist
    void beforeInsert() {
        Instant now = Instant.now();
        if (createdAt == null) createdAt = now;
        updatedAt = now;
    }

    @PreUpdate
    void beforeUpdate() { updatedAt = Instant.now(); }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getName() { return name; }
    public String getTriggerType() { return triggerType; }
    public String getConditionJson() { return conditionJson; }
    public String getActionType() { return actionType; }
    public String getActionJson() { return actionJson; }
    public int getPriority() { return priority; }
    public boolean isEnabled() { return enabled; }
    public Instant getCreatedAt() { return createdAt; }
    public Instant getUpdatedAt() { return updatedAt; }
}
