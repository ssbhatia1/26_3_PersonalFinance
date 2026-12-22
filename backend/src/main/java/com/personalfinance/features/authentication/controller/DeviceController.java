package com.personalfinance.features.authentication.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.authentication.dto.DeviceResponse;
import com.personalfinance.features.authentication.service.DeviceManagementService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/v1/devices")
@SecurityRequirement(name = "bearerAuth")
public class DeviceController {
    private final DeviceManagementService deviceService;
    private final CurrentUserContext currentUserContext;

    public DeviceController(DeviceManagementService deviceService, CurrentUserContext currentUserContext) {
        this.deviceService = deviceService;
        this.currentUserContext = currentUserContext;
    }

    @GetMapping
    @Operation(summary = "List devices belonging to the authenticated user")
    public ApiResponse<List<DeviceResponse>> list() {
        return ApiResponse.ok("Devices loaded", deviceService.list(currentUserContext.requireCurrentPrincipalName()));
    }

    @DeleteMapping("/{deviceId}")
    @Operation(summary = "Revoke a device and its active refresh tokens")
    public ApiResponse<Void> revoke(@PathVariable String deviceId) {
        deviceService.revoke(currentUserContext.requireCurrentPrincipalName(), deviceId);
        return ApiResponse.ok("Device revoked", null);
    }
}
