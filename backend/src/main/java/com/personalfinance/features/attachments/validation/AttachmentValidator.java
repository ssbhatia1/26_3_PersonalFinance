package com.personalfinance.features.attachments.validation;

import org.springframework.stereotype.Component;

import java.util.Set;

@Component
public class AttachmentValidator {

    private static final long MAX_FILE_SIZE = 10000000L;

    private static final Set<String> ALLOWED_FILE_TYPES =
            Set.of(
                    "application/pdf",
                    "image/jpeg",
                    "image/png"
            );

    public void validate(Long fileSize, String fileType) {

        if (fileSize == null || fileSize <= 0) {

            throw new IllegalArgumentException(
                    "Invalid file size");
        }

        if (fileSize > MAX_FILE_SIZE) {

            throw new IllegalArgumentException(
                    "File size must not exceed 10 MB");
        }

        if (fileType == null ||
                !ALLOWED_FILE_TYPES.contains(fileType)) {

            throw new IllegalArgumentException(
                    "Only PDF, JPG and PNG files are allowed");
        }
    }
}