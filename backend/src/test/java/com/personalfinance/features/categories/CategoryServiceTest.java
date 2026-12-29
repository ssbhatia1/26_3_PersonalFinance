package com.personalfinance.features.categories;

import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.audit.service.AuditLogService;
import com.personalfinance.features.synchronization.service.SyncChangeCaptureService;
import com.personalfinance.features.categories.dto.CreateCategoryRequest;
import com.personalfinance.features.categories.dto.UpdateCategoryRequest;
import com.personalfinance.features.categories.entity.CategoryEntity;
import com.personalfinance.features.categories.entity.CategoryType;
import com.personalfinance.features.categories.repository.CategoryRepository;
import com.personalfinance.features.categories.service.CategoryService;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class CategoryServiceTest {
    @Mock private CategoryRepository repository;
    @Mock private AuditLogService auditLogService;
    @Mock private SyncChangeCaptureService changeCapture;
    @InjectMocks private CategoryService service;

    @Test
    void createsCategoryWithTypeAndParent() {
        when(repository.findActiveParent("parent", "owner-a"))
                .thenReturn(Optional.of(category("parent", "owner-a", null)));
        when(repository.existsByOwnerIdAndNameAndType("owner-a", "Food", "expense"))
                .thenReturn(false);
        when(repository.save(any(CategoryEntity.class))).thenAnswer(inv -> inv.getArgument(0));

        var result = service.create("owner-a", new CreateCategoryRequest(
                " Food ", CategoryType.EXPENSE, " food ", " green ", "parent"));

        assertEquals("Food", result.name());
        assertEquals("parent", result.parentId());
        assertEquals(CategoryType.EXPENSE, result.type());
        verify(auditLogService).record("owner-a", null, "category", result.id(), "create");
    }

    @Test
    void rejectsMissingOrForeignParent() {
        when(repository.findActiveParent("foreign-parent", "owner-a")).thenReturn(Optional.empty());
        assertThrows(IllegalArgumentException.class, () -> service.create("owner-a",
                new CreateCategoryRequest("Food", CategoryType.EXPENSE, "food", "green", "foreign-parent")));
    }

    @Test
    void rejectsCircularParentOnUpdate() {
        CategoryEntity current = category("current", "owner-a", "child");
        when(repository.findByIdAndOwnerIdAndDeletedAtIsNull("current", "owner-a"))
                .thenReturn(Optional.of(current));
        when(repository.findActiveParent("child", "owner-a"))
                .thenReturn(Optional.of(category("child", "owner-a", "current")));

        assertThrows(IllegalArgumentException.class, () -> service.update("owner-a", "current",
                new UpdateCategoryRequest("Current", CategoryType.EXPENSE, "icon", "color", "child")));
    }

    @Test
    void rejectsDuplicateAndReferencedDelete() {
        when(repository.existsByOwnerIdAndNameAndType("owner-a", "Food", "expense")).thenReturn(true);
        assertThrows(ConflictException.class, () -> service.create("owner-a",
                new CreateCategoryRequest("Food", CategoryType.EXPENSE, "food", "green", null)));

        CategoryEntity existing = category("used", "owner-a", null);
        when(repository.findByIdAndOwnerIdAndDeletedAtIsNull("used", "owner-a"))
                .thenReturn(Optional.of(existing));
        when(repository.existsByOwnerIdAndParentIdAndDeletedAtIsNull("owner-a", "used")).thenReturn(false);
        when(repository.hasReferences("owner-a", "used")).thenReturn(true);
        assertThrows(ConflictException.class, () -> service.delete("owner-a", "used"));

        // Active child categories also block delete
        CategoryEntity parent = category("parent_used", "owner-a", null);
        when(repository.findByIdAndOwnerIdAndDeletedAtIsNull("parent_used", "owner-a"))
                .thenReturn(Optional.of(parent));
        when(repository.existsByOwnerIdAndParentIdAndDeletedAtIsNull("owner-a", "parent_used")).thenReturn(true);
        assertThrows(ConflictException.class, () -> service.delete("owner-a", "parent_used"));
    }

    @Test
    void deletesUnreferencedCategoryAndPublishesTombstone() {
        CategoryEntity unused = category("unused", "owner-a", null);
        when(repository.findByIdAndOwnerIdAndDeletedAtIsNull("unused", "owner-a"))
                .thenReturn(Optional.of(unused));
        when(repository.existsByOwnerIdAndParentIdAndDeletedAtIsNull("owner-a", "unused")).thenReturn(false);
        when(repository.hasReferences("owner-a", "unused")).thenReturn(false);

        service.delete("owner-a", "unused");

        verify(repository).save(unused);
        verify(auditLogService).record("owner-a", null, "category", "unused", "delete");
        verify(changeCapture).tombstone("owner-a", "category", "unused");
    }

    @Test
    void doesNotFindCategoryOutsideOwnerScope() {
        when(repository.findByIdAndOwnerIdAndDeletedAtIsNull("id", "owner-b"))
                .thenReturn(Optional.empty());
        assertThrows(ResourceNotFoundException.class, () -> service.get("owner-b", "id"));
    }

    private static CategoryEntity category(String id, String owner, String parent) {
        return new CategoryEntity(id, owner, id, CategoryType.EXPENSE, "icon", "color", parent);
    }
}
