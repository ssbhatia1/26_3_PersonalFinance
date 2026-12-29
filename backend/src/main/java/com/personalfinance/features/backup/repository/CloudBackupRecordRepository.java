package com.personalfinance.features.backup.repository;

import com.personalfinance.features.backup.entity.CloudBackupRecordEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface CloudBackupRecordRepository extends JpaRepository<CloudBackupRecordEntity, String> {
    List<CloudBackupRecordEntity> findAllByOwnerIdAndDeletedAtIsNullOrderByCreatedAtDesc(String ownerId);
    Optional<CloudBackupRecordEntity> findByIdAndOwnerIdAndDeletedAtIsNull(String id, String ownerId);
    Optional<CloudBackupRecordEntity> findByOwnerIdAndIdempotencyKeyAndDeletedAtIsNull(String ownerId, String idempotencyKey);
}
