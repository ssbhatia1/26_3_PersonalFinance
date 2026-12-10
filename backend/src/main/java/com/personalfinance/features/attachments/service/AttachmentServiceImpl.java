package com.personalfinance.features.attachments.service;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.attachments.dto.AttachmentRequestDto;
import com.personalfinance.features.attachments.dto.AttachmentResponseDto;
import com.personalfinance.features.attachments.entity.Attachment;
import com.personalfinance.features.attachments.mapper.AttachmentMapper;
import com.personalfinance.features.attachments.repository.AttachmentRepository;
import com.personalfinance.features.attachments.validation.AttachmentValidator;

import lombok.RequiredArgsConstructor;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

@Service
@RequiredArgsConstructor
@Transactional
public class AttachmentServiceImpl
        implements AttachmentService {

    private final AttachmentRepository repository;

    private final AttachmentValidator validator;


    // CREATE ATTACHMENT

    @Override
    public AttachmentResponseDto create(
            AttachmentRequestDto request) {

        validator.validate(
                request.getFileSize(),
                request.getFileType());

        Attachment attachment =
                AttachmentMapper.toEntity(request);

        Attachment savedAttachment =
                repository.save(attachment);

        return AttachmentMapper.toDto(savedAttachment);
    }


    // GET ATTACHMENT BY ID

    @Override
    @Transactional(readOnly = true)
    public AttachmentResponseDto getById(Long id) {

        Attachment attachment = repository.findById(id)
                .orElseThrow(() ->
                        new ResourceNotFoundException(
                                "Attachment not found: " + id));

        return AttachmentMapper.toDto(attachment);
    }


    // GET ALL ATTACHMENTS

    @Override
    @Transactional(readOnly = true)
    public List<AttachmentResponseDto> getAll() {

        return repository.findAll()
                .stream()
                .map(AttachmentMapper::toDto)
                .toList();
    }


    // UPDATE ATTACHMENT

    @Override
    public AttachmentResponseDto update(
            Long id,
            AttachmentRequestDto request) {

        Attachment attachment = repository.findById(id)
                .orElseThrow(() ->
                        new ResourceNotFoundException(
                                "Attachment not found: " + id));

        validator.validate(
                request.getFileSize(),
                request.getFileType());

        attachment.setFileName(request.getFileName());

        attachment.setFileType(request.getFileType());

        attachment.setFileSize(request.getFileSize());

        attachment.setFilePath(request.getFilePath());

        Attachment updatedAttachment =
                repository.save(attachment);

        return AttachmentMapper.toDto(updatedAttachment);
    }


    // DELETE ATTACHMENT

    @Override
    public void delete(Long id) {

        Attachment attachment = repository.findById(id)
                .orElseThrow(() ->
                        new ResourceNotFoundException(
                                "Attachment not found: " + id));

        repository.delete(attachment);
    }
}