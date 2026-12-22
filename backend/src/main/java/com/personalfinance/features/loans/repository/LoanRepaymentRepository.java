package com.personalfinance.features.loans.repository;

import com.personalfinance.features.loans.entity.LoanRepaymentEntity;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface LoanRepaymentRepository extends JpaRepository<LoanRepaymentEntity, String> {
    boolean existsByOwnerIdAndLoanId(String ownerId, String loanId);
    List<LoanRepaymentEntity> findAllByOwnerIdAndLoanIdOrderByPaymentDateDescCreatedAtDesc(String ownerId, String loanId);
    Optional<LoanRepaymentEntity> findByIdAndOwnerIdAndLoanId(String id, String ownerId, String loanId);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select r from LoanRepaymentEntity r where r.id = :id and r.ownerId = :ownerId and r.loanId = :loanId")
    Optional<LoanRepaymentEntity> findForUpdate(@Param("id") String id, @Param("ownerId") String ownerId,
                                                @Param("loanId") String loanId);

    @Query(value = """
            select r.id from loan_repayments r join transactions t
              on t.owner_id = r.owner_id and t.id = r.transaction_id
            where r.owner_id = :ownerId and r.id in (:repaymentIds)
              and (t.status = 'reversed' or t.deleted_at is not null)
            """, nativeQuery = true)
    List<String> findReversedIds(@Param("ownerId") String ownerId, @Param("repaymentIds") List<String> repaymentIds);
}
