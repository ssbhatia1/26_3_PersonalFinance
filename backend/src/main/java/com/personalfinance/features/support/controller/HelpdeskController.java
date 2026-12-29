package com.personalfinance.features.support.controller;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.support.dto.HelpdeskDtos.Agent;
import com.personalfinance.features.support.dto.HelpdeskDtos.AgentMessageRequest;
import com.personalfinance.features.support.dto.HelpdeskDtos.AttachmentMetadata;
import com.personalfinance.features.support.dto.HelpdeskDtos.Category;
import com.personalfinance.features.support.dto.HelpdeskDtos.CategoryRequest;
import com.personalfinance.features.support.dto.HelpdeskDtos.CreateTicketRequest;
import com.personalfinance.features.support.dto.HelpdeskDtos.EscalationRule;
import com.personalfinance.features.support.dto.HelpdeskDtos.EscalationRuleRequest;
import com.personalfinance.features.support.dto.HelpdeskDtos.Holiday;
import com.personalfinance.features.support.dto.HelpdeskDtos.NotificationProviderStatus;
import com.personalfinance.features.support.dto.HelpdeskDtos.ReplyRequest;
import com.personalfinance.features.support.dto.HelpdeskDtos.SlaPolicy;
import com.personalfinance.features.support.dto.HelpdeskDtos.SlaReport;
import com.personalfinance.features.support.dto.HelpdeskDtos.TicketDetails;
import com.personalfinance.features.support.dto.HelpdeskDtos.TicketPage;
import com.personalfinance.features.support.dto.HelpdeskDtos.UpdateSlaPolicyRequest;
import com.personalfinance.features.support.dto.HelpdeskDtos.UpdateTicketRequest;
import com.personalfinance.features.support.service.HelpdeskService;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import jakarta.validation.Valid;
import org.springframework.http.CacheControl;
import org.springframework.http.ContentDisposition;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.multipart.MultipartFile;

import java.nio.charset.StandardCharsets;
import java.util.List;

@RestController
@RequestMapping("/api/v1/support")
@SecurityRequirement(name = "bearerAuth")
public class HelpdeskController {
    private final HelpdeskService service;
    private final CurrentUserContext currentUser;

    public HelpdeskController(HelpdeskService service, CurrentUserContext currentUser) {
        this.service = service;
        this.currentUser = currentUser;
    }

    @GetMapping("/categories")
    public ApiResponse<List<Category>> categories() {
        return ApiResponse.ok("Support categories retrieved", service.listCategories(false));
    }

    @PostMapping("/tickets")
    public ResponseEntity<ApiResponse<TicketDetails>> createTicket(
            @Valid @RequestBody CreateTicketRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(ApiResponse.ok(
                "Support ticket created", service.createTicket(currentUser.requireCurrentPrincipalName(), request)));
    }

    @GetMapping("/tickets")
    public ApiResponse<TicketPage> customerTickets(
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size,
            @RequestParam(required = false) String status,
            @RequestParam(required = false) String search) {
        return ApiResponse.ok("Support tickets retrieved", service.listCustomerTickets(
                currentUser.requireCurrentPrincipalName(), page, size, status, search));
    }

    @GetMapping("/tickets/{ticketId}")
    public ApiResponse<TicketDetails> customerTicket(@PathVariable String ticketId) {
        return ApiResponse.ok("Support ticket retrieved", service.customerDetails(
                currentUser.requireCurrentPrincipalName(), ticketId));
    }

    @PostMapping("/tickets/{ticketId}/replies")
    public ApiResponse<TicketDetails> customerReply(
            @PathVariable String ticketId, @Valid @RequestBody ReplyRequest request) {
        return ApiResponse.ok("Reply added", service.customerReply(
                currentUser.requireCurrentPrincipalName(), ticketId, request));
    }

    @PostMapping(value = "/tickets/{ticketId}/attachments", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public ResponseEntity<ApiResponse<AttachmentMetadata>> uploadAttachment(
            @PathVariable String ticketId, @RequestParam("file") MultipartFile file) {
        return ResponseEntity.status(HttpStatus.CREATED).body(ApiResponse.ok(
                "Support attachment uploaded",
                service.uploadAttachment(currentUser.requireCurrentPrincipalName(), ticketId, file)));
    }

    @GetMapping("/tickets/{ticketId}/attachments/{attachmentId}")
    public ResponseEntity<byte[]> downloadAttachment(
            @PathVariable String ticketId, @PathVariable String attachmentId) {
        HelpdeskService.AttachmentContent file = service.downloadAttachment(
                currentUser.requireCurrentPrincipalName(), ticketId, attachmentId);
        return ResponseEntity.ok().contentType(MediaType.parseMediaType(file.contentType()))
                .contentLength(file.bytes().length).cacheControl(CacheControl.noStore())
                .header("X-Content-Type-Options", "nosniff")
                .header(HttpHeaders.CONTENT_DISPOSITION, ContentDisposition.attachment()
                        .filename(file.fileName(), StandardCharsets.UTF_8).build().toString())
                .body(file.bytes());
    }

    @GetMapping("/agent/tickets")
    public ApiResponse<TicketPage> agentTickets(
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size,
            @RequestParam(required = false) String status,
            @RequestParam(required = false) String priority,
            @RequestParam(required = false) String search) {
        return ApiResponse.ok("Agent ticket queue retrieved", service.listAgentTickets(
                currentUser.requireCurrentPrincipalName(), page, size, status, priority, search));
    }

    @GetMapping("/agent/tickets/{ticketId}")
    public ApiResponse<TicketDetails> agentTicket(@PathVariable String ticketId) {
        return ApiResponse.ok("Support ticket retrieved", service.agentDetails(
                currentUser.requireCurrentPrincipalName(), ticketId));
    }

    @PatchMapping("/agent/tickets/{ticketId}")
    public ApiResponse<TicketDetails> updateTicket(
            @PathVariable String ticketId, @Valid @RequestBody UpdateTicketRequest request) {
        return ApiResponse.ok("Support ticket updated", service.updateTicket(
                currentUser.requireCurrentPrincipalName(), ticketId, request));
    }

    @PostMapping("/agent/tickets/{ticketId}/messages")
    public ApiResponse<TicketDetails> agentMessage(
            @PathVariable String ticketId, @Valid @RequestBody AgentMessageRequest request) {
        return ApiResponse.ok("Support response added", service.agentMessage(
                currentUser.requireCurrentPrincipalName(), ticketId, request));
    }

    @GetMapping("/agent/agents")
    public ApiResponse<List<Agent>> agents() {
        return ApiResponse.ok("Support agents retrieved", service.listAgents(
                currentUser.requireCurrentPrincipalName()));
    }

    @GetMapping("/agent/assignees")
    public ApiResponse<List<Agent>> assignees() {
        return ApiResponse.ok("Active support assignees retrieved", service.listAssignees(
                currentUser.requireCurrentPrincipalName()));
    }

    @PutMapping("/agent/agents/{userId}")
    public ApiResponse<Agent> grantAgent(
            @PathVariable String userId, @Valid @RequestBody Agent request) {
        if (!userId.equals(request.userId())) {
            throw new IllegalArgumentException("Agent path and body user IDs must match.");
        }
        return ApiResponse.ok("Support-agent access updated", service.grantAgent(
                currentUser.requireCurrentPrincipalName(), request));
    }

    @GetMapping("/agent/categories")
    public ApiResponse<List<Category>> allCategories() {
        return ApiResponse.ok("Support categories retrieved", service.listCategories(true));
    }

    @PutMapping("/agent/categories/{key}")
    public ApiResponse<Category> upsertCategory(
            @PathVariable String key, @Valid @RequestBody CategoryRequest request) {
        if (!key.equals(request.key())) throw new IllegalArgumentException("Category path and body keys must match.");
        return ApiResponse.ok("Support category updated", service.upsertCategory(
                currentUser.requireCurrentPrincipalName(), request));
    }

    @GetMapping("/agent/sla/policies")
    public ApiResponse<List<SlaPolicy>> policies() {
        return ApiResponse.ok("Support SLA policies retrieved", service.listPolicies(
                currentUser.requireCurrentPrincipalName()));
    }

    @PutMapping("/agent/sla/policies/{priority}")
    public ApiResponse<SlaPolicy> updatePolicy(
            @PathVariable String priority, @Valid @RequestBody UpdateSlaPolicyRequest request) {
        return ApiResponse.ok("Support SLA policy updated", service.updatePolicy(
                currentUser.requireCurrentPrincipalName(), priority, request));
    }

    @GetMapping("/agent/sla/escalations")
    public ApiResponse<List<EscalationRule>> escalationRules() {
        return ApiResponse.ok("Support SLA escalation rules retrieved", service.listEscalationRules(
                currentUser.requireCurrentPrincipalName()));
    }

    @PutMapping("/agent/sla/escalations/{priority}/{level}")
    public ApiResponse<EscalationRule> updateEscalationRule(
            @PathVariable String priority,
            @PathVariable int level,
            @Valid @RequestBody EscalationRuleRequest request) {
        return ApiResponse.ok("Support SLA escalation rule updated", service.updateEscalationRule(
                currentUser.requireCurrentPrincipalName(), priority, level, request));
    }

    @GetMapping("/agent/sla/holidays")
    public ApiResponse<List<Holiday>> holidays() {
        return ApiResponse.ok("Support business holidays retrieved", service.listHolidays(
                currentUser.requireCurrentPrincipalName()));
    }

    @PutMapping("/agent/sla/holidays/{date}")
    public ApiResponse<Holiday> putHoliday(
            @PathVariable String date, @Valid @RequestBody Holiday request) {
        if (!date.equals(request.date())) throw new IllegalArgumentException("Holiday path and body dates must match.");
        return ApiResponse.ok("Support holiday updated", service.putHoliday(
                currentUser.requireCurrentPrincipalName(), request));
    }

    @DeleteMapping("/agent/sla/holidays/{date}")
    public ApiResponse<Void> deleteHoliday(@PathVariable String date) {
        service.deleteHoliday(currentUser.requireCurrentPrincipalName(), date);
        return ApiResponse.ok("Support holiday deleted", null);
    }

    @GetMapping("/agent/sla/report")
    public ApiResponse<SlaReport> slaReport() {
        return ApiResponse.ok("Support SLA report retrieved", service.slaReport(
                currentUser.requireCurrentPrincipalName()));
    }

    @GetMapping("/notifications/provider-status")
    public ApiResponse<NotificationProviderStatus> notificationProviderStatus() {
        return ApiResponse.ok("Support notification provider status retrieved",
                service.notificationProviderStatus());
    }
}
