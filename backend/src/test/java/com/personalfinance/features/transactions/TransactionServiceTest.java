package com.personalfinance.features.transactions;

import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.service.TransactionService;
import org.junit.jupiter.api.Test;

import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;

class TransactionServiceTest {
    @Test
    void completedTypesHaveExplicitBalanceEffects() {
        assertEquals(Map.of("source", 100L), TransactionService.deltaFor(
                TransactionType.INCOME, TransactionStatus.COMPLETED, "source", null, 100));
        assertEquals(Map.of("source", -100L), TransactionService.deltaFor(
                TransactionType.EXPENSE, TransactionStatus.COMPLETED, "source", null, 100));
        assertEquals(Map.of("source", 100L), TransactionService.deltaFor(
                TransactionType.REFUND, TransactionStatus.COMPLETED, "source", null, 100));
        assertEquals(Map.of("source", -100L), TransactionService.deltaFor(
                TransactionType.REVERSAL, TransactionStatus.COMPLETED, "source", null, 100));
        assertEquals(Map.of("source", 100L), TransactionService.deltaFor(
                TransactionType.ADJUSTMENT, TransactionStatus.COMPLETED, "source", null, 100));
        assertEquals(Map.of("source", -100L, "destination", 100L), TransactionService.deltaFor(
                TransactionType.TRANSFER, TransactionStatus.COMPLETED, "source", "destination", 100));
    }

    @Test
    void nonCompletedTransactionsDoNotChangeBalances() {
        assertEquals(Map.of(), TransactionService.deltaFor(TransactionType.INCOME,
                TransactionStatus.PENDING, "source", null, 100));
        assertEquals(Map.of(), TransactionService.deltaFor(TransactionType.EXPENSE,
                TransactionStatus.REVERSED, "source", null, 100));
    }
}
