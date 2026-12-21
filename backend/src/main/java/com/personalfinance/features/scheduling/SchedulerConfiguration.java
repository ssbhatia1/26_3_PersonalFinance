package com.personalfinance.features.scheduling;

import java.time.Duration;

import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.annotation.Configuration;
import org.springframework.scheduling.Trigger;
import org.springframework.scheduling.annotation.EnableScheduling;
import org.springframework.scheduling.config.ScheduledTaskRegistrar;
import org.springframework.scheduling.annotation.SchedulingConfigurer;
import org.springframework.scheduling.support.CronTrigger;
import org.springframework.scheduling.support.PeriodicTrigger;

@Configuration
@EnableScheduling
@EnableConfigurationProperties(SchedulerProperties.class)
public class SchedulerConfiguration implements SchedulingConfigurer {
    private final SchedulerProperties properties;
    private final RecurringTransactionScheduler scheduler;

    public SchedulerConfiguration(SchedulerProperties properties, RecurringTransactionScheduler scheduler) {
        this.properties = properties;
        this.scheduler = scheduler;
    }

    @Override
    public void configureTasks(ScheduledTaskRegistrar registrar) {
        validate();
        if (!properties.isEnabled()) return;
        registrar.addTriggerTask(scheduler::execute, trigger());
    }

    private Trigger trigger() {
        if (!properties.getCron().isBlank()) return new CronTrigger(properties.getCron());
        PeriodicTrigger trigger = new PeriodicTrigger(properties.getInterval().toMillis());
        trigger.setFixedRate(false);
        trigger.setInitialDelay(properties.getInitialDelay().toMillis());
        return trigger;
    }

    private void validate() {
        requirePositive("interval", properties.getInterval());
        requireNonNegative("initialDelay", properties.getInitialDelay());
        if (properties.getBatchSize() < 1) throw new IllegalArgumentException("app.scheduler.batch-size must be >= 1");
        if (properties.getMaxOccurrencesPerSchedule() < 1) {
            throw new IllegalArgumentException("app.scheduler.max-occurrences-per-schedule must be >= 1");
        }
        if (properties.getRetryLimit() < 0) throw new IllegalArgumentException("app.scheduler.retry-limit must be >= 0");
    }

    private static void requirePositive(String name, Duration value) {
        if (value == null || value.isZero() || value.isNegative()) {
            throw new IllegalArgumentException("app.scheduler." + name + " must be positive");
        }
    }

    private static void requireNonNegative(String name, Duration value) {
        if (value == null || value.isNegative()) {
            throw new IllegalArgumentException("app.scheduler." + name + " must be non-negative");
        }
    }
}
