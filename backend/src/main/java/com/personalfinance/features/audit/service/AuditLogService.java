package com.personalfinance.features.audit.service;

import com.personalfinance.features.audit.entity.AuditLogEntity;
import com.personalfinance.features.audit.repository.AuditLogRepository;
import org.slf4j.MDC;
import org.springframework.stereotype.Service;

import java.util.UUID;

@Service
public class AuditLogService {
    private final AuditLogRepository auditLogRepository;

    public AuditLogService(AuditLogRepository auditLogRepository) {
        this.auditLogRepository = auditLogRepository;
    }

    public void record(String ownerId, String deviceId, String entityType, String entityId, String action) {
        auditLogRepository.save(new AuditLogEntity(UUID.randomUUID().toString(), ownerId, deviceId,
                entityType, entityId, action, MDC.get("correlationId")));
    }
}
