package com.personalfinance.features.audit.repository;

import com.personalfinance.features.audit.entity.AuditLogEntity;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;

public interface AuditLogRepository extends JpaRepository<AuditLogEntity, String> {
    Page<AuditLogEntity> findAllByOwnerIdOrderByOccurredAtUtcDesc(String ownerId, Pageable pageable);
}
