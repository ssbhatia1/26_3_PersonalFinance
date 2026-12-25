package com.personalfinance.features.accounts.dto;

import java.util.List;

public record AccountTypeInfo(
        String code,
        String displayName,
        String category,
        boolean liability,
        List<String> aliases
) {
}
