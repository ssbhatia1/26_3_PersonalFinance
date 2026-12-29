package com.personalfinance.features.household.repository;

import com.personalfinance.features.household.entity.HouseholdEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

public interface HouseholdRepository extends JpaRepository<HouseholdEntity, String> {
    List<HouseholdEntity> findAllByIdInOrderByCreatedAtDesc(List<String> ids);
}
