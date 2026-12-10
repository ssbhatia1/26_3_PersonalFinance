package com.personalfinance.features.attachments.service;

import com.personalfinance.features.attachments.dto.AttachmentRequestDto;
import com.personalfinance.features.attachments.dto.AttachmentResponseDto;

import java.util.List;

public interface AttachmentService {

    AttachmentResponseDto create(
            AttachmentRequestDto request);

    AttachmentResponseDto getById(Long id);

    List<AttachmentResponseDto> getAll();

    AttachmentResponseDto update(
            Long id,
            AttachmentRequestDto request);

    void delete(Long id);
}