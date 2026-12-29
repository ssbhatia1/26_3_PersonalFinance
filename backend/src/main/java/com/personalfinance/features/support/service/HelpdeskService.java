package com.personalfinance.features.support.service;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.attachments.service.AttachmentStorage;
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
import com.personalfinance.features.support.dto.HelpdeskDtos.SlaPolicy;
import com.personalfinance.features.support.dto.HelpdeskDtos.SlaReport;
import com.personalfinance.features.support.dto.HelpdeskDtos.TicketActivity;
import com.personalfinance.features.support.dto.HelpdeskDtos.TicketAttachment;
import com.personalfinance.features.support.dto.HelpdeskDtos.TicketDetails;
import com.personalfinance.features.support.dto.HelpdeskDtos.TicketMessage;
import com.personalfinance.features.support.dto.HelpdeskDtos.TicketPage;
import com.personalfinance.features.support.dto.HelpdeskDtos.TicketSummary;
import com.personalfinance.features.support.dto.HelpdeskDtos.UpdateSlaPolicyRequest;
import com.personalfinance.features.support.dto.HelpdeskDtos.UpdateTicketRequest;
import com.personalfinance.features.support.dto.HelpdeskDtos.ReplyRequest;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.dao.EmptyResultDataAccessException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.DayOfWeek;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.Base64;
import java.util.EnumSet;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

@Service
public class HelpdeskService {
    private static final String TICKET_COLUMNS = """
            id, owner_id, subject, category, priority, status, assigned_agent_id,
            created_at, updated_at, first_response_due_at, resolution_due_at,
            first_response_at, resolved_at, sla_paused_at, sla_paused_business_minutes,
            escalation_level, diagnostics_json::text AS diagnostics_json
            """;
    private static final Set<String> PRIORITIES = Set.of("low", "normal", "high", "urgent");
    private static final Set<String> STATUSES = Set.of("open", "in_progress", "waiting_customer", "resolved", "closed");
    private static final Map<String, String> DIAGNOSTIC_LABELS = Map.of(
            "schemaVersion", "schemaVersion",
            "sqliteIntegrityResult", "sqliteIntegrityResult",
            "foreignKeyViolationCount", "foreignKeyViolationCount",
            "activeAccountCount", "activeAccountCount",
            "activeTransactionCount", "activeTransactionCount",
            "activeLoanCount", "activeLoanCount",
            "syncOutboxPendingCount", "syncOutboxPendingCount",
            "syncOutboxBlockedCount", "syncOutboxBlockedCount",
            "openConflictCount", "openConflictCount");

    private final JdbcTemplate jdbc;
    private final ObjectMapper objectMapper;
    private final AttachmentStorage attachmentStorage;
    private final SupportSlaCalculator slaCalculator;
    private final long maxAttachmentBytes;

    public HelpdeskService(
            JdbcTemplate jdbc,
            ObjectMapper objectMapper,
            AttachmentStorage attachmentStorage,
            SupportSlaCalculator slaCalculator,
            @Value("${app.support.max-attachment-bytes:5242880}") long maxAttachmentBytes) {
        this.jdbc = jdbc;
        this.objectMapper = objectMapper;
        this.attachmentStorage = attachmentStorage;
        this.slaCalculator = slaCalculator;
        this.maxAttachmentBytes = maxAttachmentBytes > 0 ? Math.min(maxAttachmentBytes, 5242880) : 5242880;
    }

    @Transactional
    public TicketDetails createTicket(String ownerId, CreateTicketRequest request) {
        String subject = requiredText(request.subject(), 160, "Subject");
        String message = requiredText(request.message(), 10000, "Message");
        String category = request.category().trim();
        if (!categoryExists(category)) throw new IllegalArgumentException("Support category is unavailable.");

        SlaPolicy policy = policy("normal");
        Instant now = Instant.now();
        String id = UUID.randomUUID().toString();
        Instant firstDue = deadline(now, policy.firstResponseMinutes(), policy);
        Instant resolutionDue = deadline(now, policy.resolutionMinutes(), policy);
        String diagnostics = request.includeSanitizedDiagnostics()
                ? serializeDiagnostics(sanitizeDiagnostics(request.diagnostics())) : null;
        jdbc.update("""
                INSERT INTO support_tickets
                    (id, owner_id, subject, category, priority, status, diagnostics_json,
                     first_response_due_at, resolution_due_at)
                VALUES (?, ?, ?, ?, 'normal', 'open', ?::jsonb, ?, ?)
                """, id, ownerId, subject, category, diagnostics, sqlTimestamp(firstDue), sqlTimestamp(resolutionDue));
        addMessage(id, ownerId, "public", message);
        addActivity(id, ownerId, "ticket_created", "public", null, "open");
        addNotification(id, ownerId, "ticket_created");
        return details(id, ownerId, false);
    }

    @Transactional(readOnly = true)
    public TicketPage listCustomerTickets(
            String ownerId, int page, int size, String status, String search) {
        return listTickets(ownerId, false, page, size, status, null, search);
    }

    @Transactional(readOnly = true)
    public TicketPage listAgentTickets(
            String agentId, int page, int size, String status, String priority, String search) {
        requireAgent(agentId, false);
        return listTickets(agentId, true, page, size, status, priority, search);
    }

    @Transactional(readOnly = true)
    public TicketDetails customerDetails(String ownerId, String ticketId) {
        return details(ticketId, ownerId, false);
    }

    @Transactional(readOnly = true)
    public TicketDetails agentDetails(String agentId, String ticketId) {
        requireAgent(agentId, false);
        return details(ticketId, agentId, true);
    }

    @Transactional
    public TicketDetails customerReply(String ownerId, String ticketId, ReplyRequest request) {
        Map<String, Object> ticket = ticketForCustomer(ticketId, ownerId);
        String status = text(ticket, "status");
        if (status.equals("closed")) throw new IllegalArgumentException("Closed tickets cannot be replied to.");
        if (status.equals("waiting_customer")) resumeSla(ticket, Instant.now());
        String newStatus = status.equals("resolved") ? "open" : status.equals("waiting_customer")
                ? (ticket.get("assigned_agent_id") == null ? "open" : "in_progress") : status;
        if (!newStatus.equals(status)) {
            jdbc.update("UPDATE support_tickets SET status = ?, resolved_at = NULL, updated_at = now() WHERE id = ?",
                    newStatus, ticketId);
            addActivity(ticketId, ownerId, "status_changed", "public", status, newStatus);
        }
        addMessage(ticketId, ownerId, "public", requiredText(request.message(), 10000, "Message"));
        addActivity(ticketId, ownerId, "customer_reply", "public", null, null);
        String assigned = nullableText(ticket.get("assigned_agent_id"));
        if (assigned != null) addNotification(ticketId, assigned, "customer_reply");
        return details(ticketId, ownerId, false);
    }

    @Transactional
    public TicketDetails agentMessage(String agentId, String ticketId, AgentMessageRequest request) {
        requireAgent(agentId, false);
        Map<String, Object> ticket = ticketById(ticketId);
        String ticketStatus = text(ticket, "status");
        if (ticketStatus.equals("closed")) {
            throw new IllegalArgumentException("Closed tickets cannot receive messages.");
        }
        String visibility = request.visibility().trim().toLowerCase(Locale.ROOT);
        if (!visibility.equals("public") && !visibility.equals("internal")) {
            throw new IllegalArgumentException("Message visibility must be public or internal.");
        }
        if (ticketStatus.equals("waiting_customer") && visibility.equals("public")) {
            resumeSla(ticket, Instant.now());
        }
        if (visibility.equals("public") && text(ticket, "first_response_at").isEmpty()) {
            Instant respondedAt = Instant.now();
            if (!timestamp(ticket.get("first_response_due_at")).isAfter(respondedAt)) {
                recordBreach(ticket, "first_response", policy(text(ticket, "priority")), respondedAt);
            }
            jdbc.update("""
                    UPDATE support_tickets SET first_response_at = now(),
                        status = CASE WHEN status IN ('open', 'waiting_customer') THEN 'in_progress' ELSE status END,
                        updated_at = now()
                    WHERE id = ?
                    """, ticketId);
        } else if (ticketStatus.equals("waiting_customer") && visibility.equals("public")) {
            jdbc.update("UPDATE support_tickets SET status = 'in_progress', updated_at = now() WHERE id = ?",
                    ticketId);
        }
        addMessage(ticketId, agentId, visibility, requiredText(request.message(), 10000, "Message"));
        addActivity(ticketId, agentId,
                visibility.equals("public") ? "agent_response" : "internal_note", visibility, null, null);
        if (visibility.equals("public")) {
            addNotification(ticketId, text(ticket, "owner_id"), "agent_response");
        }
        return details(ticketId, agentId, true);
    }

    @Transactional
    public TicketDetails updateTicket(String agentId, String ticketId, UpdateTicketRequest request) {
        requireAgent(agentId, false);
        Map<String, Object> ticket = ticketById(ticketId);
        String previousStatus = text(ticket, "status");
        String status = request.status() == null ? previousStatus : request.status().trim().toLowerCase(Locale.ROOT);
        String previousPriority = text(ticket, "priority");
        String priority = request.priority() == null ? previousPriority : request.priority().trim().toLowerCase(Locale.ROOT);
        String previousCategory = text(ticket, "category");
        String category = request.category() == null ? previousCategory : request.category().trim();
        String previousAssigned = nullableText(ticket.get("assigned_agent_id"));
        String assigned = request.assignedAgentId() == null ? previousAssigned
                : request.assignedAgentId().isBlank() ? null : request.assignedAgentId().trim();

        if (!STATUSES.contains(status)) throw new IllegalArgumentException("Invalid ticket status.");
        if (!PRIORITIES.contains(priority)) throw new IllegalArgumentException("Invalid ticket priority.");
        if (!categoryExists(category)) throw new IllegalArgumentException("Support category is unavailable.");
        validateStatusTransition(previousStatus, status);
        if (assigned != null && !isActiveAgent(assigned)) {
            throw new IllegalArgumentException("Assignment target is not an active support agent.");
        }

        Instant now = Instant.now();
        if (previousStatus.equals("waiting_customer") && !status.equals("waiting_customer")) {
            resumeSla(ticket, now);
        }
        if (!previousStatus.equals("waiting_customer") && status.equals("waiting_customer")) {
            jdbc.update("UPDATE support_tickets SET sla_paused_at = ? WHERE id = ?", sqlTimestamp(now), ticketId);
        }
        SlaPolicy policy = policy(priority);
        Instant firstDue = timestamp(ticket.get("first_response_due_at"));
        Instant resolutionDue = timestamp(ticket.get("resolution_due_at"));
        if (!priority.equals(previousPriority)) {
            if (ticket.get("first_response_at") == null) {
                firstDue = deadline(now, policy.firstResponseMinutes(), policy);
            }
            if (ticket.get("resolved_at") == null) {
                resolutionDue = deadline(now, policy.resolutionMinutes(), policy);
            }
        }
        Instant resolvedAt = status.equals("resolved") || status.equals("closed")
                ? (ticket.get("resolved_at") == null ? now : timestamp(ticket.get("resolved_at"))) : null;
        if (resolvedAt != null && ticket.get("resolved_at") == null
                && !timestamp(ticket.get("resolution_due_at")).isAfter(now)) {
            recordBreach(ticket, "resolution", policy(previousPriority), now);
        }
        jdbc.update("""
                UPDATE support_tickets
                SET status = ?, priority = ?, category = ?, assigned_agent_id = ?,
                    first_response_due_at = ?, resolution_due_at = ?, resolved_at = ?, updated_at = now()
                WHERE id = ?
                """, status, priority, category, assigned, sqlTimestamp(firstDue), sqlTimestamp(resolutionDue),
                resolvedAt == null ? null : sqlTimestamp(resolvedAt), ticketId);

        if (!previousStatus.equals(status)) {
            addActivity(ticketId, agentId, "status_changed", "public", previousStatus, status);
            addNotification(ticketId, text(ticket, "owner_id"), "status_changed");
        }
        if (!previousPriority.equals(priority)) {
            addActivity(ticketId, agentId, "priority_changed", "internal", previousPriority, priority);
        }
        if (!previousCategory.equals(category)) {
            addActivity(ticketId, agentId, "category_changed", "internal", previousCategory, category);
        }
        if (!java.util.Objects.equals(previousAssigned, assigned)) {
            addActivity(ticketId, agentId, "assigned", "internal", previousAssigned, assigned);
            if (assigned != null) {
                addNotification(ticketId, text(ticket, "owner_id"), "assigned");
                addNotification(ticketId, assigned, "assigned");
            }
        }
        return details(ticketId, agentId, true);
    }

    @Transactional
    public AttachmentMetadata uploadAttachment(String actorId, String ticketId, MultipartFile file) {
        Map<String, Object> ticket = isAgent(actorId) ? ticketById(ticketId) : ticketForCustomer(ticketId, actorId);
        if (file == null || file.isEmpty() || file.getSize() > maxAttachmentBytes) {
            throw new IllegalArgumentException("Attachment must be non-empty and no larger than the configured limit.");
        }
        String fileName = safeFileName(file.getOriginalFilename());
        byte[] content;
        try {
            content = file.getBytes();
        } catch (IOException ex) {
            throw new IllegalArgumentException("Attachment could not be read.", ex);
        }
        String contentType = validateAttachment(fileName, file.getContentType(), content);
        String id = UUID.randomUUID().toString();
        byte[] checksum = sha256(content);
        String storageRef;
        try {
            storageRef = attachmentStorage.write(actorId, id, content);
        } catch (IOException ex) {
            throw new IllegalStateException("Attachment storage is unavailable.", ex);
        }
        try {
            jdbc.update("""
                    INSERT INTO support_ticket_attachments
                        (id, ticket_id, uploader_user_id, file_name, content_type, file_size, storage_ref, checksum_sha256)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    """, id, ticketId, actorId, fileName, contentType, content.length, storageRef, checksum);
            addActivity(ticketId, actorId, "attachment_added", isAgent(actorId) ? "internal" : "public", null, null);
            return attachmentMetadata(id);
        } catch (RuntimeException ex) {
            try {
                attachmentStorage.delete(storageRef);
            } catch (IOException cleanupFailure) {
                ex.addSuppressed(cleanupFailure);
            }
            throw ex;
        }
    }

    @Transactional(readOnly = true)
    public AttachmentContent downloadAttachment(String actorId, String ticketId, String attachmentId) {
        if (isAgent(actorId)) ticketById(ticketId);
        else ticketForCustomer(ticketId, actorId);
        Map<String, Object> row;
        try {
            row = jdbc.queryForMap("""
                    SELECT id, file_name, content_type, file_size, checksum_sha256, storage_ref
                    FROM support_ticket_attachments WHERE id = ? AND ticket_id = ?
                    """, attachmentId, ticketId);
        } catch (EmptyResultDataAccessException ex) {
            throw new ResourceNotFoundException("Support attachment not found.");
        }
        byte[] content;
        try {
            content = attachmentStorage.read(text(row, "storage_ref"));
        } catch (IOException ex) {
            throw new IllegalStateException("Support attachment content is unavailable.", ex);
        }
        byte[] expected = (byte[]) row.get("checksum_sha256");
        if (content.length != ((Number) row.get("file_size")).longValue()
                || !MessageDigest.isEqual(sha256(content), expected)) {
            throw new IllegalStateException("Support attachment failed its integrity check.");
        }
        return new AttachmentContent(
                text(row, "file_name"), text(row, "content_type"), content);
    }

    @Transactional(readOnly = true)
    public List<Category> listCategories(boolean includeInactive) {
        String sql = "SELECT category_key, label, active FROM support_ticket_categories "
                + (includeInactive ? "" : "WHERE active = TRUE ") + "ORDER BY label";
        return jdbc.query(sql, (rs, row) -> new Category(
                rs.getString("category_key"), rs.getString("label"), rs.getBoolean("active")));
    }

    @Transactional
    public Category upsertCategory(String actorId, CategoryRequest request) {
        requireAgent(actorId, true);
        jdbc.update("""
                INSERT INTO support_ticket_categories (category_key, label, active, updated_at)
                VALUES (?, ?, ?, now())
                ON CONFLICT (category_key) DO UPDATE SET label = EXCLUDED.label,
                    active = EXCLUDED.active, updated_at = now()
                """, request.key(), request.label().trim(), request.active());
        return jdbc.queryForObject("""
                SELECT category_key, label, active FROM support_ticket_categories WHERE category_key = ?
                """, (rs, row) -> new Category(rs.getString(1), rs.getString(2), rs.getBoolean(3)), request.key());
    }

    @Transactional(readOnly = true)
    public List<Agent> listAgents(String actorId) {
        requireAgent(actorId, true);
        return jdbc.query("""
                SELECT a.user_id, u.email, u.full_name, a.role, a.active
                FROM support_agents a JOIN users u ON u.id = a.user_id
                ORDER BY u.full_name, u.email
                """, (rs, row) -> new Agent(rs.getString(1), rs.getString(2),
                rs.getString(3), rs.getString(4), rs.getBoolean(5)));
    }

    @Transactional(readOnly = true)
    public List<Agent> listAssignees(String actorId) {
        requireAgent(actorId, false);
        return jdbc.query("""
                SELECT a.user_id, u.email, u.full_name, a.role, a.active
                FROM support_agents a JOIN users u ON u.id = a.user_id
                WHERE a.active = TRUE ORDER BY u.full_name, u.email
                """, (rs, row) -> new Agent(rs.getString(1), rs.getString(2),
                rs.getString(3), rs.getString(4), rs.getBoolean(5)));
    }

    @Transactional
    public Agent grantAgent(String actorId, Agent request) {
        requireAgent(actorId, true);
        if (!request.role().equals("agent") && !request.role().equals("admin")) {
            throw new IllegalArgumentException("Support role must be agent or admin.");
        }
        if (jdbc.queryForObject("SELECT count(*) FROM users WHERE id = ? AND deleted_at IS NULL",
                Integer.class, request.userId()) == 0) {
            throw new ResourceNotFoundException("Support account does not exist.");
        }
        jdbc.update("""
                INSERT INTO support_agents (user_id, role, active, granted_by_user_id, updated_at)
                VALUES (?, ?, ?, ?, now())
                ON CONFLICT (user_id) DO UPDATE SET role = EXCLUDED.role,
                    active = EXCLUDED.active, granted_by_user_id = EXCLUDED.granted_by_user_id, updated_at = now()
                """, request.userId(), request.role(), request.active(), actorId);
        Map<String, Object> user = jdbc.queryForMap(
                "SELECT email, full_name FROM users WHERE id = ?", request.userId());
        return new Agent(request.userId(), text(user, "email"), text(user, "full_name"),
                request.role(), request.active());
    }

    @Transactional(readOnly = true)
    public List<SlaPolicy> listPolicies(String actorId) {
        requireAgent(actorId, true);
        return jdbc.query("""
                SELECT priority, first_response_minutes, resolution_minutes, timezone_id,
                       business_start, business_end, business_days_mask, escalation_after_minutes,
                       escalation_target_agent_id
                FROM support_sla_policies ORDER BY priority
                """, (rs, row) -> new SlaPolicy(rs.getString(1), rs.getInt(2), rs.getInt(3),
                rs.getString(4), rs.getTime(5).toLocalTime(), rs.getTime(6).toLocalTime(),
                rs.getInt(7), rs.getInt(8), rs.getString(9)));
    }

    @Transactional
    public SlaPolicy updatePolicy(String actorId, String priority, UpdateSlaPolicyRequest request) {
        requireAgent(actorId, true);
        if (!PRIORITIES.contains(priority)) throw new IllegalArgumentException("Invalid SLA priority.");
        ZoneId.of(request.timezoneId());
        if (!request.businessEnd().isAfter(request.businessStart())) {
            throw new IllegalArgumentException("Business end must be after business start.");
        }
        if (request.escalationTargetAgentId() != null
                && !isActiveAgent(request.escalationTargetAgentId())) {
            throw new IllegalArgumentException("Escalation target must be an active support agent.");
        }
        int changed = jdbc.update("""
                UPDATE support_sla_policies SET first_response_minutes = ?, resolution_minutes = ?,
                    timezone_id = ?, business_start = ?, business_end = ?, business_days_mask = ?,
                    escalation_after_minutes = ?, escalation_target_agent_id = ?, updated_at = now()
                WHERE priority = ?
                """, request.firstResponseMinutes(), request.resolutionMinutes(), request.timezoneId(),
                request.businessStart(), request.businessEnd(), request.businessDaysMask(),
                request.escalationAfterMinutes(), request.escalationTargetAgentId(), priority);
        if (changed == 0) throw new ResourceNotFoundException("SLA policy not found.");
        jdbc.update("""
                INSERT INTO support_sla_escalation_rules
                    (priority, escalation_level, overdue_business_minutes, target_agent_id, enabled, updated_at)
                VALUES (?, 1, ?, ?, TRUE, now())
                ON CONFLICT (priority, escalation_level) DO UPDATE SET
                    overdue_business_minutes = EXCLUDED.overdue_business_minutes,
                    target_agent_id = EXCLUDED.target_agent_id, enabled = TRUE, updated_at = now()
                """, priority, request.escalationAfterMinutes(), request.escalationTargetAgentId());
        return listPolicies(actorId).stream().filter(p -> p.priority().equals(priority)).findFirst().orElseThrow();
    }

    @Transactional(readOnly = true)
    public List<EscalationRule> listEscalationRules(String actorId) {
        requireAgent(actorId, true);
        return jdbc.query("""
                SELECT priority, escalation_level, overdue_business_minutes, target_agent_id, enabled
                FROM support_sla_escalation_rules ORDER BY priority, escalation_level
                """, (rs, row) -> new EscalationRule(rs.getString(1), rs.getInt(2),
                rs.getInt(3), rs.getString(4), rs.getBoolean(5)));
    }

    @Transactional
    public EscalationRule updateEscalationRule(
            String actorId, String priority, int level, EscalationRuleRequest request) {
        requireAgent(actorId, true);
        if (!PRIORITIES.contains(priority) || level < 1 || level > 10) {
            throw new IllegalArgumentException("Invalid escalation priority or level.");
        }
        if (request.targetAgentId() != null && !isActiveAgent(request.targetAgentId())) {
            throw new IllegalArgumentException("Escalation target must be an active support agent.");
        }
        jdbc.update("""
                INSERT INTO support_sla_escalation_rules
                    (priority, escalation_level, overdue_business_minutes, target_agent_id, enabled, updated_at)
                VALUES (?, ?, ?, ?, ?, now())
                ON CONFLICT (priority, escalation_level) DO UPDATE SET
                    overdue_business_minutes = EXCLUDED.overdue_business_minutes,
                    target_agent_id = EXCLUDED.target_agent_id, enabled = EXCLUDED.enabled, updated_at = now()
                """, priority, level, request.overdueBusinessMinutes(), request.targetAgentId(),
                request.enabled());
        return new EscalationRule(priority, level, request.overdueBusinessMinutes(),
                request.targetAgentId(), request.enabled());
    }

    @Transactional(readOnly = true)
    public List<Holiday> listHolidays(String actorId) {
        requireAgent(actorId, true);
        return jdbc.query("SELECT holiday_date, name FROM support_business_holidays ORDER BY holiday_date",
                (rs, row) -> new Holiday(rs.getDate(1).toLocalDate().toString(), rs.getString(2)));
    }

    @Transactional
    public Holiday putHoliday(String actorId, Holiday holiday) {
        requireAgent(actorId, true);
        LocalDate date = LocalDate.parse(holiday.date());
        String name = requiredText(holiday.name(), 120, "Holiday name");
        jdbc.update("""
                INSERT INTO support_business_holidays (holiday_date, name) VALUES (?, ?)
                ON CONFLICT (holiday_date) DO UPDATE SET name = EXCLUDED.name
                """, date, name);
        return new Holiday(date.toString(), name);
    }

    @Transactional
    public void deleteHoliday(String actorId, String date) {
        requireAgent(actorId, true);
        jdbc.update("DELETE FROM support_business_holidays WHERE holiday_date = ?", LocalDate.parse(date));
    }

    @Transactional(readOnly = true)
    public SlaReport slaReport(String actorId) {
        requireAgent(actorId, true);
        Map<String, Object> counts = jdbc.queryForMap("""
                SELECT (SELECT count(*) FROM support_tickets) AS total_tickets,
                       (SELECT count(*) FROM support_sla_breaches WHERE breach_type = 'first_response') AS response_breaches,
                       (SELECT count(*) FROM support_sla_breaches WHERE breach_type = 'resolution') AS resolution_breaches,
                       (SELECT count(*) FROM support_tickets
                         WHERE status NOT IN ('waiting_customer', 'resolved', 'closed')
                           AND ((first_response_at IS NULL AND first_response_due_at < now())
                             OR (resolved_at IS NULL AND resolution_due_at < now()))) AS overdue,
                       (SELECT count(*) FROM support_tickets WHERE escalation_level > 0) AS escalated
                """);
        return new SlaReport(number(counts, "total_tickets"), number(counts, "response_breaches"),
                number(counts, "resolution_breaches"), number(counts, "overdue"),
                number(counts, "escalated"), "unconfigured");
    }

    @Transactional(readOnly = true)
    public NotificationProviderStatus notificationProviderStatus() {
        return new NotificationProviderStatus("unconfigured",
                "Support notifications are persisted as delivery events, but no email, push, or SMS provider is configured.");
    }

    @Transactional
    public int processOverdueTickets() {
        Instant now = Instant.now();
        List<Map<String, Object>> candidates = jdbc.queryForList("""
                SELECT id, owner_id, status, priority, assigned_agent_id, first_response_at,
                       resolved_at, first_response_due_at, resolution_due_at, escalation_level
                FROM support_tickets
                WHERE status NOT IN ('waiting_customer', 'resolved', 'closed')
                  AND ((first_response_at IS NULL AND first_response_due_at <= ?)
                    OR (resolved_at IS NULL AND resolution_due_at <= ?))
                ORDER BY LEAST(first_response_due_at, resolution_due_at), id
                LIMIT 100
                FOR UPDATE SKIP LOCKED
                """, sqlTimestamp(now), sqlTimestamp(now));
        int recorded = 0;
        for (Map<String, Object> ticket : candidates) {
            String id = text(ticket, "id");
            String priority = text(ticket, "priority");
            SlaPolicy policy = policy(priority);
            if (ticket.get("first_response_at") == null && !timestamp(ticket.get("first_response_due_at")).isAfter(now)) {
                recorded += recordBreach(ticket, "first_response", policy, now);
            }
            if (ticket.get("resolved_at") == null && !timestamp(ticket.get("resolution_due_at")).isAfter(now)) {
                recorded += recordBreach(ticket, "resolution", policy, now);
            }
            long overdue = Math.max(
                    ticket.get("first_response_at") == null
                            ? businessMinutes(timestamp(ticket.get("first_response_due_at")), now, policy) : 0,
                    ticket.get("resolved_at") == null
                            ? businessMinutes(timestamp(ticket.get("resolution_due_at")), now, policy) : 0);
            int currentLevel = ((Number) ticket.get("escalation_level")).intValue();
            int nextLevel = currentLevel + 1;
            EscalationRule rule = escalationRule(priority, nextLevel);
            if (rule != null && rule.enabled() && overdue >= rule.overdueBusinessMinutes()) {
                String target = rule.targetAgentId();
                jdbc.update("""
                        UPDATE support_tickets SET escalation_level = ?,
                            assigned_agent_id = COALESCE(?, assigned_agent_id), updated_at = now()
                        WHERE id = ?
                        """, nextLevel, target, id);
                String breachedType = ticket.get("first_response_at") == null
                        && !timestamp(ticket.get("first_response_due_at")).isAfter(now)
                        ? "first_response" : "resolution";
                jdbc.update("""
                        INSERT INTO support_sla_breaches
                            (id, ticket_id, breach_type, escalation_level, breached_at, overdue_business_minutes)
                        VALUES (?, ?, ?, ?, ?, ?)
                        ON CONFLICT (ticket_id, breach_type, escalation_level) DO NOTHING
                        """, UUID.randomUUID().toString(), id, breachedType, nextLevel, sqlTimestamp(now),
                        Math.toIntExact(Math.min(overdue, Integer.MAX_VALUE)));
                addActivity(id, null, "sla_escalated", "internal",
                        "level_" + currentLevel, "level_" + nextLevel);
                addNotification(id, text(ticket, "owner_id"), "sla_escalated");
                if (target != null) addNotification(id, target, "sla_escalated");
                recorded++;
            }
        }
        return recorded;
    }

    private int recordBreach(Map<String, Object> ticket, String type, SlaPolicy policy, Instant now) {
        Instant due = timestamp(ticket.get(type.equals("first_response")
                ? "first_response_due_at" : "resolution_due_at"));
        long overdue = businessMinutes(due, now, policy);
        return jdbc.update("""
                INSERT INTO support_sla_breaches
                    (id, ticket_id, breach_type, escalation_level, breached_at, overdue_business_minutes)
                VALUES (?, ?, ?, 0, ?, ?)
                ON CONFLICT (ticket_id, breach_type, escalation_level) DO NOTHING
                """, UUID.randomUUID().toString(), text(ticket, "id"), type, sqlTimestamp(now),
                Math.toIntExact(Math.min(overdue, Integer.MAX_VALUE)));
    }

    private TicketPage listTickets(
            String actorId, boolean agents, int page, int size, String status, String priority, String search) {
        if (page < 0 || size < 1 || size > 100) throw new IllegalArgumentException("Page must be non-negative and size 1-100.");
        List<Object> args = new ArrayList<>();
        StringBuilder where = new StringBuilder(" WHERE 1=1 ");
        if (!agents) {
            where.append("AND owner_id = ? ");
            args.add(actorId);
        }
        if (status != null && !status.isBlank()) {
            if (!STATUSES.contains(status)) throw new IllegalArgumentException("Invalid ticket status filter.");
            where.append("AND status = ? ");
            args.add(status);
        }
        if (priority != null && !priority.isBlank()) {
            if (!PRIORITIES.contains(priority)) throw new IllegalArgumentException("Invalid ticket priority filter.");
            where.append("AND priority = ? ");
            args.add(priority);
        }
        if (search != null && !search.isBlank()) {
            where.append("AND (subject ILIKE ? OR id = ?) ");
            args.add("%" + search.trim().substring(0, Math.min(search.trim().length(), 120)) + "%");
            args.add(search.trim());
        }
        if (agents && !isAdmin(actorId)) {
            where.append("AND (assigned_agent_id = ? OR assigned_agent_id IS NULL) ");
            args.add(actorId);
        }
        long total = jdbc.queryForObject("SELECT count(*) FROM support_tickets " + where, Long.class, args.toArray());
        int offset = Math.multiplyExact(page, size);
        args.add(size);
        args.add(offset);
        List<TicketSummary> content = jdbc.query("SELECT " + TICKET_COLUMNS + " FROM support_tickets " + where
                        + " ORDER BY updated_at DESC, id LIMIT ? OFFSET ?", (rs, row) -> summary(
                        rs.getString("id"), rs.getString("subject"), rs.getString("category"),
                        rs.getString("priority"), rs.getString("status"), rs.getString("assigned_agent_id"),
                        rs.getTimestamp("created_at").toInstant(), rs.getTimestamp("updated_at").toInstant(),
                        rs.getTimestamp("first_response_due_at").toInstant(), rs.getTimestamp("resolution_due_at").toInstant(),
                        rs.getTimestamp("first_response_at") == null, rs.getTimestamp("resolved_at") == null), args.toArray());
        return new TicketPage(content, page, size, total, (int) Math.ceil((double) total / size));
    }

    private TicketDetails details(String ticketId, String actorId, boolean agent) {
        Map<String, Object> ticket = agent ? ticketById(ticketId) : ticketForCustomer(ticketId, actorId);
        TicketSummary summary = summary(text(ticket, "id"), text(ticket, "subject"), text(ticket, "category"),
                text(ticket, "priority"), text(ticket, "status"), nullableText(ticket.get("assigned_agent_id")),
                timestamp(ticket.get("created_at")), timestamp(ticket.get("updated_at")),
                timestamp(ticket.get("first_response_due_at")), timestamp(ticket.get("resolution_due_at")),
                ticket.get("first_response_at") == null, ticket.get("resolved_at") == null);
        List<TicketMessage> messages = jdbc.query("""
                SELECT id, author_user_id, visibility, body, created_at FROM support_ticket_messages
                WHERE ticket_id = ? AND (visibility = 'public' OR ? = TRUE)
                ORDER BY created_at, id
                """, (rs, row) -> new TicketMessage(rs.getString(1), rs.getString(2), rs.getString(3),
                rs.getString(4), rs.getTimestamp(5).toInstant()), ticketId, agent);
        List<TicketActivity> activity = jdbc.query("""
                SELECT id, actor_user_id, event_type, from_value, to_value, created_at
                FROM support_ticket_activity
                WHERE ticket_id = ? AND (visibility = 'public' OR ? = TRUE)
                ORDER BY created_at, id
                """, (rs, row) -> new TicketActivity(rs.getString(1), rs.getString(2), rs.getString(3),
                rs.getString(4), rs.getString(5), rs.getTimestamp(6).toInstant()), ticketId, agent);
        List<TicketAttachment> attachments = jdbc.query("""
                SELECT id, file_name, content_type, file_size, encode(checksum_sha256, 'hex'),
                       uploader_user_id, uploaded_at
                FROM support_ticket_attachments WHERE ticket_id = ? ORDER BY uploaded_at
                """, (rs, row) -> new TicketAttachment(rs.getString(1), rs.getString(2), rs.getString(3),
                rs.getLong(4), rs.getString(5), rs.getString(6), rs.getTimestamp(7).toInstant()), ticketId);
        Map<String, Object> diagnostics = null;
        if (ticket.get("diagnostics_json") != null) {
            try {
                diagnostics = objectMapper.readValue(text(ticket, "diagnostics_json"),
                        new TypeReference<>() { });
            } catch (JsonProcessingException ex) {
                throw new IllegalStateException("Stored support diagnostics are invalid.", ex);
            }
        }
        return new TicketDetails(summary, messages, activity, attachments, diagnostics);
    }

    private TicketSummary summary(
            String id, String subject, String category, String priority, String status, String assigned,
            Instant created, Instant updated, Instant responseDue, Instant resolutionDue,
            boolean noResponse, boolean unresolved) {
        Instant now = Instant.now();
        return new TicketSummary(id, subject, category, priority, status, assigned, created, updated,
                responseDue, resolutionDue, noResponse && responseDue.isBefore(now)
                        && !status.equals("waiting_customer"),
                unresolved && resolutionDue.isBefore(now) && !status.equals("waiting_customer"));
    }

    private Map<String, Object> ticketForCustomer(String id, String ownerId) {
        try {
            return jdbc.queryForMap("SELECT " + TICKET_COLUMNS + " FROM support_tickets WHERE id = ? AND owner_id = ?",
                    id, ownerId);
        } catch (EmptyResultDataAccessException ex) {
            throw new ResourceNotFoundException("Support ticket not found.");
        }
    }

    private Map<String, Object> ticketById(String id) {
        try {
            return jdbc.queryForMap("SELECT " + TICKET_COLUMNS + " FROM support_tickets WHERE id = ?", id);
        } catch (EmptyResultDataAccessException ex) {
            throw new ResourceNotFoundException("Support ticket not found.");
        }
    }

    private void resumeSla(Map<String, Object> ticket, Instant now) {
        Object pausedAt = ticket.get("sla_paused_at");
        if (pausedAt == null) return;
        SlaPolicy policy = policy(text(ticket, "priority"));
        long pausedMinutes = businessMinutes(timestamp(pausedAt), now, policy);
        Instant responseDue = timestamp(ticket.get("first_response_due_at"));
        Instant resolutionDue = timestamp(ticket.get("resolution_due_at"));
        if (ticket.get("first_response_at") == null
                && timestamp(ticket.get("first_response_due_at")).isAfter(timestamp(pausedAt))) {
            responseDue = deadline(responseDue, pausedMinutes, policy);
        }
        if (ticket.get("resolved_at") == null
                && timestamp(ticket.get("resolution_due_at")).isAfter(timestamp(pausedAt))) {
            resolutionDue = deadline(resolutionDue, pausedMinutes, policy);
        }
        jdbc.update("""
                UPDATE support_tickets SET sla_paused_at = NULL,
                    sla_paused_business_minutes = sla_paused_business_minutes + ?,
                    first_response_due_at = ?, resolution_due_at = ?, updated_at = now()
                WHERE id = ?
                """, pausedMinutes, sqlTimestamp(responseDue), sqlTimestamp(resolutionDue), text(ticket, "id"));
        ticket.put("sla_paused_at", null);
        ticket.put("first_response_due_at", responseDue);
        ticket.put("resolution_due_at", resolutionDue);
    }

    private Instant deadline(Instant start, long minutes, SlaPolicy policy) {
        return slaCalculator.addBusinessMinutes(start, minutes, ZoneId.of(policy.timezoneId()),
                policy.businessStart(), policy.businessEnd(), businessDays(policy.businessDaysMask()), holidays());
    }

    private long businessMinutes(Instant start, Instant end, SlaPolicy policy) {
        return slaCalculator.businessMinutesBetween(start, end, ZoneId.of(policy.timezoneId()),
                policy.businessStart(), policy.businessEnd(), businessDays(policy.businessDaysMask()), holidays());
    }

    private Set<LocalDate> holidays() {
        return Set.copyOf(jdbc.query("SELECT holiday_date FROM support_business_holidays",
                (rs, row) -> rs.getDate(1).toLocalDate()));
    }

    private SlaPolicy policy(String priority) {
        try {
            return jdbc.queryForObject("""
                    SELECT priority, first_response_minutes, resolution_minutes, timezone_id,
                           business_start, business_end, business_days_mask, escalation_after_minutes,
                           escalation_target_agent_id
                    FROM support_sla_policies WHERE priority = ?
                    """, (rs, row) -> new SlaPolicy(rs.getString(1), rs.getInt(2), rs.getInt(3),
                    rs.getString(4), rs.getTime(5).toLocalTime(), rs.getTime(6).toLocalTime(),
                    rs.getInt(7), rs.getInt(8), rs.getString(9)), priority);
        } catch (EmptyResultDataAccessException ex) {
            throw new IllegalStateException("SLA policy is not configured for priority " + priority + ".");
        }
    }

    private EscalationRule escalationRule(String priority, int level) {
        List<EscalationRule> rules = jdbc.query("""
                SELECT priority, escalation_level, overdue_business_minutes, target_agent_id, enabled
                FROM support_sla_escalation_rules
                WHERE priority = ? AND escalation_level = ?
                """, (rs, row) -> new EscalationRule(rs.getString(1), rs.getInt(2),
                rs.getInt(3), rs.getString(4), rs.getBoolean(5)), priority, level);
        return rules.isEmpty() ? null : rules.getFirst();
    }

    private boolean categoryExists(String category) {
        return jdbc.queryForObject("SELECT count(*) FROM support_ticket_categories WHERE category_key = ? AND active",
                Integer.class, category) > 0;
    }

    private boolean isAgent(String userId) {
        return jdbc.queryForObject("SELECT count(*) FROM support_agents WHERE user_id = ? AND active",
                Integer.class, userId) > 0;
    }

    private boolean isActiveAgent(String userId) {
        return isAgent(userId);
    }

    private boolean isAdmin(String userId) {
        return jdbc.queryForObject(
                "SELECT count(*) FROM support_agents WHERE user_id = ? AND active AND role = 'admin'",
                Integer.class, userId) > 0;
    }

    private void requireAgent(String userId, boolean adminRequired) {
        try {
            String role = jdbc.queryForObject(
                    "SELECT role FROM support_agents WHERE user_id = ? AND active", String.class, userId);
            if (adminRequired && !role.equals("admin")) {
                throw new org.springframework.security.access.AccessDeniedException("Support administrator access is required.");
            }
        } catch (EmptyResultDataAccessException ex) {
            throw new org.springframework.security.access.AccessDeniedException("Active support-agent access is required.");
        }
    }

    private void validateStatusTransition(String previous, String next) {
        if (previous.equals(next)) return;
        if (previous.equals("closed") || previous.equals("resolved")) {
            throw new IllegalArgumentException("Closed or resolved tickets must be reopened by a customer reply before editing.");
        }
        if (next.equals("open") && !previous.equals("in_progress")) {
            throw new IllegalArgumentException("Ticket cannot transition to open from its current status.");
        }
    }

    private void addMessage(String ticketId, String authorId, String visibility, String body) {
        jdbc.update("""
                INSERT INTO support_ticket_messages (id, ticket_id, author_user_id, visibility, body)
                VALUES (?, ?, ?, ?, ?)
                """, UUID.randomUUID().toString(), ticketId, authorId, visibility, body);
    }

    private void addActivity(
            String ticketId, String actorId, String event, String visibility, String from, String to) {
        jdbc.update("""
                INSERT INTO support_ticket_activity
                    (id, ticket_id, actor_user_id, event_type, visibility, from_value, to_value)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """, UUID.randomUUID().toString(), ticketId, actorId, event, visibility, from, to);
    }

    private void addNotification(String ticketId, String recipientId, String event) {
        jdbc.update("""
                INSERT INTO support_notification_outbox
                    (id, ticket_id, recipient_user_id, event_type, delivery_status)
                VALUES (?, ?, ?, ?, 'provider_unconfigured')
                """, UUID.randomUUID().toString(), ticketId, recipientId, event);
    }

    private AttachmentMetadata attachmentMetadata(String id) {
        Map<String, Object> row = jdbc.queryForMap("""
                SELECT id, file_name, content_type, file_size, encode(checksum_sha256, 'hex') AS checksum
                FROM support_ticket_attachments WHERE id = ?
                """, id);
        return new AttachmentMetadata(text(row, "id"), text(row, "file_name"), text(row, "content_type"),
                number(row, "file_size"), text(row, "checksum"));
    }

    private static Set<DayOfWeek> businessDays(int mask) {
        EnumSet<DayOfWeek> days = EnumSet.noneOf(DayOfWeek.class);
        for (DayOfWeek day : DayOfWeek.values()) {
            if ((mask & (1 << (day.getValue() - 1))) != 0) days.add(day);
        }
        return days;
    }

    private static Map<String, Object> sanitizeDiagnostics(Map<String, Object> input) {
        Map<String, Object> safe = new LinkedHashMap<>();
        if (input != null) {
            for (Map.Entry<String, String> allowed : DIAGNOSTIC_LABELS.entrySet()) {
                Object value = input.get(allowed.getKey());
                if (value instanceof Number number && number.longValue() >= 0
                        && number.longValue() <= Integer.MAX_VALUE) {
                    safe.put(allowed.getValue(), number.longValue());
                } else if (allowed.getKey().equals("sqliteIntegrityResult")
                        && value instanceof String result
                        && Set.of("ok", "unknown", "error").contains(result.toLowerCase(Locale.ROOT))) {
                    safe.put(allowed.getValue(), result.toLowerCase(Locale.ROOT));
                }
            }
        }
        safe.put("redactionGuarantees", Map.of(
                "passwordsExcluded", true, "passwordHashesAndSaltsExcluded", true,
                "sessionAndRefreshTokensExcluded", true, "emailsAndCredentialsExcluded", true,
                "rawFinancialNotesExcluded", true));
        return safe;
    }

    private String serializeDiagnostics(Map<String, Object> diagnostics) {
        try {
            return objectMapper.writeValueAsString(diagnostics);
        } catch (JsonProcessingException ex) {
            throw new IllegalStateException("Sanitized support diagnostics could not be serialized.", ex);
        }
    }

    private static String validateAttachment(String fileName, String declaredType, byte[] bytes) {
        String extension = fileName.substring(fileName.lastIndexOf('.') + 1).toLowerCase(Locale.ROOT);
        String detected;
        if (startsWith(bytes, new byte[] {'%', 'P', 'D', 'F', '-'})) {
            detected = "application/pdf";
        } else if (bytes.length >= 8 && bytes[0] == (byte) 0x89 && bytes[1] == 'P'
                && bytes[2] == 'N' && bytes[3] == 'G' && bytes[4] == 13 && bytes[5] == 10
                && bytes[6] == 26 && bytes[7] == 10) {
            detected = "image/png";
        } else if (bytes.length >= 3 && bytes[0] == (byte) 0xff && bytes[1] == (byte) 0xd8
                && bytes[2] == (byte) 0xff) {
            detected = "image/jpeg";
        } else {
            for (byte value : bytes) if (value == 0) throw new IllegalArgumentException("Attachment type is not supported.");
            try {
                StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                        .onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(bytes));
            } catch (CharacterCodingException ex) {
                throw new IllegalArgumentException("Attachment type is not supported.", ex);
            }
            detected = "text/plain";
        }
        boolean extensionMatches = switch (detected) {
            case "application/pdf" -> extension.equals("pdf");
            case "image/png" -> extension.equals("png");
            case "image/jpeg" -> extension.equals("jpg") || extension.equals("jpeg");
            default -> extension.equals("txt");
        };
        String declared = declaredType == null ? "" : declaredType.split(";", 2)[0].trim().toLowerCase(Locale.ROOT);
        if (!extensionMatches || (!declared.isEmpty() && !declared.equals("application/octet-stream")
                && !declared.equals(detected))) {
            throw new IllegalArgumentException("Attachment file name or content type does not match its content.");
        }
        return detected;
    }

    private static boolean startsWith(byte[] bytes, byte[] prefix) {
        if (bytes.length < prefix.length) return false;
        for (int i = 0; i < prefix.length; i++) if (bytes[i] != prefix[i]) return false;
        return true;
    }

    private static String safeFileName(String input) {
        if (input == null || input.isBlank()) throw new IllegalArgumentException("Attachment filename is required.");
        String name = input.replace('\\', '/');
        name = name.substring(name.lastIndexOf('/') + 1).trim();
        if (name.length() > 255 || name.chars().anyMatch(Character::isISOControl)) {
            throw new IllegalArgumentException("Attachment filename is invalid.");
        }
        return name;
    }

    private static byte[] sha256(byte[] content) {
        try {
            return MessageDigest.getInstance("SHA-256").digest(content);
        } catch (NoSuchAlgorithmException ex) {
            throw new IllegalStateException("SHA-256 is unavailable.", ex);
        }
    }

    private static String requiredText(String value, int max, String field) {
        if (value == null || value.trim().isEmpty() || value.trim().length() > max) {
            throw new IllegalArgumentException(field + " must contain between 1 and " + max + " characters.");
        }
        return value.trim();
    }

    private static String text(Map<String, Object> row, String column) {
        Object value = row.get(column);
        return value == null ? "" : value.toString();
    }

    private static String nullableText(Object value) {
        return value == null ? null : value.toString();
    }

    private static long number(Map<String, Object> row, String column) {
        return ((Number) row.get(column)).longValue();
    }

    private static Instant timestamp(Object value) {
        if (value instanceof Instant instant) return instant;
        if (value instanceof java.sql.Timestamp timestamp) return timestamp.toInstant();
        if (value instanceof java.time.OffsetDateTime offset) return offset.toInstant();
        if (value instanceof java.time.ZonedDateTime zoned) return zoned.toInstant();
        throw new IllegalStateException("Unexpected database timestamp value.");
    }

    private static java.sql.Timestamp sqlTimestamp(Instant value) {
        return java.sql.Timestamp.from(value);
    }

    public record AttachmentContent(String fileName, String contentType, byte[] bytes) {
        public AttachmentContent {
            bytes = bytes.clone();
        }
        @Override public byte[] bytes() { return bytes.clone(); }
    }
}
