package com.personalfinance.features.categories.service;

import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.common.idempotency.RestCreateIdempotencyService;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import com.personalfinance.features.categories.dto.CategoryResponse;
import com.personalfinance.features.categories.dto.CreateCategoryRequest;
import com.personalfinance.features.categories.dto.UpdateCategoryRequest;
import com.personalfinance.features.categories.entity.CategoryEntity;
import com.personalfinance.features.categories.repository.CategoryRepository;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;

@Service
public class CategoryService {
    private final CategoryRepository repository;
    private final AuditLogService auditLogService;
    private final SyncChangeCaptureService changeCapture;
    private final RestCreateIdempotencyService idempotency;

    public CategoryService(CategoryRepository repository, AuditLogService auditLogService,
                           SyncChangeCaptureService changeCapture, RestCreateIdempotencyService idempotency) {
        this.repository = repository;
        this.auditLogService = auditLogService;
        this.changeCapture = changeCapture;
        this.idempotency = idempotency;
    }

    @Transactional
    public CategoryResponse create(String ownerId, CreateCategoryRequest request) {
        return createWithId(ownerId, UUID.randomUUID().toString(), request);
    }

    @Transactional
    public CategoryResponse create(String ownerId, CreateCategoryRequest request, String idempotencyKey) {
        return idempotency.execute(ownerId, "category_create", idempotencyKey, request, CategoryResponse.class,
                () -> createWithId(ownerId, UUID.randomUUID().toString(), request));
    }

    @Transactional
    public CategoryResponse createWithId(String ownerId, String categoryId, CreateCategoryRequest request) {
        String name = request.name().trim();
        String parentId = normalizeParent(request.parentId());
        validateParent(ownerId, null, parentId);
        ensureUnique(ownerId, name, request.type().value());
        CategoryEntity saved = repository.save(new CategoryEntity(categoryId, ownerId,
                name, request.type(), request.icon().trim(), request.color().trim(), parentId));
        auditLogService.record(ownerId, null, "category", saved.getId(), "create");
        CategoryResponse response = response(saved);
        changeCapture.upsert(ownerId, "category", saved.getId(), response);
        return response;
    }

    @Transactional(readOnly = true)
    public List<CategoryResponse> list(String ownerId) {
        return repository.findAllByOwnerIdAndDeletedAtIsNullOrderByNameAsc(ownerId)
                .stream().map(CategoryService::response).toList();
    }

    @Transactional(readOnly = true)
    public CategoryResponse get(String ownerId, String id) { return response(find(ownerId, id)); }

    @Transactional
    public CategoryResponse update(String ownerId, String id, UpdateCategoryRequest request) {
        CategoryEntity category = find(ownerId, id);
        String name = request.name().trim();
        String parentId = normalizeParent(request.parentId());
        validateParent(ownerId, id, parentId);
        ensureUnique(ownerId, name, request.type().value(), id);
        category.update(name, request.type(), request.icon().trim(), request.color().trim(), parentId);
        CategoryEntity saved = repository.save(category);
        auditLogService.record(ownerId, null, "category", saved.getId(), "update");
        CategoryResponse response = response(saved);
        changeCapture.upsert(ownerId, "category", saved.getId(), response);
        return response;
    }

    @Transactional
    public void delete(String ownerId, String id) {
        CategoryEntity category = find(ownerId, id);
        if (repository.existsByOwnerIdAndParentIdAndDeletedAtIsNull(ownerId, id)) {
            throw new ConflictException("Category has active child categories");
        }
        if (repository.hasReferences(ownerId, id)) {
            throw new ConflictException("Category is referenced by financial records");
        }
        category.softDelete(Instant.now());
        repository.save(category);
        auditLogService.record(ownerId, null, "category", id, "delete");
        changeCapture.tombstone(ownerId, "category", id);
    }

    private void validateParent(String ownerId, String categoryId, String parentId) {
        if (parentId == null) return;
        if (categoryId != null && categoryId.equals(parentId)) {
            throw new IllegalArgumentException("A category cannot be its own parent");
        }
        String ancestorId = parentId;
        Set<String> visited = new HashSet<>();
        while (ancestorId != null) {
            if (categoryId != null && categoryId.equals(ancestorId)) {
                throw new IllegalArgumentException("Category hierarchy cannot contain a cycle");
            }
            if (!visited.add(ancestorId)) {
                throw new IllegalArgumentException("Existing category hierarchy contains a cycle");
            }
            CategoryEntity parent = repository.findActiveParent(ancestorId, ownerId)
                    .orElseThrow(() -> new IllegalArgumentException("Parent category not found for this user"));
            ancestorId = parent.getParentId();
        }
    }

    private void ensureUnique(String ownerId, String name, String type) {
        ensureUnique(ownerId, name, type, null);
    }

    private void ensureUnique(String ownerId, String name, String type, String excludingId) {
        if (repository.existsByOwnerIdAndNameAndType(ownerId, name, type)
                && (excludingId == null || repository.findByIdAndOwnerIdAndDeletedAtIsNull(excludingId, ownerId)
                    .filter(existing -> existing.getName().equals(name)
                            && existing.getType().value().equals(type)).isEmpty())) {
            throw new ConflictException("A category with this name and type already exists");
        }
    }

    private CategoryEntity find(String ownerId, String id) {
        return repository.findByIdAndOwnerIdAndDeletedAtIsNull(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Category not found"));
    }

    private static String normalizeParent(String parentId) {
        return parentId == null || parentId.isBlank() ? null : parentId.trim();
    }

    private static CategoryResponse response(CategoryEntity c) {
        return new CategoryResponse(c.getId(), c.getName(), c.getType(), c.getIcon(), c.getColor(),
                c.getParentId(), c.getCreatedAt(), c.getUpdatedAt());
    }
}
