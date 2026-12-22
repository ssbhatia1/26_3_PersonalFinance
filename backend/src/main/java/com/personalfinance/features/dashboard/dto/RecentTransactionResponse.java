package com.personalfinance.features.dashboard.dto;

import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;

import java.time.Instant;
import java.time.LocalDate;

public record RecentTransactionResponse(String id, Instant occurredAtUtc, LocalDate localDate, String timezoneId,
                                        String description, String categoryId, String categoryName,
                                        String accountId, String accountName, String destinationAccountId,
                                        TransactionType type, TransactionStatus status, long amountMinor,
                                        String currencyCode) { }
