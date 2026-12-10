package com.personalfinance.features.attachments.repository;

import com.personalfinance.features.attachments.entity.Attachment;
import org.springframework.data.jpa.repository.JpaRepository;

public interface AttachmentRepository
        extends JpaRepository<Attachment, Long> {
}