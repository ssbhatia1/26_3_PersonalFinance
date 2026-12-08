package com.personalfinance.common.exception;

/**
 * Thrown when an owner-scoped domain entity cannot be located.
 */
public class ResourceNotFoundException extends RuntimeException {

    public ResourceNotFoundException(String message) {
        super(message);
    }
}
