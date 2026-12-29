package com.personalfinance.features.automation.repository;

import com.personalfinance.features.automation.entity.AutomationRuleExecutionEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

public interface AutomationRuleExecutionRepository extends JpaRepository<AutomationRuleExecutionEntity, String> {
    boolean existsByOwnerIdAndRuleIdAndDedupKey(String ownerId, String ruleId, String dedupKey);
    List<AutomationRuleExecutionEntity> findTop100ByOwnerIdOrderByExecutedAtDesc(String ownerId);
}
