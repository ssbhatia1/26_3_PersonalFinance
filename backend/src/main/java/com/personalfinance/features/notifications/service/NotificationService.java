package com.personalfinance.features.notifications.service;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.notifications.dto.NotificationResponse;
import com.personalfinance.features.notifications.entity.NotificationEntity;
import com.personalfinance.features.notifications.entity.NotificationStatus;
import com.personalfinance.features.notifications.entity.NotificationType;
import com.personalfinance.features.notifications.repository.NotificationRepository;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.util.UUID;

@Service
public class NotificationService {
    private final NotificationRepository repository;
    private final NotificationSettingsService settingsService;

    public NotificationService(NotificationRepository repository, NotificationSettingsService settingsService) {
        this.repository = repository;
        this.settingsService = settingsService;
    }

    @Transactional(readOnly = true)
    public Page<NotificationResponse> list(String ownerId, Pageable pageable) {
        return repository.findAllByOwnerIdOrderByCreatedAtDesc(ownerId, pageable).map(NotificationService::response);
    }

    @Transactional(readOnly = true)
    public NotificationResponse get(String ownerId, String id) { return response(find(ownerId, id)); }

    @Transactional
    public NotificationResponse markRead(String ownerId, String id) {
        NotificationEntity entity = find(ownerId, id);
        entity.markRead(Instant.now());
        return response(entity);
    }

    @Transactional
    public long markAllRead(String ownerId) {
        long count = repository.countByOwnerIdAndStatus(ownerId, NotificationStatus.UNREAD);
        repository.findAllByOwnerIdOrderByCreatedAtDesc(ownerId, Pageable.unpaged()).forEach(n -> {
            if (n.getStatus() == NotificationStatus.UNREAD) n.markRead(Instant.now());
        });
        return count;
    }

    @Transactional
    public void delete(String ownerId, String id) { repository.delete(find(ownerId, id)); }

    @Transactional(readOnly = true)
    public long unreadCount(String ownerId) { return repository.countByOwnerIdAndStatus(ownerId, NotificationStatus.UNREAD); }

    @Transactional
    public NotificationResponse createIfEnabled(String ownerId, NotificationType type, String title, String body,
                                                String sourceEventId, Instant occurredAtUtc) {
        if (!isEnabled(type, ownerId)) return null;
        if (sourceEventId != null) {
            var existing = repository.findByOwnerIdAndSourceEventId(ownerId, sourceEventId);
            if (existing.isPresent()) return response(existing.get());
        }
        return response(repository.save(new NotificationEntity(UUID.randomUUID().toString(), ownerId, type, title,
                body, sourceEventId, occurredAtUtc == null ? Instant.now() : occurredAtUtc)));
    }

    private boolean isEnabled(NotificationType type, String ownerId) {
        var p = settingsService.get(ownerId);
        if (!p.enabled()) return false;
        if (isQuietHours(p.quietHoursStart(), p.quietHoursEnd())) return false;
        return switch (type) {
            case BUDGET -> p.budgetAlerts(); case LOAN -> p.loanReminders();
            case RECURRING_TRANSACTION -> p.recurringTransactionAlerts(); case FINANCIAL_GOAL -> p.financialGoalAlerts();
            case ACCOUNT -> p.accountAlerts(); case INVESTMENT -> p.investmentAlerts(); case SYSTEM -> p.systemNotifications();
        };
    }

    private static boolean isQuietHours(Integer start, Integer end) {
        if (start == null || end == null || start.equals(end)) return false;
        int hour = java.time.ZonedDateTime.now().getHour();
        return start < end ? hour >= start && hour < end : hour >= start || hour < end;
    }
    private NotificationEntity find(String ownerId, String id) {
        return repository.findByIdAndOwnerId(id, ownerId).orElseThrow(() -> new ResourceNotFoundException("Notification not found"));
    }
    private static NotificationResponse response(NotificationEntity n) {
        return new NotificationResponse(n.getId(), n.getType(), n.getStatus(), n.getTitle(), n.getBody(),
                n.getOccurredAtUtc(), n.getReadAt(), n.getCreatedAt());
    }
}
