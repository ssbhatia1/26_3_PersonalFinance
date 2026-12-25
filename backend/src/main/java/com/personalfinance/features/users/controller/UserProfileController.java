package com.personalfinance.features.users.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.users.dto.UpdateProfileRequest;
import com.personalfinance.features.users.dto.UserProfileResponse;
import com.personalfinance.features.users.service.UserProfileService;
import com.personalfinance.features.users.service.UserSettingsService;
import com.personalfinance.features.users.dto.UpdateUserSettingsRequest;
import com.personalfinance.features.users.dto.UserSettingsResponse;
import com.personalfinance.features.users.dto.ChangePasswordRequest;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/v1/users/me")
@SecurityRequirement(name = "bearerAuth")
public class UserProfileController {
    private final UserProfileService profileService;
    private final CurrentUserContext currentUserContext;
    private final UserSettingsService settingsService;

    public UserProfileController(UserProfileService profileService, CurrentUserContext currentUserContext, UserSettingsService settingsService) {
        this.profileService = profileService; this.currentUserContext = currentUserContext; this.settingsService = settingsService;
    }

    @GetMapping
    @Operation(summary = "Get the authenticated user's profile")
    public ApiResponse<UserProfileResponse> get() {
        return ApiResponse.ok("Profile loaded", profileService.get(currentUserContext.requireCurrentPrincipalName()));
    }

    @PutMapping
    @Operation(summary = "Update the authenticated user's profile")
    public ApiResponse<UserProfileResponse> update(@Valid @RequestBody UpdateProfileRequest request) {
        return ApiResponse.ok("Profile updated",
                profileService.update(currentUserContext.requireCurrentPrincipalName(), request));
    }

    @PostMapping("/password")
    public ApiResponse<Void> changePassword(@Valid @RequestBody ChangePasswordRequest request) {
        profileService.changePassword(currentUserContext.requireCurrentPrincipalName(), request);
        return ApiResponse.ok("Password updated; active refresh sessions were revoked", null);
    }

    @GetMapping("/settings")
    public ApiResponse<UserSettingsResponse> settings() { return ApiResponse.ok("Settings loaded", settingsService.get(currentUserContext.requireCurrentPrincipalName())); }

    @PutMapping("/settings")
    public ApiResponse<UserSettingsResponse> updateSettings(@Valid @RequestBody UpdateUserSettingsRequest request) {
        return ApiResponse.ok("Settings updated", settingsService.update(currentUserContext.requireCurrentPrincipalName(), request));
    }
}
