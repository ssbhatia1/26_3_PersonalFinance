package com.personalfinance.features.accounts.repository;

import com.personalfinance.features.accounts.entity.AccountEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface AccountRepository extends JpaRepository<AccountEntity, String> {

    List<AccountEntity> findAllByOwnerIdAndDeletedAtIsNullOrderByCreatedAtDesc(
            String ownerId);

    Optional<AccountEntity> findByIdAndOwnerIdAndDeletedAtIsNull(
            String id, String ownerId);
}