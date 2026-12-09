package com.personalfinance.common.exception;

public class AuthenticationFailureException extends RuntimeException {
    public AuthenticationFailureException() {
        super("Authentication failed");
    }
}
