package com.personalfinance.features.accounts.repository;

import com.personalfinance.features.accounts.entity.AccountAdjustmentEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

public interface AccountAdjustmentRepository extends JpaRepository<AccountAdjustmentEntity, String> {
    List<AccountAdjustmentEntity> findAllByOwnerIdAndAccountIdOrderByCreatedAtDescIdDesc(
            String ownerId, String accountId);
}
