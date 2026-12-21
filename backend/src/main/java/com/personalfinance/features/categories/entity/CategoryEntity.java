package com.personalfinance.features.categories.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.PrePersist;
import jakarta.persistence.PreUpdate;
import jakarta.persistence.Table;

import java.time.Instant;

@Entity
@Table(name = "categories")
public class CategoryEntity {
    @Id
    @Column(name = "id", nullable = false, length = 128)
    private String id;
    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;
    @Column(name = "name", nullable = false, length = 120)
    private String name;
    @Column(name = "type", nullable = false, length = 16)
    private String type;
    @Column(name = "icon", nullable = false, length = 80)
    private String icon;
    @Column(name = "color", nullable = false, length = 16)
    private String color;
    @Column(name = "parent_id", length = 128)
    private String parentId;
    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;
    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;
    @Column(name = "deleted_at")
    private Instant deletedAt;
    @Column(name = "server_revision", nullable = false, insertable = false, updatable = false)
    private long serverRevision;

    protected CategoryEntity() { }

    public CategoryEntity(String id, String ownerId, String name, CategoryType type,
                          String icon, String color, String parentId) {
        this.id = id;
        this.ownerId = ownerId;
        this.name = name;
        this.type = type.value();
        this.icon = icon;
        this.color = color;
        this.parentId = parentId;
    }

    public void update(String name, CategoryType type, String icon, String color, String parentId) {
        this.name = name;
        this.type = type.value();
        this.icon = icon;
        this.color = color;
        this.parentId = parentId;
    }

    public void softDelete(Instant at) { this.deletedAt = at; }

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
    public CategoryType getType() { return CategoryType.fromValue(type); }
    public String getIcon() { return icon; }
    public String getColor() { return color; }
    public String getParentId() { return parentId; }
    public Instant getCreatedAt() { return createdAt; }
    public Instant getUpdatedAt() { return updatedAt; }
    public Instant getDeletedAt() { return deletedAt; }
    public long getServerRevision() { return serverRevision; }
}
