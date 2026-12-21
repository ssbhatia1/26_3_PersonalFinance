package com.personalfinance.features.synchronization.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.synchronization.dto.SyncPullResponse;
import com.personalfinance.features.synchronization.dto.SyncAcknowledgeRequest;
import com.personalfinance.features.synchronization.dto.SyncPushRequest;
import com.personalfinance.features.synchronization.dto.SyncPushResponse;
import com.personalfinance.features.synchronization.service.SyncService;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/v1/sync")
public class SyncController {
    private final SyncService service;
    private final CurrentUserContext currentUser;

    public SyncController(SyncService service, CurrentUserContext currentUser) { this.service = service; this.currentUser = currentUser; }

    @PostMapping("/push")
    public ApiResponse<SyncPushResponse> push(@RequestHeader("X-Device-Id") String deviceId, @Valid @RequestBody SyncPushRequest request) {
        return ApiResponse.ok("Sync push processed", service.push(currentUser.requireCurrentPrincipalName(), deviceId, request));
    }

    @GetMapping("/pull")
    public ApiResponse<SyncPullResponse> pull(
            @RequestHeader(value = "X-Device-Id", required = false) String deviceId,
            @RequestParam(defaultValue = "0") long cursor,
            @RequestParam(defaultValue = "100") int limit) {
        return ApiResponse.ok("Sync changes loaded",
                service.pull(currentUser.requireCurrentPrincipalName(), deviceId, cursor, limit));
    }

    @GetMapping("/status")
    public ApiResponse<java.util.Map<String, Object>> status(@RequestHeader("X-Device-Id") String deviceId) {
        return ApiResponse.ok("Sync status loaded", service.status(currentUser.requireCurrentPrincipalName(), deviceId));
    }

    @PostMapping("/acknowledge")
    public ApiResponse<java.util.Map<String, Object>> acknowledge(@RequestHeader("X-Device-Id") String deviceId,
                                                                    @Valid @RequestBody SyncAcknowledgeRequest request) {
        return ApiResponse.ok("Sync cursor acknowledged", service.acknowledge(currentUser.requireCurrentPrincipalName(), deviceId, request.cursor()));
    }
}
