package com.personalfinance.features.categorization;

import com.personalfinance.common.response.ApiResponse;
import com.personalfinance.common.security.CurrentUserContext;
import com.personalfinance.features.transactions.entity.TransactionEntity;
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
@RequestMapping("/api/v1/categorization")
public class CategorizationController {
    private final TransactionRepository transactions;
    private final CurrentUserContext currentUserContext;

    public CategorizationController(TransactionRepository transactions,
                                    CurrentUserContext currentUserContext) {
        this.transactions = transactions;
        this.currentUserContext = currentUserContext;
    }

    @PostMapping("/suggest")
    public ApiResponse<List<Map<String, Object>>> suggest(@RequestBody Map<String, Object> body) {
        String owner = currentUserContext.requireCurrentPrincipalName();
        String keyword = String.valueOf(body.getOrDefault("keyword", "")).trim().toLowerCase();
        String categoryId = String.valueOf(body.getOrDefault("categoryId", ""));
        if (keyword.isBlank() || categoryId.isBlank()) {
            throw new IllegalArgumentException("keyword and categoryId are required");
        }

        List<Map<String, Object>> suggestions = new ArrayList<>();
        for (TransactionEntity tx : transactions.findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc(owner)) {
            if (tx.getType() != TransactionType.EXPENSE || tx.getCategoryId() != null) continue;
            String searchable = ((tx.getDescription() == null ? "" : tx.getDescription()) + " "
                    + (tx.getPayeePayer() == null ? "" : tx.getPayeePayer())).toLowerCase();
            if (searchable.contains(keyword)) {
                suggestions.add(Map.of(
                        "transactionId", tx.getId(),
                        "suggestedCategoryId", categoryId,
                        "confidence", 0.85,
                        "reason", "Matched rule keyword \"" + keyword + "\"",
                        "requiresConfirmation", true
                ));
            }
        }
        return ApiResponse.ok("Suggestions calculated", suggestions);
    }
}
