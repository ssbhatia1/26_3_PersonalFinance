package com.personalfinance.features.assistant.provider;

public class AiProviderBlockedException extends RuntimeException {
    private final String code;

    public AiProviderBlockedException(String code, String message) {
        super(message);
        this.code = code;
    }

    public String getCode() {
        return code;
    }
}
