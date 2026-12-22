package com.personalfinance.features.scheduling;

import java.time.Clock;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.List;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;

import com.personalfinance.features.recurringtransactions.dto.RecurringExecutionResponse;
import com.personalfinance.features.recurringtransactions.repository.RecurringTransactionRepository;
import com.personalfinance.features.recurringtransactions.service.RecurringTransactionService;
import com.personalfinance.features.notifications.service.RecurringTransactionNotificationListener;

/**
 * Orchestrates due schedules. Each occurrence is delegated to the existing
 * transactional service, whose database row lock protects multi-instance execution.
 */
@Service
public class ScheduledTaskService {
    private static final Logger log = LoggerFactory.getLogger(ScheduledTaskService.class);

    private final RecurringTransactionRepository recurringRepository;
    private final RecurringTransactionService recurringService;
    private final SchedulerProperties properties;
    private final Clock clock;
    private final RecurringTransactionNotificationListener notificationListener;

    public ScheduledTaskService(RecurringTransactionRepository recurringRepository,
            RecurringTransactionService recurringService, SchedulerProperties properties) {
        this(recurringRepository, recurringService, properties, Clock.systemUTC(), null);
    }

    @Autowired
    ScheduledTaskService(RecurringTransactionRepository recurringRepository,
            RecurringTransactionService recurringService, SchedulerProperties properties,
            RecurringTransactionNotificationListener notificationListener) {
        this(recurringRepository, recurringService, properties, Clock.systemUTC(), notificationListener);
    }

    ScheduledTaskService(RecurringTransactionRepository recurringRepository,
            RecurringTransactionService recurringService, SchedulerProperties properties, Clock clock) {
        this(recurringRepository, recurringService, properties, clock, null);
    }

    ScheduledTaskService(RecurringTransactionRepository recurringRepository,
            RecurringTransactionService recurringService, SchedulerProperties properties, Clock clock,
            RecurringTransactionNotificationListener notificationListener) {
        this.recurringRepository = recurringRepository;
        this.recurringService = recurringService;
        this.properties = properties;
        this.clock = clock;
        this.notificationListener = notificationListener;
    }

    public void processDueSchedules() {
        long started = System.nanoTime();
        LocalDate today = LocalDate.now(clock.withZone(ZoneOffset.UTC));
        List<RecurringTransactionRepository.DueScheduleCandidate> candidates =
                recurringRepository.findDueCandidates(today, PageRequest.of(0, properties.getBatchSize()));
        int processed = 0;
        int generated = 0;
        int failed = 0;

        log.info("Recurring scheduler started: discovered={} date={} batchSize={}", candidates.size(), today,
                properties.getBatchSize());
        for (RecurringTransactionRepository.DueScheduleCandidate candidate : candidates) {
            try {
                RecurringExecutionResponse result = processWithRetry(candidate, today);
                processed++;
                generated += result.generatedCount();
                if (notificationListener != null && result.generatedCount() > 0) {
                    notificationListener.notifyProcessed(candidate.getOwnerId(), candidate.getId(), result.generatedCount());
                }
                if (result.amountRequired()) {
                    log.info("Recurring schedule requires a manual amount: owner={} schedule={}",
                            candidate.getOwnerId(), candidate.getId());
                }
            } catch (Exception ex) {
                failed++;
                log.error("Recurring schedule execution failed after retries: owner={} schedule={}",
                        candidate.getOwnerId(), candidate.getId(), ex);
            }
        }
        log.info("Recurring scheduler finished: discovered={} processed={} generated={} failed={} durationMs={}",
                candidates.size(), processed, generated, failed, (System.nanoTime() - started) / 1_000_000);
    }

    private RecurringExecutionResponse processWithRetry(
            RecurringTransactionRepository.DueScheduleCandidate candidate, LocalDate today) {
        Exception last = null;
        for (int attempt = 0; attempt <= properties.getRetryLimit(); attempt++) {
            try {
                RecurringExecutionResponse result = recurringService.processDue(candidate.getOwnerId(), candidate.getId(),
                        null, properties.getMaxOccurrencesPerSchedule());
                log.info("Recurring schedule processed: owner={} schedule={} dueDate={} generated={} moreDue={} attempt={}",
                        candidate.getOwnerId(), candidate.getId(), today, result.generatedCount(), result.moreDue(), attempt + 1);
                return result;
            } catch (Exception ex) {
                last = ex;
                if (attempt < properties.getRetryLimit()) {
                    log.warn("Retryable recurring schedule failure: owner={} schedule={} attempt={}/{}",
                            candidate.getOwnerId(), candidate.getId(), attempt + 1, properties.getRetryLimit() + 1, ex);
                }
            }
        }
        throw new SchedulerExecutionException(last);
    }

    private static final class SchedulerExecutionException extends RuntimeException {
        private SchedulerExecutionException(Exception cause) { super(cause); }
    }
}
