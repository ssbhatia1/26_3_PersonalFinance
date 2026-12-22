package com.personalfinance.features.users.dto;

import jakarta.validation.constraints.NotEmpty;
import java.util.Map;

public record UpdateUserSettingsRequest(@NotEmpty Map<String, Object> values) { }
