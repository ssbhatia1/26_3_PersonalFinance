package com.personalfinance.features.authentication.service;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.authentication.dto.DeviceResponse;
import com.personalfinance.features.authentication.entity.DeviceEntity;
import com.personalfinance.features.authentication.repository.DeviceRepository;
import com.personalfinance.features.authentication.repository.RefreshTokenRepository;
import com.personalfinance.features.audit.service.AuditLogService;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

@Service
public class DeviceManagementService {
    private final DeviceRepository deviceRepository;
    private final RefreshTokenRepository refreshTokenRepository;
    private final AuditLogService auditLogService;

    public DeviceManagementService(
            DeviceRepository deviceRepository,
            RefreshTokenRepository refreshTokenRepository,
            AuditLogService auditLogService) {
        this.deviceRepository = deviceRepository;
        this.refreshTokenRepository = refreshTokenRepository;
        this.auditLogService = auditLogService;
    }

    @Transactional(readOnly = true)
    public List<DeviceResponse> list(String ownerId) {
        return deviceRepository.findAllByOwnerIdOrderByCreatedAtDesc(ownerId).stream()
                .map(DeviceManagementService::toResponse)
                .toList();
    }

    @Transactional
    public void revoke(String ownerId, String deviceId) {
        DeviceEntity device = deviceRepository.findByIdAndOwnerId(deviceId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Device not found"));
        device.revoke();
        refreshTokenRepository.findAllByOwnerIdAndDeviceIdAndRevokedAtIsNull(ownerId, deviceId)
                .forEach(token -> token.revoke());
        auditLogService.record(ownerId, deviceId, "device", deviceId, "revoke");
    }

    private static DeviceResponse toResponse(DeviceEntity device) {
        return new DeviceResponse(device.getId(), device.getPlatform(), device.getDisplayName(),
                device.getCreatedAt(), device.getLastSeenAt(), device.getRevokedAt(),
                device.getLastPulledRevision());
    }
}
