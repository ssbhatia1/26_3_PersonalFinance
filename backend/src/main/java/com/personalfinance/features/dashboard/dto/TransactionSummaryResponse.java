package com.personalfinance.features.dashboard.dto;

import java.util.List;

public record TransactionSummaryResponse(int limit, long returnedCount,
                                         List<RecentTransactionResponse> recentTransactions) { }
