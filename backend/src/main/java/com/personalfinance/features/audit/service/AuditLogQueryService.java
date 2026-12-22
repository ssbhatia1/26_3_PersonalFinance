package com.personalfinance.features.audit.service;

import com.personalfinance.features.audit.dto.AuditLogResponse;
import com.personalfinance.features.audit.repository.AuditLogRepository;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

@Service
public class AuditLogQueryService {
    private final AuditLogRepository auditLogRepository;

    public AuditLogQueryService(AuditLogRepository auditLogRepository) {
        this.auditLogRepository = auditLogRepository;
    }

    @Transactional(readOnly = true)
    public List<AuditLogResponse> list(String ownerId, int page, int size) {
        return auditLogRepository.findAllByOwnerIdOrderByOccurredAtUtcDesc(
                        ownerId, PageRequest.of(page, Math.min(size, 100)))
                .map(event -> new AuditLogResponse(event.getId(), event.getActorDeviceId(),
                        event.getEntityType(), event.getEntityId(), event.getAction(), event.getOccurredAtUtc()))
                .getContent();
    }
}
