package com.personalfinance.features.support;

import com.personalfinance.features.support.service.SupportSlaCalculator;
import org.junit.jupiter.api.Test;

import java.time.DayOfWeek;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.Set;

import static org.assertj.core.api.Assertions.assertThat;

class SupportSlaCalculatorTest {
    private final SupportSlaCalculator calculator = new SupportSlaCalculator();
    private static final ZoneId UTC = ZoneId.of("UTC");
    private static final Set<DayOfWeek> WEEKDAYS = Set.of(
            DayOfWeek.MONDAY, DayOfWeek.TUESDAY, DayOfWeek.WEDNESDAY,
            DayOfWeek.THURSDAY, DayOfWeek.FRIDAY);

    @Test
    void deadlineStartsDuringBusinessHoursAndSkipsWeekendAndHoliday() {
        Instant start = Instant.parse("2026-01-02T16:00:00Z");
        Instant result = calculator.addBusinessMinutes(start, 120, UTC, LocalTime.of(9, 0),
                LocalTime.of(17, 0), WEEKDAYS, Set.of(LocalDate.of(2026, 1, 5)));
        assertThat(result).isEqualTo(Instant.parse("2026-01-06T10:00:00Z"));
    }

    @Test
    void deadlineMovesAnAfterHoursStartToNextBusinessOpening() {
        Instant result = calculator.addBusinessMinutes(Instant.parse("2026-01-02T18:00:00Z"), 60,
                UTC, LocalTime.of(9, 0), LocalTime.of(17, 0), WEEKDAYS, Set.of());
        assertThat(result).isEqualTo(Instant.parse("2026-01-05T10:00:00Z"));
    }

    @Test
    void pauseDurationCountsOnlyBusinessMinutes() {
        long minutes = calculator.businessMinutesBetween(Instant.parse("2026-01-02T16:00:00Z"),
                Instant.parse("2026-01-05T10:00:00Z"), UTC, LocalTime.of(9, 0),
                LocalTime.of(17, 0), WEEKDAYS, Set.of());
        assertThat(minutes).isEqualTo(120);
    }
}
