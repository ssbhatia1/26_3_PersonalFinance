package com.personalfinance.features.accounts.validation;

import com.personalfinance.features.accounts.repository.AccountRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

@Component
@RequiredArgsConstructor
public class AccountValidator {

    private final AccountRepository repository;

    public void validateAccountName(String name) {
        if (repository.existsByAccountName(name)) {
            throw new IllegalArgumentException("Account already exists: " + name);
        }
    }
}