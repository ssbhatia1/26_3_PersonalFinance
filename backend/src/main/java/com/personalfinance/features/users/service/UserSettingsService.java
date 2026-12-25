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
import java.util.Currency;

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
        if (ownerId == null || ownerId.isBlank()) throw new IllegalArgumentException("Authenticated owner is required");
        if (request == null || request.values() == null || request.values().isEmpty()) {
            throw new IllegalArgumentException("At least one setting is required");
        }
        Map<String, Object> patch = new LinkedHashMap<>(request.values());
        patch.forEach((key, value) -> {
            if (!ALLOWED.contains(key)) throw new IllegalArgumentException("Unsupported setting: " + key);
            validate(key, value);
        });
        try {
            String json = mapper.writeValueAsString(patch);
            // JSONB merge is performed by PostgreSQL inside the upsert. Concurrent
            // partial updates therefore preserve different keys instead of both
            // replacing the value read by an earlier request.
            String stored = jdbc.queryForObject("""
                    insert into settings(id, owner_id, namespace, setting_key, value_json)
                    values (?, ?, ?, ?, cast(? as jsonb))
                    on conflict (owner_id, namespace, setting_key)
                    do update set value_json = settings.value_json || excluded.value_json,
                                  updated_at = current_timestamp
                    returning value_json::text
                    """, String.class, UUID.randomUUID().toString(), ownerId, NAMESPACE, KEY, json);
            if (stored == null) throw new IllegalStateException("Settings update returned no value");
            return new UserSettingsResponse(merged(mapper.readValue(stored, new TypeReference<Map<String, Object>>() { })));
        } catch (JsonProcessingException ex) { throw new IllegalStateException("Could not persist user settings", ex); }
    }

    private static Map<String, Object> merged(Map<String, Object> current) { Map<String, Object> result = defaults(); result.putAll(current); return result; }
    private static Map<String, Object> defaults() {
        Map<String, Object> d = new LinkedHashMap<>(); d.put("themeMode", "system"); d.put("defaultCurrency", "INR"); d.put("dateFormat", "dd/MM/yyyy"); d.put("numberFormat", "decimal"); d.put("language", "en"); d.put("firstDayOfWeek", 1); d.put("financialYearStartMonth", 1); d.put("dashboardView", "overview"); d.put("transactionView", "list"); d.put("transactionSort", "date_desc"); d.put("decimalPrecision", 2); d.put("hideAmounts", false); d.put("confirmDestructiveActions", true); d.put("autoBackupEnabled", false); d.put("backupFrequency", "manual"); d.put("backupRetentionDays", 5); return d;
    }
    static void validate(String key, Object value) {
        if (value == null) throw new IllegalArgumentException("Setting cannot be null: " + key);
        switch (key) {
            case "themeMode" -> oneOf(key, value, Set.of("light", "dark", "system"));
            case "defaultCurrency" -> currency(value);
            case "dateFormat" -> oneOf(key, value, Set.of("dd/MM/yyyy", "MM/dd/yyyy", "yyyy-MM-dd"));
            case "numberFormat" -> oneOf(key, value, Set.of("decimal", "grouped"));
            case "language" -> oneOf(key, value, Set.of("en"));
            case "firstDayOfWeek" -> integerRange(key, value, 1, 7);
            case "financialYearStartMonth" -> integerRange(key, value, 1, 12);
            case "dashboardView" -> oneOf(key, value, Set.of("overview", "cash_flow"));
            case "transactionView" -> oneOf(key, value, Set.of("list", "calendar"));
            case "transactionSort" -> oneOf(key, value, Set.of("date_desc", "date_asc", "amount_desc", "amount_asc"));
            case "decimalPrecision" -> integerRange(key, value, 0, 6);
            case "hideAmounts", "confirmDestructiveActions", "autoBackupEnabled" -> {
                if (!(value instanceof Boolean)) throw new IllegalArgumentException(key + " must be a boolean");
            }
            case "backupFrequency" -> oneOf(key, value, Set.of("manual", "daily", "weekly"));
            case "backupRetentionDays" -> integerRange(key, value, 1, 100);
            default -> throw new IllegalArgumentException("Unsupported setting: " + key);
        }
    }

    private static void oneOf(String key, Object value, Set<String> allowed) {
        if (!(value instanceof String text) || !allowed.contains(text)) {
            throw new IllegalArgumentException("Invalid value for setting: " + key);
        }
    }

    private static void currency(Object value) {
        if (!(value instanceof String code) || !code.matches("[A-Z]{3}")) {
            throw new IllegalArgumentException("defaultCurrency must be an uppercase ISO currency code");
        }
        try {
            Currency.getInstance(code);
        } catch (IllegalArgumentException ex) {
            throw new IllegalArgumentException("Unsupported currency code", ex);
        }
    }

    private static void integerRange(String key, Object value, int min, int max) {
        if (!(value instanceof Number number)) throw new IllegalArgumentException(key + " must be an integer");
        try {
            int integer = new java.math.BigDecimal(number.toString()).intValueExact();
            if (integer < min || integer > max) throw new IllegalArgumentException("Invalid value for setting: " + key);
        } catch (NumberFormatException | ArithmeticException ex) {
            throw new IllegalArgumentException(key + " must be an integer in range " + min + ".." + max, ex);
        }
    }
}
