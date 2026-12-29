package com.personalfinance.features.support.service;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.budgets.repository.BudgetRepository;
import com.personalfinance.features.categories.repository.CategoryRepository;
import com.personalfinance.features.support.dto.SupportDtos.CreateSupportRequest;
import com.personalfinance.features.support.dto.SupportDtos.DataIntegrityDiagnosticsResponse;
import com.personalfinance.features.support.dto.SupportDtos.SupportRequestResponse;
import com.personalfinance.features.support.entity.SupportRequestEntity;
import com.personalfinance.features.support.repository.SupportRequestRepository;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

/**
 * Persists user-scoped support request drafts and generates strictly sanitized
 * data-integrity diagnostics. Never includes passwords, JWTs, refresh tokens,
 * database credentials, or API secrets.
 */
@Service
public class SupportService {
    private static final Set<String> VALID_CATEGORIES = Set.of(
            "bug_report", "data_recovery", "billing_inquiry", "feature_feedback", "other");
    private static final Set<String> VALID_STATUSES = Set.of(
            "local_draft", "ready_to_export", "exported_for_support");
    private static final String HELPDESK_NOTICE =
            "Requests are stored as local/server drafts. No live remote helpdesk, SLA queue, "
                    + "or external support agent integration is connected.";

    private final SupportRequestRepository supportRequestRepository;
    private final AccountRepository accountRepository;
    private final TransactionRepository transactionRepository;
    private final CategoryRepository categoryRepository;
    private final BudgetRepository budgetRepository;
    private final ObjectMapper objectMapper;

    public SupportService(
            SupportRequestRepository supportRequestRepository,
            AccountRepository accountRepository,
            TransactionRepository transactionRepository,
            CategoryRepository categoryRepository,
            BudgetRepository budgetRepository,
            ObjectMapper objectMapper) {
        this.supportRequestRepository = supportRequestRepository;
        this.accountRepository = accountRepository;
        this.transactionRepository = transactionRepository;
        this.categoryRepository = categoryRepository;
        this.budgetRepository = budgetRepository;
        this.objectMapper = objectMapper;
    }

    @Transactional(readOnly = true)
    public List<SupportRequestResponse> listRequests(String ownerId) {
        return supportRequestRepository.findAllByOwnerIdOrderByCreatedAtDesc(ownerId).stream()
                .map(SupportService::toResponse)
                .toList();
    }

    @Transactional
    public SupportRequestResponse createRequest(String ownerId, CreateSupportRequest request) {
        String subject = request.subject().trim();
        String description = request.description().trim();
        if (subject.isEmpty() || description.isEmpty()) {
            throw new IllegalArgumentException("Subject and description are required");
        }
        if (request.category() == null || !VALID_CATEGORIES.contains(request.category())) {
            throw new IllegalArgumentException("Invalid support category: " + request.category());
        }
        String snapshotJson = null;
        if (request.includeSanitizedDiagnostics()) {
            snapshotJson = serializeDiagnostics(buildDiagnostics(ownerId));
        }
        SupportRequestEntity entity = new SupportRequestEntity(
                UUID.randomUUID().toString(),
                ownerId,
                subject,
                request.category(),
                description,
                "local_draft",
                request.includeSanitizedDiagnostics(),
                snapshotJson);
        return toResponse(supportRequestRepository.save(entity));
    }

    @Transactional
    public SupportRequestResponse updateStatus(String ownerId, String requestId, String status) {
        if (status == null || !VALID_STATUSES.contains(status)) {
            throw new IllegalArgumentException("Invalid support request status: " + status);
        }
        SupportRequestEntity entity = supportRequestRepository.findByIdAndOwnerId(requestId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Support request not found"));
        entity.updateStatus(status);
        return toResponse(supportRequestRepository.save(entity));
    }

    @Transactional
    public void deleteRequest(String ownerId, String requestId) {
        SupportRequestEntity entity = supportRequestRepository.findByIdAndOwnerId(requestId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Support request not found"));
        supportRequestRepository.delete(entity);
    }

    @Transactional(readOnly = true)
    public DataIntegrityDiagnosticsResponse buildDiagnostics(String ownerId) {
        long accounts = accountRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByCreatedAtDesc(ownerId).size();
        long transactions = transactionRepository
                .findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc(ownerId).size();
        long categories = categoryRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByNameAsc(ownerId).size();
        long budgets = budgetRepository.findAllWithSpendByOwner(ownerId).size();

        Map<String, Boolean> redaction = new LinkedHashMap<>();
        redaction.put("passwordsExcluded", true);
        redaction.put("tokensExcluded", true);
        redaction.put("credentialsExcluded", true);
        redaction.put("rawTransactionNotesExcluded", true);

        return new DataIntegrityDiagnosticsResponse(
                Instant.now(),
                accounts,
                transactions,
                categories,
                budgets,
                redaction,
                HELPDESK_NOTICE);
    }

    private String serializeDiagnostics(DataIntegrityDiagnosticsResponse diagnostics) {
        try {
            return objectMapper.writeValueAsString(diagnostics);
        } catch (JsonProcessingException e) {
            throw new IllegalStateException("Failed to serialize sanitized diagnostics", e);
        }
    }

    private static SupportRequestResponse toResponse(SupportRequestEntity entity) {
        return new SupportRequestResponse(
                entity.getId(),
                entity.getSubject(),
                entity.getCategory(),
                entity.getDescription(),
                entity.getStatus(),
                entity.isIncludeSanitizedDiagnostics(),
                entity.getDiagnosticSnapshotJson(),
                entity.getCreatedAt(),
                entity.getUpdatedAt());
    }
}
