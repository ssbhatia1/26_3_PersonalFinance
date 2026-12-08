package com.personalfinance.common;

import com.personalfinance.common.response.ApiErrorResponse;
import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.util.SyncConstants;
import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

class ApiResponseTest {

    @Test
    void okResponsePopulatesTimestampAndPayload() {
        ApiResponse<String> response = ApiResponse.ok("OK", "ready");
        assertTrue(response.success());
        assertEquals("OK", response.message());
        assertEquals("ready", response.data());
        assertNotNull(response.timestamp());
    }

    @Test
    void errorResponsePopulatesStatusAndCode() {
        ApiErrorResponse error = ApiErrorResponse.of(400, "VALIDATION_ERROR", "Invalid input", "/api/v1/test");
        assertEquals(400, error.status());
        assertEquals("VALIDATION_ERROR", error.code());
        assertEquals("Invalid input", error.message());
        assertEquals("/api/v1/test", error.path());
        assertNotNull(error.timestamp());
    }

    @Test
    void syncConstantsExposeApiPrefix() {
        assertEquals("/api/v1", SyncConstants.API_V1_PREFIX);
    }
}
