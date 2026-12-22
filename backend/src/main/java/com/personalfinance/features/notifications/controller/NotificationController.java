package com.personalfinance.features.notifications.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.notifications.dto.NotificationPreferencesRequest;
import com.personalfinance.features.notifications.dto.NotificationPreferencesResponse;
import com.personalfinance.features.notifications.dto.NotificationResponse;
import com.personalfinance.features.notifications.service.NotificationService;
import com.personalfinance.features.notifications.service.NotificationSettingsService;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.Valid;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Sort;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/v1/notifications")
@SecurityRequirement(name = "bearerAuth")
public class NotificationController {
    private final NotificationService service;
    private final NotificationSettingsService settings;
    private final CurrentUserContext currentUserContext;

    public NotificationController(NotificationService service, NotificationSettingsService settings, CurrentUserContext currentUserContext) {
        this.service = service; this.settings = settings; this.currentUserContext = currentUserContext;
    }

    @GetMapping
    public ApiResponse<?> list(@RequestParam(defaultValue = "0") int page, @RequestParam(defaultValue = "20") int size) {
        if (page < 0 || size < 1 || size > 100) throw new IllegalArgumentException("Invalid pagination");
        return ApiResponse.ok("Notifications loaded", service.list(currentUserContext.requireCurrentPrincipalName(),
                PageRequest.of(page, size, Sort.by(Sort.Direction.DESC, "createdAt"))));
    }

    @GetMapping("/{id}")
    public ApiResponse<NotificationResponse> get(@PathVariable String id) { return ApiResponse.ok("Notification loaded", service.get(currentUserContext.requireCurrentPrincipalName(), id)); }
    @PatchMapping("/{id}/read")
    public ApiResponse<NotificationResponse> read(@PathVariable String id) { return ApiResponse.ok("Notification marked read", service.markRead(currentUserContext.requireCurrentPrincipalName(), id)); }
    @PostMapping("/read-all")
    public ApiResponse<Long> readAll() { return ApiResponse.ok("Notifications marked read", service.markAllRead(currentUserContext.requireCurrentPrincipalName())); }
    @DeleteMapping("/{id}")
    public ApiResponse<Void> delete(@PathVariable String id) { service.delete(currentUserContext.requireCurrentPrincipalName(), id); return ApiResponse.ok("Notification deleted", null); }
    @GetMapping("/unread-count")
    public ApiResponse<Long> unreadCount() { return ApiResponse.ok("Unread count loaded", service.unreadCount(currentUserContext.requireCurrentPrincipalName())); }
    @GetMapping("/preferences")
    public ApiResponse<NotificationPreferencesResponse> preferences() { return ApiResponse.ok("Notification preferences loaded", settings.get(currentUserContext.requireCurrentPrincipalName())); }
    @PutMapping("/preferences")
    public ApiResponse<NotificationPreferencesResponse> updatePreferences(@Valid @RequestBody NotificationPreferencesRequest request) { return ApiResponse.ok("Notification preferences updated", settings.update(currentUserContext.requireCurrentPrincipalName(), request)); }
}
