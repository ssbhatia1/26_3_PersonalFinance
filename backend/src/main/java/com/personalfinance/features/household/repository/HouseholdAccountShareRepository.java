package com.personalfinance.features.household.repository;

import com.personalfinance.features.household.entity.HouseholdAccountShareEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface HouseholdAccountShareRepository extends JpaRepository<HouseholdAccountShareEntity, String> {
    List<HouseholdAccountShareEntity> findAllByHouseholdIdAndRevokedAtIsNull(String householdId);
    Optional<HouseholdAccountShareEntity> findByHouseholdIdAndAccountId(String householdId, String accountId);
    Optional<HouseholdAccountShareEntity> findByIdAndHouseholdId(String id, String householdId);

    @Query("""
            select s
            from HouseholdAccountShareEntity s
            where s.accountId = :accountId
              and s.revokedAt is null
              and exists (
                    select 1
                    from HouseholdMemberEntity m
                    where m.householdId = s.householdId
                      and m.userId = :userId
                      and m.status = 'active'
              )
            """)
    List<HouseholdAccountShareEntity> findActiveSharesForAccountAndMember(
            @Param("accountId") String accountId,
            @Param("userId") String userId);

    @Query("""
            select s
            from HouseholdAccountShareEntity s
            where s.revokedAt is null
              and exists (
                    select 1
                    from HouseholdMemberEntity m
                    where m.householdId = s.householdId
                      and m.userId = :userId
                      and m.status = 'active'
              )
            """)
    List<HouseholdAccountShareEntity> findActiveSharesForMember(
            @Param("userId") String userId);
}
