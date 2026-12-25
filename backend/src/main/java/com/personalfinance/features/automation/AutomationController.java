package com.personalfinance.features.automation;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.transactions.entity.TransactionEntity;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/v1/automation")
public class AutomationController {
    private final TransactionRepository transactions;
    private final CurrentUserContext currentUserContext;

    public AutomationController(TransactionRepository transactions,
                                CurrentUserContext currentUserContext) {
        this.transactions = transactions;
        this.currentUserContext = currentUserContext;
    }

    @PostMapping("/dry-run")
    public ApiResponse<Map<String, Object>> dryRun(@RequestBody Map<String, Object> body) {
        String owner = currentUserContext.requireCurrentPrincipalName();
        double threshold;
        try {
            threshold = Double.parseDouble(String.valueOf(body.getOrDefault("threshold", "0")));
        } catch (NumberFormatException exception) {
            throw new IllegalArgumentException("threshold must be numeric");
        }
        threshold = Math.max(0, threshold);
        long thresholdMinor = Math.round(threshold * 100);
        List<String> matches = new ArrayList<>();
        for (TransactionEntity tx : transactions.findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc(owner)) {
            if (tx.getType() == TransactionType.EXPENSE
                    && tx.getStatus() == TransactionStatus.COMPLETED
                    && tx.getAmountMinor() > thresholdMinor) {
                matches.add(tx.getId());
            }
        }
        return ApiResponse.ok("Dry run completed", Map.of(
                "action", "flag_for_review",
                "wouldTriggerCount", matches.size(),
                "transactionIds", matches,
                "ledgerMutations", 0
        ));
    }
}
