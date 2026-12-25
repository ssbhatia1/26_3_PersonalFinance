package com.personalfinance.features.accounts.dto;

import java.util.List;

public record AccountPageResponse(
        List<AccountResponse> items,
        int page,
        int size,
        long totalElements,
        int totalPages,
        boolean hasNext
) {
}
