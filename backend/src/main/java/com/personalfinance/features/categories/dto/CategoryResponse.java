package com.personalfinance.features.categories.dto;

import com.personalfinance.features.categories.entity.CategoryType;

import java.time.Instant;

public record CategoryResponse(String id, String name, CategoryType type, String icon, String color,
                               String parentId, Instant createdAt, Instant updatedAt) { }
