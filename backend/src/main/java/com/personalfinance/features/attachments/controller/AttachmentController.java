package com.personalfinance.features.attachments.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.features.attachments.dto.AttachmentRequestDto;
import com.personalfinance.features.attachments.dto.AttachmentResponseDto;
import com.personalfinance.features.attachments.service.AttachmentService;

import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/v1/attachments")
@RequiredArgsConstructor
public class AttachmentController {

    private final AttachmentService service;


    // CREATE ATTACHMENT

    @PostMapping
    public ResponseEntity<ApiResponse<AttachmentResponseDto>> create(
            @Valid @RequestBody AttachmentRequestDto request) {

        AttachmentResponseDto response =
                service.create(request);

        return ResponseEntity
                .status(HttpStatus.CREATED)
                .body(ApiResponse.ok(
                        "Attachment created successfully",
                        response));
    }


    // GET ATTACHMENT BY ID

    @GetMapping("/{id}")
    public ApiResponse<AttachmentResponseDto> getById(
            @PathVariable Long id) {

        return ApiResponse.ok(
                "Attachment retrieved successfully",
                service.getById(id));
    }


    // GET ALL ATTACHMENTS

    @GetMapping
    public ApiResponse<List<AttachmentResponseDto>> getAll() {

        return ApiResponse.ok(
                "Attachments retrieved successfully",
                service.getAll());
    }


    // UPDATE ATTACHMENT

    @PutMapping("/{id}")
    public ApiResponse<AttachmentResponseDto> update(
            @PathVariable Long id,
            @Valid @RequestBody AttachmentRequestDto request) {

        return ApiResponse.ok(
                "Attachment updated successfully",
                service.update(id, request));
    }


    // DELETE ATTACHMENT

    @DeleteMapping("/{id}")
    public ApiResponse<Void> delete(
            @PathVariable Long id) {

        service.delete(id);

        return ApiResponse.ok(
                "Attachment deleted successfully",
                null);
    }
}