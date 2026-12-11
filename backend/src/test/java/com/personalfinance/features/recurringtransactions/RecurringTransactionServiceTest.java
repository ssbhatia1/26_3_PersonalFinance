package com.personalfinance.features.recurringtransactions;

import com.personalfinance.features.recurringtransactions.entity.Frequency;
import com.personalfinance.features.recurringtransactions.entity.RecurringTransactionEntity;
import com.personalfinance.features.recurringtransactions.entity.RecurringType;
import com.personalfinance.features.recurringtransactions.service.RecurringTransactionService;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;

import static org.junit.jupiter.api.Assertions.assertEquals;

class RecurringTransactionServiceTest {
    @Test
    void fixedFrequenciesAdvanceDatesAndClampMonthEnds() {
        LocalDate jan31 = LocalDate.of(2025, 1, 31);
        assertEquals(LocalDate.of(2025, 2, 28), RecurringTransactionService.nextDate(
                schedule(Frequency.MONTHLY, 1, "months"), jan31));
        assertEquals(LocalDate.of(2025, 4, 30), RecurringTransactionService.nextDate(
                schedule(Frequency.QUARTERLY, 1, "months"), jan31));
        assertEquals(LocalDate.of(2025, 2, 1), RecurringTransactionService.nextDate(
                schedule(Frequency.DAILY, 1, "months"), jan31));
        assertEquals(jan31, RecurringTransactionService.nextDate(schedule(Frequency.ONCE, 1, "months"), jan31));
    }

    @Test
    void customFrequencyUsesCountAndUnit() {
        assertEquals(LocalDate.of(2025, 3, 14), RecurringTransactionService.nextDate(
                schedule(Frequency.CUSTOM, 2, "weeks"), LocalDate.of(2025, 2, 28)));
        assertEquals(LocalDate.of(2025, 4, 28), RecurringTransactionService.nextDate(
                schedule(Frequency.CUSTOM, 2, "months"), LocalDate.of(2025, 2, 28)));
    }

    private static RecurringTransactionEntity schedule(Frequency frequency, int count, String unit) {
        return new RecurringTransactionEntity("id", "owner", "title", "source", null, null,
                RecurringType.EXPENSE, 100, "USD", frequency, count, unit,
                LocalDate.of(2025, 1, 1), null, LocalDate.of(2025, 1, 1), false);
    }
}
