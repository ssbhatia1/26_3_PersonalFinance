package com.personalfinance.features.notifications.repository;

import com.personalfinance.features.notifications.entity.NotificationEntity;
import com.personalfinance.features.notifications.entity.NotificationStatus;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Optional;

public interface NotificationRepository extends JpaRepository<NotificationEntity, String> {
    Page<NotificationEntity> findAllByOwnerIdOrderByCreatedAtDesc(String ownerId, Pageable pageable);
    Optional<NotificationEntity> findByIdAndOwnerId(String id, String ownerId);
    Optional<NotificationEntity> findByOwnerIdAndSourceEventId(String ownerId, String sourceEventId);
    long countByOwnerIdAndStatus(String ownerId, NotificationStatus status);
}
