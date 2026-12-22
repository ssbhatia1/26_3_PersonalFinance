package com.personalfinance.features.notifications;

import com.personalfinance.features.notifications.dto.NotificationPreferencesResponse;
import com.personalfinance.features.notifications.entity.NotificationEntity;
import com.personalfinance.features.notifications.entity.NotificationType;
import com.personalfinance.features.notifications.repository.NotificationRepository;
import com.personalfinance.features.notifications.service.NotificationService;
import com.personalfinance.features.notifications.service.NotificationSettingsService;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.time.Instant;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class NotificationServiceTest {
    @Mock NotificationRepository repository;
    @Mock NotificationSettingsService settings;
    @InjectMocks NotificationService service;

    @Test
    void createsNotificationWithStableSourceEventOnlyOnce() {
        when(settings.get("owner")).thenReturn(enabledPreferences());
        when(repository.findByOwnerIdAndSourceEventId("owner", "budget:1:80")).thenReturn(Optional.empty());
        NotificationEntity saved = new NotificationEntity("notification", "owner", NotificationType.BUDGET,
                "Budget alert", "Budget is near its limit", "budget:1:80", Instant.now());
        when(repository.save(any())).thenReturn(saved);

        var result = service.createIfEnabled("owner", NotificationType.BUDGET, "Budget alert",
                "Budget is near its limit", "budget:1:80", Instant.now());

        assertThat(result.id()).isEqualTo("notification");
        verify(repository).save(any(NotificationEntity.class));
    }

    @Test
    void disabledCategoryDoesNotPersistNotification() {
        when(settings.get("owner")).thenReturn(new NotificationPreferencesResponse(true, false, true, true, true, true, true, true, null, null, "local"));

        assertThat(service.createIfEnabled("owner", NotificationType.BUDGET, "Budget alert", "body", "event", Instant.now())).isNull();
        verify(repository, never()).save(any());
    }

    @Test
    void duplicateSourceEventReturnsExistingNotification() {
        when(settings.get("owner")).thenReturn(enabledPreferences());
        NotificationEntity existing = new NotificationEntity("existing", "owner", NotificationType.SYSTEM,
                "Backup", "Complete", "backup:1", Instant.now());
        when(repository.findByOwnerIdAndSourceEventId("owner", "backup:1")).thenReturn(Optional.of(existing));

        var result = service.createIfEnabled("owner", NotificationType.SYSTEM, "Backup", "Complete", "backup:1", Instant.now());

        assertThat(result.id()).isEqualTo("existing");
        verify(repository, never()).save(any());
    }

    private static NotificationPreferencesResponse enabledPreferences() {
        return new NotificationPreferencesResponse(true, true, true, true, true, true, true, true, null, null, "local");
    }
}
