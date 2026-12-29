package com.personalfinance.features.receiptocr.repository;

import com.personalfinance.features.receiptocr.entity.ReceiptOcrRecordEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface ReceiptOcrRecordRepository extends JpaRepository<ReceiptOcrRecordEntity, String> {
    List<ReceiptOcrRecordEntity> findAllByOwnerIdOrderByCreatedAtDesc(String ownerId);
    Optional<ReceiptOcrRecordEntity> findByIdAndOwnerId(String id, String ownerId);
    Optional<ReceiptOcrRecordEntity> findByOwnerIdAndAttachmentId(String ownerId, String attachmentId);
}
