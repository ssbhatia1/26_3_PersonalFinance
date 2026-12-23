package com.personalfinance.features.categories.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.categories.dto.CategoryResponse;
import com.personalfinance.features.categories.dto.CreateCategoryRequest;
import com.personalfinance.features.categories.dto.UpdateCategoryRequest;
import com.personalfinance.features.categories.service.CategoryService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/v1/categories")
@SecurityRequirement(name = "bearerAuth")
public class CategoryController {
    private final CategoryService categoryService;
    private final CurrentUserContext currentUserContext;

    public CategoryController(CategoryService categoryService, CurrentUserContext currentUserContext) {
        this.categoryService = categoryService;
        this.currentUserContext = currentUserContext;
    }

    @PostMapping
    @Operation(summary = "Create a category for the authenticated user")
    public ResponseEntity<ApiResponse<CategoryResponse>> create(@Valid @RequestBody CreateCategoryRequest request,
            @RequestHeader(value = "Idempotency-Key", required = false) String idempotencyKey) {
        String ownerId = currentUserContext.requireCurrentPrincipalName();
        CategoryResponse category = idempotencyKey == null
                ? categoryService.create(ownerId, request)
                : categoryService.create(ownerId, request, idempotencyKey);
        return ResponseEntity.status(HttpStatus.CREATED).body(ApiResponse.ok("Category created",
                category));
    }

    @GetMapping
    public ApiResponse<List<CategoryResponse>> list() {
        return ApiResponse.ok("Categories loaded",
                categoryService.list(currentUserContext.requireCurrentPrincipalName()));
    }

    @GetMapping("/{id}")
    public ApiResponse<CategoryResponse> get(@PathVariable String id) {
        return ApiResponse.ok("Category loaded",
                categoryService.get(currentUserContext.requireCurrentPrincipalName(), id));
    }

    @PutMapping("/{id}")
    public ApiResponse<CategoryResponse> update(@PathVariable String id,
                                                  @Valid @RequestBody UpdateCategoryRequest request) {
        return ApiResponse.ok("Category updated",
                categoryService.update(currentUserContext.requireCurrentPrincipalName(), id, request));
    }

    @DeleteMapping("/{id}")
    public ApiResponse<Void> delete(@PathVariable String id) {
        categoryService.delete(currentUserContext.requireCurrentPrincipalName(), id);
        return ApiResponse.ok("Category deleted", null);
    }
}
