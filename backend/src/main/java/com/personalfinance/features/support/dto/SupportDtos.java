package com.personalfinance.features.support.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

import java.time.Instant;
import java.util.Map;

public final class SupportDtos {
    private SupportDtos() { }

    public record CreateSupportRequest(
            @NotBlank @Size(max = 160) String subject,
            @NotBlank
            @Pattern(regexp = "bug_report|data_recovery|billing_inquiry|feature_feedback|other",
                    message = "Invalid support category")
            String category,
            @NotBlank @Size(max = 5000) String description,
            boolean includeSanitizedDiagnostics
    ) { }

    public record UpdateSupportStatusRequest(
            @NotBlank
            @Pattern(regexp = "local_draft|ready_to_export|exported_for_support",
                    message = "Invalid support request status")
            String status
    ) { }

    public record SupportRequestResponse(
            String id,
            String subject,
            String category,
            String description,
            String status,
            boolean includeSanitizedDiagnostics,
            String diagnosticSnapshotJson,
            Instant createdAt,
            Instant updatedAt
    ) { }

    public record DataIntegrityDiagnosticsResponse(
            Instant generatedAtUtc,
            long activeAccountCount,
            long activeTransactionCount,
            long activeCategoryCount,
            long activeBudgetCount,
            Map<String, Boolean> redactionGuarantees,
            String helpdeskStatusNotice
    ) { }
}
