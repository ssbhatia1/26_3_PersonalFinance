package com.personalfinance.features.notifications.dto;

import com.personalfinance.features.notifications.entity.NotificationStatus;
import com.personalfinance.features.notifications.entity.NotificationType;

import java.time.Instant;

public record NotificationResponse(String id, NotificationType type, NotificationStatus status, String title,
                                   String body, Instant occurredAtUtc, Instant readAt, Instant createdAt) { }
