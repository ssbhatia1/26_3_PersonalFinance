package com.personalfinance.common.security;

import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.stereotype.Component;
import com.personalfinance.common.exception.AuthenticationFailureException;

import java.util.Optional;

/**
 * Resolves the authenticated principal identifier strictly from the server-side Spring SecurityContext.
 */
@Component
public class CurrentUserContext {

    public Optional<String> getCurrentPrincipalName() {
        Authentication authentication = SecurityContextHolder.getContext().getAuthentication();
        if (authentication == null || !authentication.isAuthenticated()) {
            return Optional.empty();
        }
        return Optional.ofNullable(authentication.getName());
    }

    public String requireCurrentPrincipalName() {
        return getCurrentPrincipalName().filter(name -> !name.isBlank())
                .orElseThrow(AuthenticationFailureException::new);
    }
}
