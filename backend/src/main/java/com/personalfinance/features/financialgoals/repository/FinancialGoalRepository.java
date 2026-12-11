package com.personalfinance.features.financialgoals.repository;

import com.personalfinance.features.financialgoals.entity.FinancialGoalEntity;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface FinancialGoalRepository extends JpaRepository<FinancialGoalEntity, String> {
    List<FinancialGoalEntity> findAllByOwnerIdAndDeletedAtIsNullOrderByTargetDateAscCreatedAtAsc(String ownerId);
    Optional<FinancialGoalEntity> findByIdAndOwnerIdAndDeletedAtIsNull(String id, String ownerId);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select g from FinancialGoalEntity g where g.id = :id and g.ownerId = :ownerId and g.deletedAt is null")
    Optional<FinancialGoalEntity> findForUpdate(@Param("id") String id, @Param("ownerId") String ownerId);
}
