package com.personalfinance.features.attachments.validation;

import org.springframework.stereotype.Component;

@Component
public class AttachmentValidator {

    public void validate(Long fileSize) {

        if (fileSize != null && fileSize > 10000000) {

            throw new RuntimeException(
                    "File size exceeds limit");
        }
    }
}