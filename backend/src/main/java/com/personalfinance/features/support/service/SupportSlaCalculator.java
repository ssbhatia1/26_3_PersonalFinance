package com.personalfinance.features.support.service;

import java.time.DayOfWeek;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.time.ZonedDateTime;
import java.util.Set;
import org.springframework.stereotype.Component;

@Component
public final class SupportSlaCalculator {
    public Instant addBusinessMinutes(
            Instant start,
            long minutes,
            ZoneId zone,
            LocalTime businessStart,
            LocalTime businessEnd,
            Set<DayOfWeek> businessDays,
            Set<LocalDate> holidays) {
        if (minutes < 0 || !businessEnd.isAfter(businessStart) || businessDays.isEmpty()) {
            throw new IllegalArgumentException("Invalid business calendar or SLA duration.");
        }
        if (minutes == 0) return start;

        long remainingSeconds = Math.multiplyExact(minutes, 60);
        LocalDate date = start.atZone(zone).toLocalDate();
        while (true) {
            if (isBusinessDay(date, businessDays, holidays)) {
                Instant open = date.atTime(businessStart).atZone(zone).toInstant();
                Instant close = date.atTime(businessEnd).atZone(zone).toInstant();
                Instant cursor = start.isAfter(open) ? start : open;
                if (cursor.isBefore(close)) {
                    long available = Duration.between(cursor, close).getSeconds();
                    if (remainingSeconds <= available) return cursor.plusSeconds(remainingSeconds);
                    remainingSeconds -= available;
                }
            }
            date = date.plusDays(1);
        }
    }

    public long businessMinutesBetween(
            Instant start,
            Instant end,
            ZoneId zone,
            LocalTime businessStart,
            LocalTime businessEnd,
            Set<DayOfWeek> businessDays,
            Set<LocalDate> holidays) {
        if (!end.isAfter(start)) return 0;
        long seconds = 0;
        LocalDate date = start.atZone(zone).toLocalDate();
        LocalDate lastDate = end.atZone(zone).toLocalDate();
        while (!date.isAfter(lastDate)) {
            if (isBusinessDay(date, businessDays, holidays)) {
                Instant open = date.atTime(businessStart).atZone(zone).toInstant();
                Instant close = date.atTime(businessEnd).atZone(zone).toInstant();
                Instant intervalStart = start.isAfter(open) ? start : open;
                Instant intervalEnd = end.isBefore(close) ? end : close;
                if (intervalEnd.isAfter(intervalStart)) {
                    seconds += Duration.between(intervalStart, intervalEnd).getSeconds();
                }
            }
            date = date.plusDays(1);
        }
        return seconds / 60;
    }

    private static boolean isBusinessDay(
            LocalDate date, Set<DayOfWeek> businessDays, Set<LocalDate> holidays) {
        return businessDays.contains(date.getDayOfWeek()) && !holidays.contains(date);
    }
}
