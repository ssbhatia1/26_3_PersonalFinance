package com.personalfinance.features.scheduling;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.List;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import com.personalfinance.features.recurringtransactions.dto.RecurringExecutionResponse;
import com.personalfinance.features.recurringtransactions.dto.RecurringTransactionResponse;
import com.personalfinance.features.recurringtransactions.entity.Frequency;
import com.personalfinance.features.recurringtransactions.entity.RecurringType;
import com.personalfinance.features.recurringtransactions.repository.RecurringTransactionRepository;
import com.personalfinance.features.recurringtransactions.service.RecurringTransactionService;

@ExtendWith(MockitoExtension.class)
class ScheduledTaskServiceTest {
    @Mock RecurringTransactionRepository repository;
    @Mock RecurringTransactionService recurringService;

    @Test
    void processesOnlyTheConfiguredBatchAndPassesCatchUpLimit() {
        SchedulerProperties properties = properties(2, 7, 0);
        RecurringTransactionRepository.DueScheduleCandidate first = candidate("owner-a", "schedule-a");
        RecurringTransactionRepository.DueScheduleCandidate second = candidate("owner-b", "schedule-b");
        when(repository.findDueCandidates(any(), any())).thenReturn(List.of(first, second));
        when(recurringService.processDue(any(), any(), eq(null), eq(7)))
                .thenReturn(result(2, false, false));

        new ScheduledTaskService(repository, recurringService, properties,
                Clock.fixed(Instant.parse("2026-12-14T00:00:00Z"), ZoneOffset.UTC)).processDueSchedules();

        verify(recurringService).processDue("owner-a", "schedule-a", null, 7);
        verify(recurringService).processDue("owner-b", "schedule-b", null, 7);
    }

    @Test
    void oneFailureDoesNotStopOtherSchedules() {
        SchedulerProperties properties = properties(10, 3, 0);
        RecurringTransactionRepository.DueScheduleCandidate first = candidate("owner-a", "schedule-a");
        RecurringTransactionRepository.DueScheduleCandidate second = candidate("owner-b", "schedule-b");
        when(repository.findDueCandidates(any(), any())).thenReturn(List.of(first, second));
        when(recurringService.processDue("owner-a", "schedule-a", null, 3))
                .thenThrow(new IllegalStateException("transaction failed"));
        when(recurringService.processDue("owner-b", "schedule-b", null, 3))
                .thenReturn(result(1, false, false));

        assertDoesNotThrow(() -> new ScheduledTaskService(repository, recurringService, properties,
                Clock.systemUTC()).processDueSchedules());

        verify(recurringService).processDue("owner-b", "schedule-b", null, 3);
    }

    @Test
    void retriesFailedScheduleAccordingToConfiguration() {
        SchedulerProperties properties = properties(10, 3, 1);
        RecurringTransactionRepository.DueScheduleCandidate candidate = candidate("owner-a", "schedule-a");
        when(repository.findDueCandidates(any(), any())).thenReturn(List.of(candidate));
        when(recurringService.processDue("owner-a", "schedule-a", null, 3))
                .thenThrow(new IllegalStateException("temporary"))
                .thenReturn(result(1, false, false));

        new ScheduledTaskService(repository, recurringService, properties,
                Clock.systemUTC()).processDueSchedules();

        verify(recurringService, times(2)).processDue("owner-a", "schedule-a", null, 3);
    }

    private static SchedulerProperties properties(int batch, int max, int retries) {
        SchedulerProperties properties = new SchedulerProperties();
        properties.setBatchSize(batch);
        properties.setMaxOccurrencesPerSchedule(max);
        properties.setRetryLimit(retries);
        return properties;
    }

    private static RecurringTransactionRepository.DueScheduleCandidate candidate(String owner, String id) {
        return new RecurringTransactionRepository.DueScheduleCandidate() {
            public String getOwnerId() { return owner; }
            public String getId() { return id; }
        };
    }

    private static RecurringExecutionResponse result(int generated, boolean moreDue, boolean amountRequired) {
        return new RecurringExecutionResponse(null, generated, moreDue, amountRequired);
    }
}
