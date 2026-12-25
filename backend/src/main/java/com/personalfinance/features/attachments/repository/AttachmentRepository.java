package com.personalfinance.features.attachments.repository;

import com.personalfinance.features.attachments.entity.AttachmentEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface AttachmentRepository extends JpaRepository<AttachmentEntity, String> {
    Optional<AttachmentEntity> findByIdAndOwnerIdAndDeletedAtIsNull(String id, String ownerId);

    List<AttachmentEntity> findAllByOwnerIdAndDeletedAtIsNullOrderByUploadedAtDescIdDesc(String ownerId);
}
