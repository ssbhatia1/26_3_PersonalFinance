package com.personalfinance.features.support;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.datatype.jsr310.JavaTimeModule;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.budgets.repository.BudgetRepository;
import com.personalfinance.features.categories.repository.CategoryRepository;
import com.personalfinance.features.support.dto.SupportDtos.CreateSupportRequest;
import com.personalfinance.features.support.entity.SupportRequestEntity;
import com.personalfinance.features.support.repository.SupportRequestRepository;
import com.personalfinance.features.support.service.SupportService;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class SupportServiceTest {
    private final SupportRequestRepository supportRepo = mock(SupportRequestRepository.class);
    private final AccountRepository accountRepo = mock(AccountRepository.class);
    private final TransactionRepository txRepo = mock(TransactionRepository.class);
    private final CategoryRepository categoryRepo = mock(CategoryRepository.class);
    private final BudgetRepository budgetRepo = mock(BudgetRepository.class);
    private final ObjectMapper mapper = new ObjectMapper().registerModule(new JavaTimeModule());
    private final SupportService service = new SupportService(
            supportRepo, accountRepo, txRepo, categoryRepo, budgetRepo, mapper);

    @Test
    void createsDraftWithSanitizedDiagnosticsAndRedactionGuarantees() {
        when(accountRepo.findAllByOwnerIdAndDeletedAtIsNullOrderByCreatedAtDesc("u1")).thenReturn(List.of());
        when(txRepo.findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc("u1")).thenReturn(List.of());
        when(categoryRepo.findAllByOwnerIdAndDeletedAtIsNullOrderByNameAsc("u1")).thenReturn(List.of());
        when(budgetRepo.findAllWithSpendByOwner("u1")).thenReturn(List.of());
        when(supportRepo.save(any(SupportRequestEntity.class))).thenAnswer(inv -> inv.getArgument(0));

        var response = service.createRequest("u1", new CreateSupportRequest(
                "Need integrity report", "data_recovery", "Checking local counts", true));

        assertThat(response.status()).isEqualTo("local_draft");
        assertThat(response.diagnosticSnapshotJson()).contains("passwordsExcluded");
        assertThat(response.diagnosticSnapshotJson()).contains("tokensExcluded");
    }

    @Test
    void enforcesOwnerIsolationOnDelete() {
        when(supportRepo.findByIdAndOwnerId("req1", "u2")).thenReturn(Optional.empty());
        assertThatThrownBy(() -> service.deleteRequest("u2", "req1"))
                .isInstanceOf(ResourceNotFoundException.class);
    }

    @Test
    void rejectsInvalidCategoryOrStatusAndRespectsDiagnosticsOptOut() {
        assertThatThrownBy(() -> service.createRequest("u1", new CreateSupportRequest(
                "Subject", "invalid_category", "Details", false)))
                .isInstanceOf(IllegalArgumentException.class);

        assertThatThrownBy(() -> service.updateStatus("u1", "req1", "invalid_status"))
                .isInstanceOf(IllegalArgumentException.class);

        when(supportRepo.save(any(SupportRequestEntity.class))).thenAnswer(inv -> inv.getArgument(0));
        var optOut = service.createRequest("u1", new CreateSupportRequest(
                "Opt out", "other", "No diagnostics", false));
        assertThat(optOut.includeSanitizedDiagnostics()).isFalse();
        assertThat(optOut.diagnosticSnapshotJson()).isNull();
    }
}
