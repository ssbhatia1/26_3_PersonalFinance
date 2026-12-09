package com.personalfinance.features.users.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.users.dto.UpdateProfileRequest;
import com.personalfinance.features.users.dto.UserProfileResponse;
import com.personalfinance.features.users.service.UserProfileService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/v1/users/me")
@SecurityRequirement(name = "bearerAuth")
public class UserProfileController {
    private final UserProfileService profileService;
    private final CurrentUserContext currentUserContext;

    public UserProfileController(UserProfileService profileService, CurrentUserContext currentUserContext) {
        this.profileService = profileService;
        this.currentUserContext = currentUserContext;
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
}
