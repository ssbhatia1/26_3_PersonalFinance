package com.personalfinance.features.loans.repository;

import com.personalfinance.features.loans.entity.LoanEntity;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface LoanRepository extends JpaRepository<LoanEntity, String> {
    List<LoanEntity> findAllByOwnerIdAndDeletedAtIsNullOrderByStartDateDesc(String ownerId);
    Optional<LoanEntity> findByIdAndOwnerIdAndDeletedAtIsNull(String id, String ownerId);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select l from LoanEntity l where l.id = :id and l.ownerId = :ownerId and l.deletedAt is null")
    Optional<LoanEntity> findForUpdate(@Param("id") String id, @Param("ownerId") String ownerId);

    @Query(value = "select exists (select 1 from loan_repayments where owner_id = :ownerId and loan_id = :loanId)",
            nativeQuery = true)
    boolean hasRepayments(@Param("ownerId") String ownerId, @Param("loanId") String loanId);

    @Query(value = """
            select r.loan_id, coalesce(sum(r.payment_minor), 0), coalesce(sum(r.principal_minor), 0),
                   coalesce(sum(r.interest_minor), 0)
            from loan_repayments r left join transactions t
              on t.owner_id = r.owner_id and t.id = r.transaction_id
            where r.owner_id = :ownerId and r.loan_id in (:loanIds)
              and (r.transaction_id is null or (t.id is not null and t.deleted_at is null and t.status <> 'reversed'))
            group by r.loan_id
            """, nativeQuery = true)
    List<Object[]> repaymentTotals(@Param("ownerId") String ownerId, @Param("loanIds") List<String> loanIds);
}
