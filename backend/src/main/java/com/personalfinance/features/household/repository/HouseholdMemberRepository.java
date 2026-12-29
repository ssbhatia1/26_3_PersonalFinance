package com.personalfinance.features.household.repository;

import com.personalfinance.features.household.entity.HouseholdMemberEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface HouseholdMemberRepository extends JpaRepository<HouseholdMemberEntity, String> {
    List<HouseholdMemberEntity> findAllByUserIdAndStatus(String userId, String status);
    List<HouseholdMemberEntity> findAllByHouseholdIdOrderByJoinedAtAsc(String householdId);
    Optional<HouseholdMemberEntity> findByHouseholdIdAndUserId(String householdId, String userId);
    Optional<HouseholdMemberEntity> findByIdAndHouseholdId(String id, String householdId);

    @Query("""
            select m
            from HouseholdMemberEntity m
            where m.householdId = :householdId
              and m.userId = :userId
              and m.status = 'active'
            """)
    Optional<HouseholdMemberEntity> findActiveMembership(
            @Param("householdId") String householdId,
            @Param("userId") String userId);
}
