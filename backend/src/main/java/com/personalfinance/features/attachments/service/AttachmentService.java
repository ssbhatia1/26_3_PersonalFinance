package com.personalfinance.features.attachments.service;

import com.personalfinance.features.attachments.dto.*;

import java.util.List;

public interface AttachmentService {

    AttachmentResponseDto create(
            AttachmentRequestDto request);

    AttachmentResponseDto getById(Long id);

    List<AttachmentResponseDto> getAll();

    void delete(Long id);
}