package com.personalfinance.features.attachments.repository;

import com.personalfinance.features.attachments.entity.Attachment;
import org.springframework.data.repository.NoRepositoryBean;
import org.springframework.data.jpa.repository.JpaRepository;

@NoRepositoryBean
public interface AttachmentRepository
        extends JpaRepository<Attachment, Long> {

}