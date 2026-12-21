package com.personalfinance.features.users.service;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.features.users.dto.UpdateUserSettingsRequest;
import com.personalfinance.features.users.dto.UserSettingsResponse;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

@Service
public class UserSettingsService {
    private static final String NAMESPACE = "preferences";
    private static final String KEY = "user";
    private static final Set<String> ALLOWED = Set.of("themeMode", "defaultCurrency", "dateFormat", "numberFormat", "language",
            "firstDayOfWeek", "financialYearStartMonth", "dashboardView", "transactionView", "transactionSort",
            "decimalPrecision", "hideAmounts", "confirmDestructiveActions", "autoBackupEnabled", "backupFrequency", "backupRetentionDays");
    private final JdbcTemplate jdbc;
    private final ObjectMapper mapper;

    public UserSettingsService(JdbcTemplate jdbc, ObjectMapper mapper) { this.jdbc = jdbc; this.mapper = mapper; }

    @Transactional(readOnly = true)
    public UserSettingsResponse get(String ownerId) {
        String json = jdbc.query("select value_json::text from settings where owner_id = ? and namespace = ? and setting_key = ?",
                ps -> { ps.setString(1, ownerId); ps.setString(2, NAMESPACE); ps.setString(3, KEY); }, rs -> rs.next() ? rs.getString(1) : null);
        if (json == null) return new UserSettingsResponse(defaults());
        try { return new UserSettingsResponse(merged(mapper.readValue(json, new TypeReference<Map<String, Object>>() { }))); }
        catch (JsonProcessingException ex) { return new UserSettingsResponse(defaults()); }
    }

    @Transactional
    public UserSettingsResponse update(String ownerId, UpdateUserSettingsRequest request) {
        Map<String, Object> next = new LinkedHashMap<>(get(ownerId).values());
        request.values().forEach((key, value) -> { if (!ALLOWED.contains(key)) throw new IllegalArgumentException("Unsupported setting: " + key); validate(key, value); next.put(key, value); });
        try {
            String json = mapper.writeValueAsString(next);
            int updated = jdbc.update("update settings set value_json = cast(? as jsonb), updated_at = current_timestamp where owner_id = ? and namespace = ? and setting_key = ?", json, ownerId, NAMESPACE, KEY);
            if (updated == 0) jdbc.update("insert into settings(id, owner_id, namespace, setting_key, value_json) values (?, ?, ?, ?, cast(? as jsonb))", UUID.randomUUID().toString(), ownerId, NAMESPACE, KEY, json);
            return new UserSettingsResponse(next);
        } catch (JsonProcessingException ex) { throw new IllegalStateException("Could not persist user settings", ex); }
    }

    private static Map<String, Object> merged(Map<String, Object> current) { Map<String, Object> result = defaults(); result.putAll(current); return result; }
    private static Map<String, Object> defaults() {
        Map<String, Object> d = new LinkedHashMap<>(); d.put("themeMode", "system"); d.put("defaultCurrency", "INR"); d.put("dateFormat", "dd/MM/yyyy"); d.put("numberFormat", "decimal"); d.put("language", "en"); d.put("firstDayOfWeek", 1); d.put("financialYearStartMonth", 1); d.put("dashboardView", "overview"); d.put("transactionView", "list"); d.put("transactionSort", "date_desc"); d.put("decimalPrecision", 2); d.put("hideAmounts", false); d.put("confirmDestructiveActions", true); d.put("autoBackupEnabled", false); d.put("backupFrequency", "manual"); d.put("backupRetentionDays", 5); return d;
    }
    private static void validate(String key, Object value) {
        if (value == null) throw new IllegalArgumentException("Setting cannot be null: " + key);
        if (key.equals("themeMode") && !Set.of("light", "dark", "system").contains(value.toString())) throw new IllegalArgumentException("Invalid theme mode");
        if (key.equals("language") && !value.toString().equals("en")) throw new IllegalArgumentException("Only English is supported");
        if (key.equals("dateFormat") && !Set.of("dd/MM/yyyy", "MM/dd/yyyy", "yyyy-MM-dd").contains(value.toString())) throw new IllegalArgumentException("Invalid date format");
        if (key.equals("backupFrequency") && !Set.of("manual", "daily", "weekly").contains(value.toString())) throw new IllegalArgumentException("Invalid backup frequency");
        if ((key.equals("decimalPrecision") && number(value) < 0) || (key.equals("backupRetentionDays") && number(value) < 1)) throw new IllegalArgumentException("Invalid numeric setting");
    }
    private static int number(Object value) { return value instanceof Number n ? n.intValue() : Integer.parseInt(value.toString()); }
}
