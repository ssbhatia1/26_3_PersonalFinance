package com.personalfinance.features.scheduling;

import org.springframework.stereotype.Component;

/** Spring scheduling adapter; business processing remains in ScheduledTaskService. */
@Component
public class RecurringTransactionScheduler {
    private final ScheduledTaskService taskService;

    public RecurringTransactionScheduler(ScheduledTaskService taskService) {
        this.taskService = taskService;
    }

    public void execute() {
        taskService.processDueSchedules();
    }
}
