package com.personalfinance.features.accounts.dto;

public record AccountReconciliationResponse(
        String accountId,
        String currencyCode,
        long openingBalanceMinor,
        long storedCurrentBalanceMinor,
        long ledgerDeltaMinor,
        long expectedCurrentBalanceMinor,
        long discrepancyMinor,
        boolean reconciled,
        long activeTransactionCount,
        long adjustmentCount
) {
}
