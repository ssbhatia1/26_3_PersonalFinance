package com.personalfinance.features.support.repository;

import com.personalfinance.features.support.entity.SupportRequestEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface SupportRequestRepository extends JpaRepository<SupportRequestEntity, String> {
    List<SupportRequestEntity> findAllByOwnerIdOrderByCreatedAtDesc(String ownerId);
    Optional<SupportRequestEntity> findByIdAndOwnerId(String id, String ownerId);
}
