package com.personalfinance.features.notifications.dto;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;

public record NotificationPreferencesRequest(
        Boolean enabled,
        Boolean budgetAlerts,
        Boolean loanReminders,
        Boolean recurringTransactionAlerts,
        Boolean financialGoalAlerts,
        Boolean accountAlerts,
        Boolean investmentAlerts,
        Boolean systemNotifications,
        @Min(0) @Max(23) Integer quietHoursStart,
        @Min(0) @Max(23) Integer quietHoursEnd,
        String preferredChannel) { }
