package com.personalfinance.features.accounts.repository;

import com.personalfinance.features.accounts.entity.AccountEntity;
import jakarta.persistence.LockModeType;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface AccountRepository extends JpaRepository<AccountEntity, String> {
    List<AccountEntity> findAllByOwnerIdAndDeletedAtIsNullOrderByCreatedAtDesc(String ownerId);

    List<AccountEntity> findAllByIdInAndDeletedAtIsNullOrderByCreatedAtDesc(List<String> ids);

    Optional<AccountEntity> findByIdAndOwnerIdAndDeletedAtIsNull(String id, String ownerId);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select a from AccountEntity a where a.id = :id and a.ownerId = :ownerId and a.deletedAt is null")
    Optional<AccountEntity> findForUpdate(@Param("id") String id, @Param("ownerId") String ownerId);

    @Query("""
            select a from AccountEntity a
            where a.ownerId = :ownerId
              and a.deletedAt is null
              and (:status is null or a.status = :status)
              and (:type is null or a.type = :type)
              and (:currencyCode is null or a.currencyCode = :currencyCode)
              and (:searchPattern is null
                   or lower(a.name) like :searchPattern
                   or lower(coalesce(a.institution, '')) like :searchPattern)
            order by a.createdAt desc, a.id desc
            """)
    List<AccountEntity> findFiltered(
            @Param("ownerId") String ownerId,
            @Param("status") String status,
            @Param("type") String type,
            @Param("currencyCode") String currencyCode,
            @Param("searchPattern") String searchPattern);

    @Query(value = """
            select a from AccountEntity a
            where a.ownerId = :ownerId
              and a.deletedAt is null
              and (:status is null or a.status = :status)
              and (:type is null or a.type = :type)
              and (:currencyCode is null or a.currencyCode = :currencyCode)
              and (:searchPattern is null
                   or lower(a.name) like :searchPattern
                   or lower(coalesce(a.institution, '')) like :searchPattern)
            """,
            countQuery = """
            select count(a) from AccountEntity a
            where a.ownerId = :ownerId
              and a.deletedAt is null
              and (:status is null or a.status = :status)
              and (:type is null or a.type = :type)
              and (:currencyCode is null or a.currencyCode = :currencyCode)
              and (:searchPattern is null
                   or lower(a.name) like :searchPattern
                   or lower(coalesce(a.institution, '')) like :searchPattern)
            """)
    Page<AccountEntity> findFilteredPage(
            @Param("ownerId") String ownerId,
            @Param("status") String status,
            @Param("type") String type,
            @Param("currencyCode") String currencyCode,
            @Param("searchPattern") String searchPattern,
            Pageable pageable);

    @Query(value = """
            SELECT EXISTS (
                SELECT 1 FROM transactions
                WHERE owner_id = :ownerId AND deleted_at IS NULL
                  AND (source_account_id = :accountId OR destination_account_id = :accountId)
            )
            OR EXISTS (
                SELECT 1 FROM recurring_transactions
                WHERE owner_id = :ownerId AND deleted_at IS NULL
                  AND (source_account_id = :accountId OR destination_account_id = :accountId)
            )
            OR EXISTS (
                SELECT 1 FROM budgets
                WHERE owner_id = :ownerId AND deleted_at IS NULL AND account_id = :accountId
            )
            OR EXISTS (
                SELECT 1 FROM loans
                WHERE owner_id = :ownerId AND deleted_at IS NULL AND account_id = :accountId
            )
            OR EXISTS (
                SELECT 1 FROM loan_repayments lr
                JOIN loans l ON l.owner_id = lr.owner_id AND l.id = lr.loan_id
                WHERE lr.owner_id = :ownerId AND lr.account_id = :accountId AND l.deleted_at IS NULL
            )
            OR EXISTS (
                SELECT 1 FROM payment_records pr
                JOIN recurring_transactions r ON r.owner_id = pr.owner_id AND r.id = pr.recurring_transaction_id
                WHERE pr.owner_id = :ownerId AND r.deleted_at IS NULL
                  AND (pr.source_account_id = :accountId OR pr.destination_account_id = :accountId)
            )
            OR EXISTS (
                SELECT 1 FROM financial_goals
                WHERE owner_id = :ownerId AND deleted_at IS NULL AND linked_account_id = :accountId
            )
            OR EXISTS (
                SELECT 1 FROM investments
                WHERE owner_id = :ownerId AND deleted_at IS NULL AND account_id = :accountId
            )
            OR EXISTS (
                SELECT 1 FROM attachments
                WHERE owner_id = :ownerId AND deleted_at IS NULL AND account_id = :accountId
            )
            OR EXISTS (
                SELECT 1 FROM account_adjustments aa
                LEFT JOIN transactions t ON t.owner_id = aa.owner_id AND t.id = aa.transaction_id
                WHERE aa.owner_id = :ownerId AND aa.account_id = :accountId
                  AND (aa.transaction_id IS NULL OR t.deleted_at IS NULL)
            )
            OR EXISTS (
                SELECT 1 FROM household_account_shares hs
                WHERE hs.owner_user_id = :ownerId
                  AND hs.account_id = :accountId
                  AND hs.revoked_at IS NULL
            )
            """, nativeQuery = true)
    boolean hasActiveReferences(@Param("ownerId") String ownerId, @Param("accountId") String accountId);
}
