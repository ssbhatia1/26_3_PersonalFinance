package com.personalfinance.features.users.repository;

import com.personalfinance.features.users.entity.UserEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Optional;

public interface UserRepository extends JpaRepository<UserEntity, String> {
    Optional<UserEntity> findByEmailIgnoreCaseAndDeletedAtIsNull(String email);
    boolean existsByEmailIgnoreCase(String email);
    Optional<UserEntity> findByIdAndDeletedAtIsNull(String id);
}
