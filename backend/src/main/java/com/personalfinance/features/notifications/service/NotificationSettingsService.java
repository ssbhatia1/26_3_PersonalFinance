package com.personalfinance.features.notifications.service;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.features.notifications.dto.NotificationPreferencesRequest;
import com.personalfinance.features.notifications.dto.NotificationPreferencesResponse;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.Map;
import java.util.UUID;

@Service
public class NotificationSettingsService {
    private static final String NAMESPACE = "notifications";
    private static final String KEY = "preferences";
    private final JdbcTemplate jdbcTemplate;
    private final ObjectMapper objectMapper;

    public NotificationSettingsService(JdbcTemplate jdbcTemplate, ObjectMapper objectMapper) {
        this.jdbcTemplate = jdbcTemplate;
        this.objectMapper = objectMapper;
    }

    @Transactional(readOnly = true)
    public NotificationPreferencesResponse get(String ownerId) {
        String json = jdbcTemplate.query("select value_json::text from settings where owner_id = ? and namespace = ? and setting_key = ?",
                ps -> { ps.setString(1, ownerId); ps.setString(2, NAMESPACE); ps.setString(3, KEY); },
                rs -> rs.next() ? rs.getString(1) : null);
        if (json == null) return defaults();
        try {
            return objectMapper.readValue(json, NotificationPreferencesResponse.class);
        } catch (JsonProcessingException ex) {
            return defaults();
        }
    }

    @Transactional
    public NotificationPreferencesResponse update(String ownerId, NotificationPreferencesRequest request) {
        NotificationPreferencesResponse current = get(ownerId);
        NotificationPreferencesResponse next = new NotificationPreferencesResponse(
                value(request.enabled(), current.enabled()), value(request.budgetAlerts(), current.budgetAlerts()),
                value(request.loanReminders(), current.loanReminders()),
                value(request.recurringTransactionAlerts(), current.recurringTransactionAlerts()),
                value(request.financialGoalAlerts(), current.financialGoalAlerts()),
                value(request.accountAlerts(), current.accountAlerts()),
                value(request.investmentAlerts(), current.investmentAlerts()),
                value(request.systemNotifications(), current.systemNotifications()),
                request.quietHoursStart() == null ? current.quietHoursStart() : request.quietHoursStart(),
                request.quietHoursEnd() == null ? current.quietHoursEnd() : request.quietHoursEnd(),
                request.preferredChannel() == null ? current.preferredChannel() : normalizeChannel(request.preferredChannel()));
        try {
            String json = objectMapper.writeValueAsString(next);
            int updated = jdbcTemplate.update("update settings set value_json = cast(? as jsonb), updated_at = current_timestamp where owner_id = ? and namespace = ? and setting_key = ?",
                    json, ownerId, NAMESPACE, KEY);
            if (updated == 0) jdbcTemplate.update("insert into settings(id, owner_id, namespace, setting_key, value_json) values (?, ?, ?, ?, cast(? as jsonb))",
                    UUID.randomUUID().toString(), ownerId, NAMESPACE, KEY, json);
            return next;
        } catch (JsonProcessingException ex) {
            throw new IllegalStateException("Could not persist notification preferences", ex);
        }
    }

    private static boolean value(Boolean requested, boolean existing) { return requested == null ? existing : requested; }
    private static String normalizeChannel(String channel) {
        String value = channel.trim().toLowerCase();
        if (!value.equals("local") && !value.equals("push") && !value.equals("both")) {
            throw new IllegalArgumentException("Preferred channel must be local, push, or both");
        }
        return value;
    }
    private static NotificationPreferencesResponse defaults() {
        return new NotificationPreferencesResponse(true, true, true, true, true, true, true, true, null, null, "local");
    }
}
