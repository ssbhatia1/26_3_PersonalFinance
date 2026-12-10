package com.personalfinance.features.accounts.repository;

import com.personalfinance.features.accounts.entity.Account;
import org.springframework.data.jpa.repository.JpaRepository;

public interface AccountRepository extends JpaRepository<Account, Long> {

    boolean existsByAccountName(String accountName);
}