package com.personalfinance.features.users.dto;

import java.time.Instant;

public record UserProfileResponse(String id, String email, String username, String fullName, Instant createdAt) {
}
