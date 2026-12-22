package com.personalfinance.features.authentication.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.authentication.dto.AuthResponse;
import com.personalfinance.features.authentication.dto.LoginRequest;
import com.personalfinance.features.authentication.dto.RefreshRequest;
import com.personalfinance.features.authentication.dto.RegisterRequest;
import com.personalfinance.features.authentication.service.AuthenticationService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/v1/auth")
public class AuthenticationController {
    private final AuthenticationService authenticationService;
    private final CurrentUserContext currentUserContext;

    public AuthenticationController(
            AuthenticationService authenticationService, CurrentUserContext currentUserContext) {
        this.authenticationService = authenticationService;
        this.currentUserContext = currentUserContext;
    }

    @PostMapping("/register")
    @Operation(summary = "Register a user and create the first authorized device session")
    public ResponseEntity<ApiResponse<AuthResponse>> register(@Valid @RequestBody RegisterRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(ApiResponse.ok("Registration successful", authenticationService.register(request)));
    }

    @PostMapping("/login")
    @Operation(summary = "Authenticate with email and password")
    public ApiResponse<AuthResponse> login(@Valid @RequestBody LoginRequest request) {
        return ApiResponse.ok("Login successful", authenticationService.login(request));
    }

    @PostMapping("/refresh")
    @Operation(summary = "Rotate a refresh token and issue a new access token")
    public ApiResponse<AuthResponse> refresh(@Valid @RequestBody RefreshRequest request) {
        return ApiResponse.ok("Token refreshed", authenticationService.refresh(request));
    }

    @PostMapping("/logout")
    @Operation(summary = "Revoke the current refresh token")
    @SecurityRequirement(name = "bearerAuth")
    public ApiResponse<Void> logout(@Valid @RequestBody RefreshRequest request) {
        String ownerId = currentUserContext.requireCurrentPrincipalName();
        authenticationService.logout(ownerId, request);
        return ApiResponse.ok("Logged out", null);
    }
}
