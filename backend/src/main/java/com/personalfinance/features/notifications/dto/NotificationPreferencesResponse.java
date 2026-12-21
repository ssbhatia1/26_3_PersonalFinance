package com.personalfinance.features.notifications.dto;

public record NotificationPreferencesResponse(boolean enabled, boolean budgetAlerts, boolean loanReminders,
                                              boolean recurringTransactionAlerts, boolean financialGoalAlerts,
                                              boolean accountAlerts, boolean investmentAlerts,
                                              boolean systemNotifications, Integer quietHoursStart,
                                              Integer quietHoursEnd, String preferredChannel) { }
