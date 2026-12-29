package com.personalfinance.features.taxplanning.repository;

import com.personalfinance.features.taxplanning.entity.TaxCategoryTagEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface TaxCategoryTagRepository extends JpaRepository<TaxCategoryTagEntity, String> {
    List<TaxCategoryTagEntity> findAllByOwnerId(String ownerId);
    Optional<TaxCategoryTagEntity> findByOwnerIdAndCategoryId(String ownerId, String categoryId);
    Optional<TaxCategoryTagEntity> findByIdAndOwnerId(String id, String ownerId);
}
