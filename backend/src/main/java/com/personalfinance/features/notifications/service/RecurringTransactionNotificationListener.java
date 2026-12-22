package com.personalfinance.features.notifications.service;

import com.personalfinance.features.notifications.entity.NotificationType;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;

/** Best-effort notification integration for scheduler-generated recurring payments. */
@Component
public class RecurringTransactionNotificationListener {
    private static final Logger log = LoggerFactory.getLogger(RecurringTransactionNotificationListener.class);
    private final NotificationService notificationService;

    public RecurringTransactionNotificationListener(NotificationService notificationService) {
        this.notificationService = notificationService;
    }

    public void notifyProcessed(String ownerId, String scheduleId, int generatedCount) {
        try {
            notificationService.createIfEnabled(ownerId, NotificationType.RECURRING_TRANSACTION,
                    "Recurring transaction processed", "A recurring transaction was processed.",
                    "recurring:" + scheduleId + ":" + LocalDate.now(ZoneOffset.UTC), Instant.now());
        } catch (RuntimeException ex) {
            log.warn("Could not create recurring transaction notification: owner={} schedule={}", ownerId, scheduleId, ex);
        }
    }
}
