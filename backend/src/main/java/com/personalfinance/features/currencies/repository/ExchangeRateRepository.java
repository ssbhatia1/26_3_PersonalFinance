package com.personalfinance.features.currencies.repository;

import com.personalfinance.features.currencies.entity.ExchangeRateEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface ExchangeRateRepository extends JpaRepository<ExchangeRateEntity, String> {
    List<ExchangeRateEntity> findAllByOwnerIdOrderByBaseCurrencyAscQuoteCurrencyAsc(String ownerId);

    Optional<ExchangeRateEntity> findByOwnerIdAndBaseCurrencyAndQuoteCurrency(
            String ownerId,
            String baseCurrency,
            String quoteCurrency
    );

    Optional<ExchangeRateEntity> findByIdAndOwnerId(String id, String ownerId);
}
