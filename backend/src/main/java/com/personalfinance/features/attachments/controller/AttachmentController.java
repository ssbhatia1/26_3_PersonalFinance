package com.personalfinance.features.attachments.controller;

import com.personalfinance.features.attachments.dto.*;
import com.personalfinance.features.attachments.service.AttachmentService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/attachments")
@RequiredArgsConstructor
public class AttachmentController {

    private final AttachmentService service;

    @PostMapping
    public AttachmentResponseDto create(
            @Valid @RequestBody
            AttachmentRequestDto request) {

        return service.create(request);
    }

    @GetMapping("/{id}")
    public AttachmentResponseDto getById(
            @PathVariable Long id) {

        return service.getById(id);
    }

    @GetMapping
    public List<AttachmentResponseDto> getAll() {

        return service.getAll();
    }

    @DeleteMapping("/{id}")
    public void delete(
            @PathVariable Long id) {

        service.delete(id);
    }
}