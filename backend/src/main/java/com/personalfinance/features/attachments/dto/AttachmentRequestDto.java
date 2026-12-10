package com.personalfinance.features.attachments.dto;

import jakarta.validation.constraints.NotBlank;
import lombok.Data;

@Data
public class AttachmentRequestDto {

    @NotBlank
    private String fileName;

    private String fileType;

    private Long fileSize;

    private String filePath;
}