package com.personalfinance.features.accounts.dto;

import com.personalfinance.features.accounts.entity.AccountStatus;
import jakarta.validation.constraints.NotNull;

public record UpdateAccountStatusRequest(
        @NotNull AccountStatus status
) {
}
