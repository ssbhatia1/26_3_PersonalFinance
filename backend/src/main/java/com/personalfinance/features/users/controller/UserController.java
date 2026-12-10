package com.personalfinance.features.users.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.features.users.dto.UserRequestDto;
import com.personalfinance.features.users.dto.UserResponseDto;
import com.personalfinance.features.users.service.UserService;

import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/v1/users")
@RequiredArgsConstructor
public class UserController {

    private final UserService userService;


    // CREATE USER

    @PostMapping
    public ResponseEntity<ApiResponse<UserResponseDto>> create(
            @Valid @RequestBody UserRequestDto request) {

        UserResponseDto created =
                userService.create(request);

        return ResponseEntity
                .status(HttpStatus.CREATED)
                .body(ApiResponse.ok(
                        "User created successfully",
                        created));
    }


    // GET USER BY ID

    @GetMapping("/{id}")
    public ApiResponse<UserResponseDto> getById(
            @PathVariable Long id) {

        return ApiResponse.ok(
                "User retrieved successfully",
                userService.getById(id));
    }


    // GET ALL USERS

    @GetMapping
    public ApiResponse<List<UserResponseDto>> getAll() {

        return ApiResponse.ok(
                "Users retrieved successfully",
                userService.getAll());
    }


    // UPDATE USER

    @PutMapping("/{id}")
    public ApiResponse<UserResponseDto> update(
            @PathVariable Long id,
            @Valid @RequestBody UserRequestDto request) {

        return ApiResponse.ok(
                "User updated successfully",
                userService.update(id, request));
    }


    // DELETE USER

    @DeleteMapping("/{id}")
    public ResponseEntity<ApiResponse<Void>> delete(
            @PathVariable Long id) {

        userService.delete(id);

        return ResponseEntity.ok(
                ApiResponse.ok(
                        "User deleted successfully",
                        null));
    }
}