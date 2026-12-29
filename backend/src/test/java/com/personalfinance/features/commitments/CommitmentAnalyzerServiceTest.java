package com.personalfinance.features.commitments;

import com.personalfinance.features.commitments.dto.CommitmentDtos.CommitmentAnalysisResponse;
import com.personalfinance.features.commitments.service.CommitmentAnalyzerService;
import com.personalfinance.features.recurringtransactions.entity.Frequency;
import com.personalfinance.features.recurringtransactions.entity.RecurringTransactionEntity;
import com.personalfinance.features.recurringtransactions.entity.RecurringType;
import com.personalfinance.features.recurringtransactions.repository.RecurringTransactionRepository;
import com.personalfinance.features.transactions.entity.TransactionEntity;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Set;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.verifyNoMoreInteractions;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class CommitmentAnalyzerServiceTest {
    private static final Instant NOW = Instant.parse("2026-12-28T12:00:00Z");

    @Mock
    private RecurringTransactionRepository recurringRepository;

    @Mock
    private TransactionRepository transactionRepository;

    private CommitmentAnalyzerService service;

    @BeforeEach
    void setUp() {
        service = new CommitmentAnalyzerService(
                recurringRepository,
                transactionRepository,
                Clock.fixed(NOW, ZoneOffset.UTC)
        );
    }

    @Test
    void detectsDuplicatesPausedChangedAmountsAndSeparatesCurrencies() {
        RecurringTransactionEntity netflix1 = new RecurringTransactionEntity(
                "r1", "u1", "Netflix", "a1", null, "c1", RecurringType.EXPENSE, 64900L, "INR",
                Frequency.MONTHLY, 1, "month", LocalDate.of(2026, 1, 1), null, LocalDate.of(2027, 1, 1), false
        );
        RecurringTransactionEntity netflix2 = new RecurringTransactionEntity(
                "r2", "u1", "Netflix!", "a1", null, "c1", RecurringType.EXPENSE, 64900L, "INR",
                Frequency.MONTHLY, 1, "month", LocalDate.of(2026, 2, 1), null, LocalDate.of(2027, 1, 1), false
        );
        RecurringTransactionEntity pausedGym = new RecurringTransactionEntity(
                "r3", "u1", "Gym", "a1", null, "c1", RecurringType.EXPENSE, 150000L, "INR",
                Frequency.MONTHLY, 1, "month", LocalDate.of(2026, 1, 1), null, LocalDate.of(2027, 1, 1), false
        );
        pausedGym.setActive(false);

        TransactionEntity icloud1 = new TransactionEntity(
                "t1", "u1", "a2", null, "c1", TransactionType.EXPENSE, 999L, "USD",
                Instant.parse("2026-10-15T10:00:00Z"), LocalDate.of(2026, 10, 15), "UTC",
                "iCloud+", "Apple", null, null, TransactionStatus.COMPLETED, null
        );
        TransactionEntity icloud2 = new TransactionEntity(
                "t2", "u1", "a2", null, "c1", TransactionType.EXPENSE, 1299L, "USD",
                Instant.parse("2026-11-15T10:00:00Z"), LocalDate.of(2026, 11, 15), "UTC",
                "iCloud+", "Apple", null, null, TransactionStatus.COMPLETED, null
        );
        TransactionEntity adhocCoffee1 = new TransactionEntity(
                "t3", "u1", "a1", null, "c1", TransactionType.EXPENSE, 25000L, "INR",
                Instant.parse("2026-12-01T10:00:00Z"), LocalDate.of(2026, 12, 1), "UTC",
                "Coffee", "Cafe", null, null, TransactionStatus.COMPLETED, null
        );
        TransactionEntity adhocCoffee2 = new TransactionEntity(
                "t4", "u1", "a1", null, "c1", TransactionType.EXPENSE, 25000L, "INR",
                Instant.parse("2026-12-03T10:00:00Z"), LocalDate.of(2026, 12, 3), "UTC",
                "Coffee", "Cafe", null, null, TransactionStatus.COMPLETED, null
        );

        when(recurringRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByNextExecutionDateAsc("u1"))
                .thenReturn(List.of(netflix1, netflix2, pausedGym));
        when(transactionRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc("u1"))
                .thenReturn(List.of(icloud1, icloud2, adhocCoffee1, adhocCoffee2));

        CommitmentAnalysisResponse result = service.analyze("u1", Set.of("cafe"));

        assertEquals(1, result.duplicateGroups().size());
        assertEquals("netflix", result.duplicateGroups().get(0).merchantKey());

        assertEquals(2, result.currencySummaries().size());
        assertEquals("INR", result.currencySummaries().get(0).currencyCode());
        assertEquals(1, result.currencySummaries().get(0).pausedCount());
        assertEquals(129800L, result.currencySummaries().get(0).monthlyCommitmentMinor());

        assertEquals("USD", result.currencySummaries().get(1).currencyCode());
        assertEquals(1299L, result.currencySummaries().get(1).monthlyCommitmentMinor());
        assertTrue(result.commitments().stream().anyMatch(c -> "amount_changed".equals(c.status())));
        assertTrue(result.commitments().stream().noneMatch(c -> "cafe".equals(c.merchantKey())));

        // Strictly read-only: no repository saves/deletes
        verifyNoMoreInteractions(recurringRepository, transactionRepository);
    }

    @Test
    void normalizesQuarterlyAndYearlySchedulesWithoutMutating() {
        RecurringTransactionEntity quarterly = new RecurringTransactionEntity(
                "r_q", "u1", "Water Bill", "a1", null, "c1", RecurringType.EXPENSE, 30000L, "INR",
                Frequency.QUARTERLY, 1, "quarter", LocalDate.of(2026, 1, 1), null, LocalDate.of(2027, 1, 1), false
        );
        RecurringTransactionEntity yearly = new RecurringTransactionEntity(
                "r_y", "u1", "Domain Renewal", "a1", null, "c1", RecurringType.EXPENSE, 120000L, "INR",
                Frequency.YEARLY, 1, "year", LocalDate.of(2026, 1, 1), null, LocalDate.of(2027, 1, 1), false
        );

        when(recurringRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByNextExecutionDateAsc("u1"))
                .thenReturn(List.of(quarterly, yearly));
        when(transactionRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc("u1"))
                .thenReturn(List.of());

        CommitmentAnalysisResponse result = service.analyze("u1", null);
        assertEquals(1, result.currencySummaries().size());
        assertEquals(20000L, result.currencySummaries().get(0).monthlyCommitmentMinor());
        assertEquals(240000L, result.currencySummaries().get(0).annualCommitmentMinor());
        verifyNoMoreInteractions(recurringRepository, transactionRepository);
    }
}
