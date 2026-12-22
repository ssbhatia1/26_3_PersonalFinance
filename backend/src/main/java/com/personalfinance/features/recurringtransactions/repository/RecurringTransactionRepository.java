package com.personalfinance.features.recurringtransactions.repository;

import com.personalfinance.features.recurringtransactions.entity.RecurringTransactionEntity;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.data.domain.Pageable;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

public interface RecurringTransactionRepository extends JpaRepository<RecurringTransactionEntity, String> {
    List<RecurringTransactionEntity> findAllByOwnerIdAndDeletedAtIsNullOrderByNextExecutionDateAsc(String ownerId);
    Optional<RecurringTransactionEntity> findByIdAndOwnerIdAndDeletedAtIsNull(String id, String ownerId);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select r from RecurringTransactionEntity r where r.id = :id and r.ownerId = :ownerId and r.deletedAt is null")
    Optional<RecurringTransactionEntity> findForUpdate(@Param("id") String id, @Param("ownerId") String ownerId);

    @Query("select r.id from RecurringTransactionEntity r where r.ownerId = :ownerId "
            + "and r.deletedAt is null and r.active = true and r.nextExecutionDate <= :today "
            + "order by r.nextExecutionDate asc")
    List<String> findDueIds(@Param("ownerId") String ownerId, @Param("today") LocalDate today);

    @Query("select r.ownerId as ownerId, r.id as id from RecurringTransactionEntity r "
            + "where r.deletedAt is null and r.active = true and r.nextExecutionDate <= :today "
            + "order by r.nextExecutionDate asc, r.id asc")
    List<DueScheduleCandidate> findDueCandidates(@Param("today") LocalDate today, Pageable pageable);

    interface DueScheduleCandidate {
        String getOwnerId();
        String getId();
    }
}
