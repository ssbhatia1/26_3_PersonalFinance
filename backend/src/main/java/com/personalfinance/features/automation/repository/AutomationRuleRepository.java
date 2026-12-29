package com.personalfinance.features.automation.repository;

import com.personalfinance.features.automation.entity.AutomationRuleEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface AutomationRuleRepository extends JpaRepository<AutomationRuleEntity, String> {
    List<AutomationRuleEntity> findAllByOwnerIdOrderByPriorityAscCreatedAtAsc(String ownerId);
    List<AutomationRuleEntity> findAllByOwnerIdAndEnabledTrueOrderByPriorityAscCreatedAtAsc(String ownerId);
    Optional<AutomationRuleEntity> findByIdAndOwnerId(String id, String ownerId);
}
