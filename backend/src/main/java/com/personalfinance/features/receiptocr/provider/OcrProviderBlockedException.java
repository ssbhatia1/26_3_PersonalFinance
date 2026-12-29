package com.personalfinance.features.receiptocr.provider;

public class OcrProviderBlockedException extends RuntimeException {
    private final String errorCode;

    public OcrProviderBlockedException(String errorCode, String message) {
        super(message);
        this.errorCode = errorCode;
    }

    public String getErrorCode() {
        return errorCode;
    }
}
