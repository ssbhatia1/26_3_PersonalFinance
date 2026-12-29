package com.personalfinance.features.support.dto;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.util.List;
import java.util.Map;

public final class HelpdeskDtos {
    private HelpdeskDtos() { }

    public record CreateTicketRequest(
            @NotBlank @Size(max = 160) String subject,
            @NotBlank @Size(max = 32) String category,
            @NotBlank @Size(max = 10000) String message,
            boolean includeSanitizedDiagnostics,
            Map<String, Object> diagnostics
    ) { }

    public record ReplyRequest(@NotBlank @Size(max = 10000) String message) { }

    public record AgentMessageRequest(
            @NotBlank @Size(max = 10000) String message,
            @NotNull String visibility
    ) { }

    public record UpdateTicketRequest(
            String status,
            String priority,
            String category,
            String assignedAgentId
    ) { }

    public record TicketSummary(
            String id, String subject, String category, String priority, String status,
            String assignedAgentId, Instant createdAt, Instant updatedAt,
            Instant firstResponseDueAt, Instant resolutionDueAt, boolean firstResponseOverdue,
            boolean resolutionOverdue
    ) { }

    public record TicketMessage(
            String id, String authorUserId, String visibility, String body, Instant createdAt
    ) { }

    public record TicketActivity(
            String id, String actorUserId, String eventType, String fromValue,
            String toValue, Instant createdAt
    ) { }

    public record TicketAttachment(
            String id, String fileName, String contentType, long fileSize,
            String checksumSha256, String uploaderUserId, Instant uploadedAt
    ) { }

    public record TicketDetails(
            TicketSummary ticket, List<TicketMessage> messages, List<TicketActivity> activity,
            List<TicketAttachment> attachments, Map<String, Object> diagnostics
    ) { }

    public record TicketPage(
            List<TicketSummary> content, int page, int size, long totalElements, int totalPages
    ) { }

    public record Category(String key, String label, boolean active) { }

    public record SlaPolicy(
            String priority, int firstResponseMinutes, int resolutionMinutes,
            String timezoneId, LocalTime businessStart, LocalTime businessEnd,
            int businessDaysMask, int escalationAfterMinutes, String escalationTargetAgentId
    ) { }

    public record UpdateSlaPolicyRequest(
            @Min(1) @Max(525600) int firstResponseMinutes,
            @Min(1) @Max(525600) int resolutionMinutes,
            @NotBlank @Size(max = 64) String timezoneId,
            @NotNull LocalTime businessStart,
            @NotNull LocalTime businessEnd,
            @Min(1) @Max(127) int businessDaysMask,
            @Min(0) @Max(525600) int escalationAfterMinutes,
            String escalationTargetAgentId
    ) { }

    public record EscalationRule(
            String priority, int level, int overdueBusinessMinutes,
            String targetAgentId, boolean enabled
    ) { }

    public record EscalationRuleRequest(
            @Min(0) @Max(525600) int overdueBusinessMinutes,
            String targetAgentId,
            boolean enabled
    ) { }

    public record Holiday(String date, String name) { }

    public record CategoryRequest(
            @NotBlank @Pattern(regexp = "[a-z][a-z0-9_]{1,31}") String key,
            @NotBlank @Size(max = 80) String label,
            boolean active
    ) { }

    public record AgentRequest(
            @NotBlank String userId,
            @NotBlank @Pattern(regexp = "agent|admin") String role,
            boolean active
    ) { }

    public record Agent(String userId, String email, String fullName, String role, boolean active) { }

    public record SlaReport(
            long totalTickets, long firstResponseBreaches, long resolutionBreaches,
            long openOverdueTickets, long escalatedTickets, String notificationProviderStatus
    ) { }

    public record NotificationProviderStatus(String status, String message) { }

    public record AttachmentMetadata(
            String id, String fileName, String contentType, long fileSize, String checksumSha256
    ) { }
}
