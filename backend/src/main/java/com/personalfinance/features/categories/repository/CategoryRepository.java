package com.personalfinance.features.categories.repository;

import com.personalfinance.features.categories.entity.CategoryEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface CategoryRepository extends JpaRepository<CategoryEntity, String> {
    List<CategoryEntity> findAllByOwnerIdAndDeletedAtIsNullOrderByNameAsc(String ownerId);
    Optional<CategoryEntity> findByIdAndOwnerIdAndDeletedAtIsNull(String id, String ownerId);
    boolean existsByOwnerIdAndNameAndType(String ownerId, String name, String type);
    boolean existsByOwnerIdAndParentIdAndDeletedAtIsNull(String ownerId, String parentId);

    @Query(value = "SELECT EXISTS (SELECT 1 FROM transactions WHERE owner_id = :ownerId AND category_id = :categoryId) "
            + "OR EXISTS (SELECT 1 FROM recurring_transactions WHERE owner_id = :ownerId AND category_id = :categoryId) "
            + "OR EXISTS (SELECT 1 FROM budgets WHERE owner_id = :ownerId AND category_id = :categoryId) "
            + "OR EXISTS (SELECT 1 FROM payment_records WHERE owner_id = :ownerId AND category_id = :categoryId)",
            nativeQuery = true)
    boolean hasReferences(@Param("ownerId") String ownerId, @Param("categoryId") String categoryId);

    @Query("select c from CategoryEntity c where c.id = :id and c.ownerId = :ownerId and c.deletedAt is null")
    Optional<CategoryEntity> findActiveParent(@Param("id") String id, @Param("ownerId") String ownerId);
}
