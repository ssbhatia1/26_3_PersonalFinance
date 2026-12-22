package com.personalfinance.features.authentication.dto;

import java.time.Instant;

public record AuthResponse(
        String accessToken,
        String refreshToken,
        String tokenType,
        Instant accessTokenExpiresAt,
        UserSummary user
) {
    public record UserSummary(String id, String email, String fullName) {
    }
}
