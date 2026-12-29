package com.personalfinance.features.forecasting.service;

import com.personalfinance.features.forecasting.dto.ForecastDtos.CashFlowProjection;
import com.personalfinance.features.forecasting.dto.ForecastDtos.RunwayForecast;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;

@Service
public class ForecastingService {
    private final JdbcTemplate jdbc;

    public ForecastingService(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public CashFlowProjection runway(String ownerId, LocalDate asOfDate) {
        LocalDate from = asOfDate.minusDays(90);
        List<RunwayForecast> forecasts = new ArrayList<>();
        jdbc.query("""
                select a.currency_code,
                       coalesce(sum(case when t.type = 'expense' and t.status = 'completed'
                                         then t.amount_minor else 0 end), 0) as outflow,
                       coalesce(sum(case when t.type = 'income' and t.status = 'completed'
                                         then t.amount_minor else 0 end), 0) as inflow,
                       coalesce(max(a.current_balance_minor), 0) as balance,
                       count(distinct t.local_date) as observed_days
                from accounts a
                left join transactions t
                  on t.owner_id = a.owner_id and t.source_account_id = a.id
                 and t.deleted_at is null
                 and t.local_date >= ? and t.local_date <= ?
                where a.owner_id = ? and a.deleted_at is null
                group by a.currency_code
                """, rs -> {
                    while (rs.next()) {
                        String currency = rs.getString("currency_code");
                        long outflow = rs.getLong("outflow");
                        long inflow = rs.getLong("inflow");
                        long balance = rs.getLong("balance");
                        int observedDays = rs.getInt("observed_days");
                        long monthlyOutflow = (outflow * 30) / Math.max(observedDays, 1);
                        long monthlyInflow = (inflow * 30) / Math.max(observedDays, 1);
                        int runway = monthlyOutflow <= 0
                                ? 36500
                                : (int) Math.max(0, Math.min((balance * 30L) / Math.max(monthlyOutflow, 1), 36500));
                        boolean sufficient = observedDays >= 30;
                        forecasts.add(new RunwayForecast(
                                currency,
                                monthlyOutflow,
                                monthlyInflow,
                                balance,
                                runway,
                                sufficient ? 25.0 : 100.0,
                                "Observed 90-day completed income/expense average",
                                "Projection only; excludes future income guarantees and irregular costs",
                                sufficient,
                                asOfDate));
                    }
                }, from, asOfDate, ownerId);
        return new CashFlowProjection(List.copyOf(forecasts));
    }
}
