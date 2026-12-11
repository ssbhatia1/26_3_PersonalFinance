package com.personalfinance.features.categories.dto;

import com.personalfinance.features.categories.entity.CategoryType;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

public record CreateCategoryRequest(
        @NotBlank @Size(max = 120) String name,
        @NotNull CategoryType type,
        @NotBlank @Size(max = 80) String icon,
        @NotBlank @Size(max = 16) String color,
        @Size(max = 128) String parentId
) { }
