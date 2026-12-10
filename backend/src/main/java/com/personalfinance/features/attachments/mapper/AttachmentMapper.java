package com.personalfinance.features.attachments.mapper;

import com.personalfinance.features.attachments.dto.AttachmentRequestDto;
import com.personalfinance.features.attachments.dto.AttachmentResponseDto;
import com.personalfinance.features.attachments.entity.Attachment;

public class AttachmentMapper {

    private AttachmentMapper() {
    }

    public static Attachment toEntity(
            AttachmentRequestDto dto) {

        return Attachment.builder()
                .fileName(dto.getFileName())
                .fileType(dto.getFileType())
                .fileSize(dto.getFileSize())
                .filePath(dto.getFilePath())
                .build();
    }

    public static AttachmentResponseDto toDto(
            Attachment attachment) {

        return AttachmentResponseDto.builder()
                .id(attachment.getId())
                .fileName(attachment.getFileName())
                .fileType(attachment.getFileType())
                .fileSize(attachment.getFileSize())
                .filePath(attachment.getFilePath())
                .build();
    }
}