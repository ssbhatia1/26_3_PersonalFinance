package com.personalfinance.features.support.service;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

@Component
public class SupportSlaScheduler {
    private static final Logger log = LoggerFactory.getLogger(SupportSlaScheduler.class);
    private final HelpdeskService helpdeskService;

    public SupportSlaScheduler(HelpdeskService helpdeskService) {
        this.helpdeskService = helpdeskService;
    }

    @Scheduled(fixedDelayString = "${app.support.sla-scan-interval:PT1M}")
    public void processOverdue() {
        int events = helpdeskService.processOverdueTickets();
        if (events > 0) log.info("Support SLA processor recorded {} breach/escalation events.", events);
    }
}
