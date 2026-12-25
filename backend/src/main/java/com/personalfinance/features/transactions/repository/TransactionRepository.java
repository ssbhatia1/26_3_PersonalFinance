package com.personalfinance.features.transactions.repository;

import com.personalfinance.features.transactions.entity.TransactionEntity;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface TransactionRepository extends JpaRepository<TransactionEntity, String> {

    boolean existsByOwnerIdAndReferenceNumberAndDeletedAtIsNull(String ownerId, String referenceNumber);
    List<TransactionEntity> findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc(String ownerId);
    Optional<TransactionEntity> findByIdAndOwnerIdAndDeletedAtIsNull(String id, String ownerId);
    Optional<TransactionEntity> findByIdAndDeletedAtIsNull(String id);

    @Query("""
            select t
            from TransactionEntity t
            where t.deletedAt is null
              and (t.sourceAccountId in :accountIds
                   or t.destinationAccountId in :accountIds)
            order by t.occurredAtUtc desc, t.id desc
            """)
    List<TransactionEntity> findAllByAccessibleAccountIds(
            @Param("accountIds") List<String> accountIds);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select t from TransactionEntity t where t.id = :id and t.ownerId = :ownerId and t.deletedAt is null")
    Optional<TransactionEntity> findForUpdate(@Param("id") String id, @Param("ownerId") String ownerId);
}
