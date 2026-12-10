package com.personalfinance.features.attachments.dto;

import jakarta.validation.constraints.*;
import lombok.Data;

@Data
public class AttachmentRequestDto {

    @NotBlank(message = "File name is required")
    private String fileName;

    @NotBlank(message = "File type is required")
    private String fileType;

    @NotNull(message = "File size is required")
    @Positive(message = "File size must be greater than zero")
    private Long fileSize;

    @NotBlank(message = "File path is required")
    private String filePath;
}