package com.personalfinance.features.authentication.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

public record DeviceRequest(
        @NotBlank @Size(max = 128) String deviceId,
        @NotBlank @Pattern(regexp = "android|ios|windows|macos|linux|web|other") String platform,
        @Size(max = 120) String displayName
) {
}
