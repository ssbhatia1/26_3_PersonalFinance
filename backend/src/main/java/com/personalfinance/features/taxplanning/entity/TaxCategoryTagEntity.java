package com.personalfinance.features.taxplanning.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.PrePersist;
import jakarta.persistence.PreUpdate;
import jakarta.persistence.Table;

import java.time.Instant;

@Entity
@Table(name = "tax_category_tags")
public class TaxCategoryTagEntity {
    @Id
    @Column(name = "id", nullable = false, length = 128)
    private String id;

    @Column(name = "owner_id", nullable = false, length = 128, updatable = false)
    private String ownerId;

    @Column(name = "category_id", nullable = false, length = 128, updatable = false)
    private String categoryId;

    @Column(name = "tax_classification", nullable = false, length = 32)
    private String taxClassification;

    @Column(name = "section_label", length = 80)
    private String sectionLabel;

    @Column(name = "notes", length = 500)
    private String notes;

    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;

    protected TaxCategoryTagEntity() { }

    public TaxCategoryTagEntity(
            String id,
            String ownerId,
            String categoryId,
            String taxClassification,
            String sectionLabel,
            String notes) {
        this.id = id;
        this.ownerId = ownerId;
        this.categoryId = categoryId;
        this.taxClassification = taxClassification;
        this.sectionLabel = sectionLabel;
        this.notes = notes;
    }

    public void update(String taxClassification, String sectionLabel, String notes) {
        this.taxClassification = taxClassification;
        this.sectionLabel = sectionLabel;
        this.notes = notes;
    }

    @PrePersist
    @PreUpdate
    void touch() {
        this.updatedAt = Instant.now();
    }

    public String getId() { return id; }
    public String getOwnerId() { return ownerId; }
    public String getCategoryId() { return categoryId; }
    public String getTaxClassification() { return taxClassification; }
    public String getSectionLabel() { return sectionLabel; }
    public String getNotes() { return notes; }
    public Instant getUpdatedAt() { return updatedAt; }
}
