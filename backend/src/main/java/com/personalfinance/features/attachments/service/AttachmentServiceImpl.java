package com.personalfinance.features.attachments.service;

import com.personalfinance.features.attachments.dto.*;
import com.personalfinance.features.attachments.entity.Attachment;
import com.personalfinance.features.attachments.mapper.AttachmentMapper;
import com.personalfinance.features.attachments.repository.AttachmentRepository;
import com.personalfinance.features.attachments.validation.AttachmentValidator;
import com.personalfinance.common.exception.ResourceNotFoundException;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

import java.util.List;

@Service
@RequiredArgsConstructor
public class AttachmentServiceImpl
        implements AttachmentService {

    private final AttachmentRepository repository;
    private final AttachmentValidator validator;

    @Override
    public AttachmentResponseDto create(
            AttachmentRequestDto request) {

        validator.validate(
                request.getFileSize());

        Attachment attachment =
                AttachmentMapper.toEntity(request);

        attachment = repository.save(attachment);

        return AttachmentMapper.toDto(
                attachment);
    }

    @Override
    public AttachmentResponseDto getById(Long id) {

        Attachment attachment =
                repository.findById(id)
                        .orElseThrow(() ->
                                new ResourceNotFoundException(
                                        "Attachment not found: " + id));

        return AttachmentMapper.toDto(
                attachment);
    }

    @Override
    public List<AttachmentResponseDto> getAll() {

        return repository.findAll()
                .stream()
                .map(AttachmentMapper::toDto)
                .toList();
    }

    @Override
    public void delete(Long id) {

        repository.deleteById(id);
    }
}