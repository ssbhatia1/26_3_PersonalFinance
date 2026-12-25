package com.personalfinance.features.users.dto;

import com.fasterxml.jackson.databind.JsonNode;

/** Null means omitted; an explicit JSON null is represented by NullNode and rejected. */
public record UpdateProfileRequest(JsonNode fullName, JsonNode email, JsonNode username) {
}
