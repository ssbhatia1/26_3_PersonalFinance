package com.personalfinance.features.budgets.repository;

import com.personalfinance.features.budgets.entity.BudgetEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface BudgetRepository extends JpaRepository<BudgetEntity, String> {
    @Query("""
            select new com.personalfinance.features.budgets.repository.BudgetSpendRow(b, coalesce(sum(t.amountMinor), 0L))
            from BudgetEntity b
            left join com.personalfinance.features.transactions.entity.TransactionEntity t on
              t.ownerId = b.ownerId and t.deletedAt is null and t.status = 'completed' and t.type = 'expense'
              and t.currencyCode = b.currencyCode and t.localDate >= b.startDate and t.localDate <= b.endDate
              and ((b.scope = 'category' and t.categoryId = b.categoryId)
                or (b.scope = 'account' and t.sourceAccountId = b.accountId)
                or b.scope = 'overall')
            where b.ownerId = :ownerId and b.deletedAt is null
            group by b.id, b.ownerId, b.name, b.scope, b.periodType, b.categoryId, b.accountId,
              b.amountLimitMinor, b.currencyCode, b.startDate, b.endDate, b.recurring,
              b.createdAt, b.updatedAt, b.deletedAt, b.serverRevision
            order by b.startDate desc, b.createdAt desc
            """)
    List<BudgetSpendRow> findAllWithSpendByOwner(@Param("ownerId") String ownerId);

    @Query("""
            select new com.personalfinance.features.budgets.repository.BudgetSpendRow(b, coalesce(sum(t.amountMinor), 0L))
            from BudgetEntity b
            left join com.personalfinance.features.transactions.entity.TransactionEntity t on
              t.ownerId = b.ownerId and t.deletedAt is null and t.status = 'completed' and t.type = 'expense'
              and t.currencyCode = b.currencyCode and t.localDate >= b.startDate and t.localDate <= b.endDate
              and ((b.scope = 'category' and t.categoryId = b.categoryId)
                or (b.scope = 'account' and t.sourceAccountId = b.accountId)
                or b.scope = 'overall')
            where b.id = :id and b.ownerId = :ownerId and b.deletedAt is null
            group by b.id, b.ownerId, b.name, b.scope, b.periodType, b.categoryId, b.accountId,
              b.amountLimitMinor, b.currencyCode, b.startDate, b.endDate, b.recurring,
              b.createdAt, b.updatedAt, b.deletedAt, b.serverRevision
            """)
    Optional<BudgetSpendRow> findSummary(@Param("ownerId") String ownerId, @Param("id") String id);

    Optional<BudgetEntity> findByIdAndOwnerIdAndDeletedAtIsNull(String id, String ownerId);
}
