package com.personalfinance.features.backup.provider;

public class CloudBackupBlockedException extends RuntimeException {
    private final String code;

    public CloudBackupBlockedException(String code, String message) {
        super(message);
        this.code = code;
    }

    public String getCode() {
        return code;
    }
}
