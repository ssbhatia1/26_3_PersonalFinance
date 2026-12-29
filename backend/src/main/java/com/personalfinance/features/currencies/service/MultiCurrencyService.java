package com.personalfinance.features.currencies.service;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.common.money.CurrencyMoney;
import com.personalfinance.features.currencies.dto.MultiCurrencyDtos.ConvertAmountRequest;
import com.personalfinance.features.currencies.dto.MultiCurrencyDtos.ConvertedAmountResponse;
import com.personalfinance.features.currencies.dto.MultiCurrencyDtos.ExchangeRateResponse;
import com.personalfinance.features.currencies.dto.MultiCurrencyDtos.UpsertExchangeRateRequest;
import com.personalfinance.features.currencies.entity.ExchangeRateEntity;
import com.personalfinance.features.currencies.repository.ExchangeRateRepository;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

@Service
public class MultiCurrencyService {
    private final ExchangeRateRepository exchangeRateRepository;
    private final long maxRateAgeHours;
    private final Clock clock;

    @Autowired
    public MultiCurrencyService(
            ExchangeRateRepository exchangeRateRepository,
            @Value("${app.currencies.max-rate-age-hours:24}") long maxRateAgeHours
    ) {
        this(exchangeRateRepository, maxRateAgeHours, Clock.systemUTC());
    }

    public MultiCurrencyService(
            ExchangeRateRepository exchangeRateRepository,
            long maxRateAgeHours,
            Clock clock
    ) {
        this.exchangeRateRepository = exchangeRateRepository;
        this.maxRateAgeHours = maxRateAgeHours > 0 ? maxRateAgeHours : 24L;
        this.clock = clock;
    }

    @Transactional(readOnly = true)
    public List<ExchangeRateResponse> listRates(String ownerId) {
        Instant now = clock.instant();
        return exchangeRateRepository
                .findAllByOwnerIdOrderByBaseCurrencyAscQuoteCurrencyAsc(ownerId)
                .stream()
                .map(entity -> toResponse(entity, now))
                .toList();
    }

    @Transactional
    public ExchangeRateResponse upsertRate(String ownerId, UpsertExchangeRateRequest request) {
        String base = CurrencyMoney.normalizeAndValidate(request.baseCurrency(), "baseCurrency");
        String quote = CurrencyMoney.normalizeAndValidate(request.quoteCurrency(), "quoteCurrency");
        if (base.equals(quote)) {
            throw new IllegalArgumentException("baseCurrency and quoteCurrency must be different");
        }
        if (request.rate() == null || request.rate().compareTo(BigDecimal.ZERO) <= 0) {
            throw new IllegalArgumentException("rate must be positive");
        }
        String source = request.source() == null ? "" : request.source().trim();
        if (source.isEmpty() || source.length() > 120) {
            throw new IllegalArgumentException("source must be 1 to 120 characters");
        }

        BigDecimal normalizedRate = request.rate().setScale(8, RoundingMode.HALF_UP);
        if (normalizedRate.compareTo(BigDecimal.ZERO) <= 0) {
            throw new IllegalArgumentException("rate must be greater than 0.00000000");
        }

        Instant effectiveAt = request.effectiveAtUtc() != null
                ? request.effectiveAtUtc()
                : clock.instant();

        ExchangeRateEntity entity = exchangeRateRepository
                .findByOwnerIdAndBaseCurrencyAndQuoteCurrency(ownerId, base, quote)
                .map(existing -> {
                    existing.updateRate(normalizedRate, source, effectiveAt);
                    return existing;
                })
                .orElseGet(() -> new ExchangeRateEntity(
                        UUID.randomUUID().toString(),
                        ownerId,
                        base,
                        quote,
                        normalizedRate,
                        source,
                        effectiveAt
                ));

        ExchangeRateEntity saved = exchangeRateRepository.save(entity);
        return toResponse(saved, clock.instant());
    }

    @Transactional
    public void deleteRate(String ownerId, String id) {
        ExchangeRateEntity existing = exchangeRateRepository.findByIdAndOwnerId(id, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Exchange rate not found: " + id));
        exchangeRateRepository.delete(existing);
    }

    @Transactional(readOnly = true)
    public ConvertedAmountResponse convert(String ownerId, ConvertAmountRequest request) {
        if (request.amount() == null || request.amount().compareTo(BigDecimal.ZERO) < 0) {
            throw new IllegalArgumentException("amount must be non-negative");
        }
        String fromCurrency = CurrencyMoney.normalizeAndValidate(request.fromCurrency(), "fromCurrency");
        String toCurrency = CurrencyMoney.normalizeAndValidate(request.toCurrency(), "toCurrency");

        BigDecimal normalizedOriginal = CurrencyMoney.roundMajor(request.amount(), fromCurrency);
        long originalMinorUnits = CurrencyMoney.toMinorUnits(normalizedOriginal, fromCurrency);
        Instant now = clock.instant();

        if (fromCurrency.equals(toCurrency)) {
            return new ConvertedAmountResponse(
                    normalizedOriginal,
                    fromCurrency,
                    originalMinorUnits,
                    normalizedOriginal,
                    toCurrency,
                    originalMinorUnits,
                    BigDecimal.ONE.setScale(8, RoundingMode.HALF_UP),
                    "identity",
                    now,
                    false
            );
        }

        ExchangeRateEntity rateEntity = exchangeRateRepository
                .findByOwnerIdAndBaseCurrencyAndQuoteCurrency(ownerId, fromCurrency, toCurrency)
                .orElseThrow(() -> new ResourceNotFoundException(
                        "No recorded exchange rate for " + fromCurrency + " -> " + toCurrency
                ));

        boolean stale = isStale(rateEntity.getEffectiveAtUtc(), now);
        boolean allowStale = Boolean.TRUE.equals(request.allowStaleRate());
        if (stale && !allowStale) {
            throw new IllegalStateException(
                    "Recorded exchange rate for " + fromCurrency + " -> " + toCurrency
                            + " is stale (effectiveAtUtc=" + rateEntity.getEffectiveAtUtc() + ")"
            );
        }

        BigDecimal rawConverted = normalizedOriginal.multiply(rateEntity.getRate());
        BigDecimal convertedMajor = CurrencyMoney.roundMajor(rawConverted, toCurrency);
        long convertedMinorUnits = CurrencyMoney.toMinorUnits(convertedMajor, toCurrency);

        return new ConvertedAmountResponse(
                normalizedOriginal,
                fromCurrency,
                originalMinorUnits,
                convertedMajor,
                toCurrency,
                convertedMinorUnits,
                rateEntity.getRate(),
                rateEntity.getSource(),
                rateEntity.getEffectiveAtUtc(),
                stale
        );
    }

    private ExchangeRateResponse toResponse(ExchangeRateEntity entity, Instant now) {
        return new ExchangeRateResponse(
                entity.getId(),
                entity.getBaseCurrency(),
                entity.getQuoteCurrency(),
                entity.getRate(),
                entity.getSource(),
                entity.getEffectiveAtUtc(),
                isStale(entity.getEffectiveAtUtc(), now),
                entity.getCreatedAt(),
                entity.getUpdatedAt()
        );
    }

    private boolean isStale(Instant effectiveAtUtc, Instant now) {
        Duration age = Duration.between(effectiveAtUtc, now);
        return age.compareTo(Duration.ofHours(maxRateAgeHours)) >= 0;
    }
}
