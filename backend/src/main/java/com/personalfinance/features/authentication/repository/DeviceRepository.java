package com.personalfinance.features.authentication.repository;

import com.personalfinance.features.authentication.entity.DeviceEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface DeviceRepository extends JpaRepository<DeviceEntity, String> {
    Optional<DeviceEntity> findByIdAndOwnerId(String id, String ownerId);
    List<DeviceEntity> findAllByOwnerIdOrderByCreatedAtDesc(String ownerId);
}
