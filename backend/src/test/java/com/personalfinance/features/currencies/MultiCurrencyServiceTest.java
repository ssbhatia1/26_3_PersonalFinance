package com.personalfinance.features.currencies;

import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.currencies.dto.MultiCurrencyDtos.ConvertAmountRequest;
import com.personalfinance.features.currencies.dto.MultiCurrencyDtos.ConvertedAmountResponse;
import com.personalfinance.features.currencies.dto.MultiCurrencyDtos.ExchangeRateResponse;
import com.personalfinance.features.currencies.dto.MultiCurrencyDtos.UpsertExchangeRateRequest;
import com.personalfinance.features.currencies.entity.ExchangeRateEntity;
import com.personalfinance.features.currencies.repository.ExchangeRateRepository;
import com.personalfinance.features.currencies.service.MultiCurrencyService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.math.BigDecimal;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class MultiCurrencyServiceTest {
    private static final Instant NOW = Instant.parse("2026-12-28T12:00:00Z");

    @Mock
    private ExchangeRateRepository exchangeRateRepository;

    private MultiCurrencyService service;

    @BeforeEach
    void setUp() {
        service = new MultiCurrencyService(
                exchangeRateRepository,
                24L,
                Clock.fixed(NOW, ZoneOffset.UTC)
        );
    }

    @Test
    void convertHandlesZeroTwoAndThreeDecimalCurrencies() {
        ExchangeRateEntity usdToJpy = new ExchangeRateEntity(
                "fx-1",
                "user-1",
                "USD",
                "JPY",
                new BigDecimal("151.25500000"),
                "ECB",
                NOW.minus(1, ChronoUnit.HOURS)
        );
        when(exchangeRateRepository.findByOwnerIdAndBaseCurrencyAndQuoteCurrency("user-1", "USD", "JPY"))
                .thenReturn(Optional.of(usdToJpy));

        ConvertedAmountResponse jpyResult = service.convert(
                "user-1",
                new ConvertAmountRequest(new BigDecimal("10.00"), "USD", "JPY", false)
        );
        assertEquals(new BigDecimal("1513"), jpyResult.convertedAmount());
        assertEquals(1513L, jpyResult.convertedMinorUnits());
        assertEquals("ECB", jpyResult.source());
        assertFalse(jpyResult.stale());

        ExchangeRateEntity usdToBhd = new ExchangeRateEntity(
                "fx-2",
                "user-1",
                "USD",
                "BHD",
                new BigDecimal("0.37690000"),
                "CBB",
                NOW.minus(2, ChronoUnit.HOURS)
        );
        when(exchangeRateRepository.findByOwnerIdAndBaseCurrencyAndQuoteCurrency("user-1", "USD", "BHD"))
                .thenReturn(Optional.of(usdToBhd));

        ConvertedAmountResponse bhdResult = service.convert(
                "user-1",
                new ConvertAmountRequest(new BigDecimal("10.00"), "USD", "BHD", false)
        );
        assertEquals(new BigDecimal("3.769"), bhdResult.convertedAmount());
        assertEquals(3769L, bhdResult.convertedMinorUnits());
    }

    @Test
    void convertRejectsMissingOrStaleRateUnlessExplicitlyAllowed() {
        when(exchangeRateRepository.findByOwnerIdAndBaseCurrencyAndQuoteCurrency("user-1", "EUR", "INR"))
                .thenReturn(Optional.empty());
        assertThrows(
                ResourceNotFoundException.class,
                () -> service.convert("user-1", new ConvertAmountRequest(new BigDecimal("50"), "EUR", "INR", false))
        );

        ExchangeRateEntity staleRate = new ExchangeRateEntity(
                "fx-stale",
                "user-1",
                "USD",
                "INR",
                new BigDecimal("84.50000000"),
                "Manual",
                NOW.minus(30, ChronoUnit.HOURS)
        );
        when(exchangeRateRepository.findByOwnerIdAndBaseCurrencyAndQuoteCurrency("user-1", "USD", "INR"))
                .thenReturn(Optional.of(staleRate));

        assertThrows(
                IllegalStateException.class,
                () -> service.convert("user-1", new ConvertAmountRequest(new BigDecimal("100"), "USD", "INR", false))
        );

        ConvertedAmountResponse allowed = service.convert(
                "user-1",
                new ConvertAmountRequest(new BigDecimal("100"), "USD", "INR", true)
        );
        assertTrue(allowed.stale());
        assertEquals(new BigDecimal("8450.00"), allowed.convertedAmount());
    }

    @Test
    void sameCurrencyFastPathPreservesOriginalAmount() {
        ConvertedAmountResponse res = service.convert(
                "user-1",
                new ConvertAmountRequest(new BigDecimal("123.45"), "USD", "USD", false)
        );
        assertEquals(new BigDecimal("123.45"), res.originalAmount());
        assertEquals(new BigDecimal("123.45"), res.convertedAmount());
        assertEquals("identity", res.source());
        assertFalse(res.stale());
    }

    @Test
    void exchangeRateIsStaleExactlyAtMaximumAge() {
        ExchangeRateEntity boundaryRate = new ExchangeRateEntity(
                "fx-boundary",
                "user-1",
                "USD",
                "INR",
                new BigDecimal("84.50000000"),
                "Test",
                NOW.minus(24, ChronoUnit.HOURS)
        );
        when(exchangeRateRepository.findByOwnerIdAndBaseCurrencyAndQuoteCurrency("user-1", "USD", "INR"))
                .thenReturn(Optional.of(boundaryRate));

        assertThrows(
                IllegalStateException.class,
                () -> service.convert("user-1", new ConvertAmountRequest(new BigDecimal("100"), "USD", "INR", false))
        );
    }

    @Test
    void upsertAndDeleteEnforceValidationAndOwnerIsolation() {
        assertThrows(
                IllegalArgumentException.class,
                () -> service.upsertRate("user-1", new UpsertExchangeRateRequest("USD", "USD", BigDecimal.ONE, "Manual", NOW))
        );
        assertThrows(
                IllegalArgumentException.class,
                () -> service.upsertRate("user-1", new UpsertExchangeRateRequest("ZZZ", "USD", BigDecimal.ONE, "Manual", NOW))
        );
        assertThrows(
                IllegalArgumentException.class,
                () -> service.upsertRate("user-1", new UpsertExchangeRateRequest("USD", "INR", BigDecimal.ZERO, "Manual", NOW))
        );

        when(exchangeRateRepository.findByOwnerIdAndBaseCurrencyAndQuoteCurrency("user-1", "USD", "INR"))
                .thenReturn(Optional.empty());
        when(exchangeRateRepository.save(any(ExchangeRateEntity.class)))
                .thenAnswer(inv -> inv.getArgument(0));

        ExchangeRateResponse saved = service.upsertRate(
                "user-1",
                new UpsertExchangeRateRequest("usd", "inr", new BigDecimal("84.125"), "RBI", NOW)
        );
        assertEquals("USD", saved.baseCurrency());
        assertEquals("INR", saved.quoteCurrency());
        assertEquals("RBI", saved.source());

        when(exchangeRateRepository.findByIdAndOwnerId("fx-other", "user-1"))
                .thenReturn(Optional.empty());
        assertThrows(ResourceNotFoundException.class, () -> service.deleteRate("user-1", "fx-other"));
        verify(exchangeRateRepository).findByIdAndOwnerId("fx-other", "user-1");
    }
}
