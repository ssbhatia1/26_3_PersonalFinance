package com.personalfinance.features.scheduling;

import java.time.Duration;

import org.springframework.boot.context.properties.ConfigurationProperties;

/** Configuration for background recurring-transaction processing. */
@ConfigurationProperties(prefix = "app.scheduler")
public class SchedulerProperties {
    private boolean enabled = true;
    private Duration interval = Duration.ofMinutes(5);
    private Duration initialDelay = Duration.ofSeconds(30);
    private String cron = "";
    private int batchSize = 100;
    private int maxOccurrencesPerSchedule = 100;
    private int retryLimit = 1;

    public boolean isEnabled() { return enabled; }
    public void setEnabled(boolean enabled) { this.enabled = enabled; }
    public Duration getInterval() { return interval; }
    public void setInterval(Duration interval) { this.interval = interval; }
    public Duration getInitialDelay() { return initialDelay; }
    public void setInitialDelay(Duration initialDelay) { this.initialDelay = initialDelay; }
    public String getCron() { return cron; }
    public void setCron(String cron) { this.cron = cron == null ? "" : cron.trim(); }
    public int getBatchSize() { return batchSize; }
    public void setBatchSize(int batchSize) { this.batchSize = batchSize; }
    public int getMaxOccurrencesPerSchedule() { return maxOccurrencesPerSchedule; }
    public void setMaxOccurrencesPerSchedule(int maxOccurrencesPerSchedule) {
        this.maxOccurrencesPerSchedule = maxOccurrencesPerSchedule;
    }
    public int getRetryLimit() { return retryLimit; }
    public void setRetryLimit(int retryLimit) { this.retryLimit = retryLimit; }
}
