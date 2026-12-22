package com.personalfinance.features.investments.repository;

import com.personalfinance.features.investments.entity.InvestmentEntity;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface InvestmentRepository extends JpaRepository<InvestmentEntity, String> {
    @Query("""
            select i from InvestmentEntity i
            where i.ownerId = :ownerId and i.deletedAt is null
              and (:type is null or i.type = :type)
              and (:status is null or i.status = :status)
            order by i.startDate desc, i.createdAt desc
            """)
    List<InvestmentEntity> findActiveByOwnerAndFilters(@Param("ownerId") String ownerId,
            @Param("type") String type, @Param("status") String status);

    List<InvestmentEntity> findAllByOwnerIdAndDeletedAtIsNullOrderByStartDateDescCreatedAtDesc(String ownerId);
    Optional<InvestmentEntity> findByIdAndOwnerIdAndDeletedAtIsNull(String id, String ownerId);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select i from InvestmentEntity i where i.id = :id and i.ownerId = :ownerId and i.deletedAt is null")
    Optional<InvestmentEntity> findForUpdate(@Param("id") String id, @Param("ownerId") String ownerId);
}
