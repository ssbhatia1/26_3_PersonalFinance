package com.personalfinance.features.users.service;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.features.users.dto.UpdateUserSettingsRequest;
import org.junit.jupiter.api.Test;
import org.springframework.jdbc.core.JdbcTemplate;

import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.contains;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

class UserSettingsServiceTest {
    @Test
    void validatesEverySupportedSettingTypeAndRange() {
        UserSettingsService.validate("themeMode", "system");
        UserSettingsService.validate("defaultCurrency", "INR");
        UserSettingsService.validate("firstDayOfWeek", 7);
        UserSettingsService.validate("decimalPrecision", 6);
        UserSettingsService.validate("hideAmounts", true);

        assertThatThrownBy(() -> UserSettingsService.validate("numberFormat", "scientific"))
                .isInstanceOf(IllegalArgumentException.class);
        assertThatThrownBy(() -> UserSettingsService.validate("hideAmounts", "true"))
                .isInstanceOf(IllegalArgumentException.class);
        assertThatThrownBy(() -> UserSettingsService.validate("firstDayOfWeek", 1.5))
                .isInstanceOf(IllegalArgumentException.class);
        assertThatThrownBy(() -> UserSettingsService.validate("backupRetentionDays", 101))
                .isInstanceOf(IllegalArgumentException.class);
        assertThatThrownBy(() -> UserSettingsService.validate("defaultCurrency", "ZZZ"))
                .isInstanceOf(IllegalArgumentException.class);
        assertThatThrownBy(() -> UserSettingsService.validate("themeMode", null))
                .isInstanceOf(IllegalArgumentException.class);
        assertThatThrownBy(() -> UserSettingsService.validate("unknown", "value"))
                .isInstanceOf(IllegalArgumentException.class);
    }

    @Test
    void updatesByAuthenticatedOwnerUsingAtomicJsonbMergeUpsert() {
        JdbcTemplate jdbc = mock(JdbcTemplate.class);
        when(jdbc.queryForObject(anyString(), eq(String.class), any(Object[].class)))
                .thenReturn("{\"themeMode\":\"dark\"}");
        UserSettingsService service = new UserSettingsService(jdbc, new ObjectMapper());

        var response = service.update("backend-owner", new UpdateUserSettingsRequest(Map.of("themeMode", "dark")));

        assertThat(response.values()).containsEntry("themeMode", "dark");
        assertThat(response.values()).containsEntry("defaultCurrency", "INR");
        verify(jdbc).queryForObject(contains("settings.value_json || excluded.value_json"), eq(String.class), any(Object[].class));
    }

    @Test
    void rejectsEmptyUpdatesBeforePersistence() {
        JdbcTemplate jdbc = mock(JdbcTemplate.class);
        UserSettingsService service = new UserSettingsService(jdbc, new ObjectMapper());

        assertThatThrownBy(() -> service.update("backend-owner", new UpdateUserSettingsRequest(Map.of())))
                .isInstanceOf(IllegalArgumentException.class);
    }
}
