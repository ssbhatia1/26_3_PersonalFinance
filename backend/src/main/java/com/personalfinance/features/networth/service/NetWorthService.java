package com.personalfinance.features.networth.service;

import com.personalfinance.common.money.CurrencyMoney;
import com.personalfinance.features.accounts.entity.AccountEntity;
import com.personalfinance.features.accounts.entity.AccountStatus;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.investments.entity.InvestmentEntity;
import com.personalfinance.features.investments.entity.InvestmentStatus;
import com.personalfinance.features.investments.repository.InvestmentRepository;
import com.personalfinance.features.loans.entity.LoanEntity;
import com.personalfinance.features.loans.entity.LoanStatus;
import com.personalfinance.features.loans.entity.LoanType;
import com.personalfinance.features.loans.repository.LoanRepository;
import com.personalfinance.features.networth.dto.NetWorthDtos.CurrencyNetWorthBreakdown;
import com.personalfinance.features.networth.dto.NetWorthDtos.NetWorthSummaryResponse;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.TreeMap;

/**
 * Computes deterministic, currency-separated Net Worth summaries from canonical
 * accounts, investments, and loans. Never sums different currencies.
 */
@Service
public class NetWorthService {
    private final AccountRepository accountRepository;
    private final InvestmentRepository investmentRepository;
    private final LoanRepository loanRepository;

    public NetWorthService(
            AccountRepository accountRepository,
            InvestmentRepository investmentRepository,
            LoanRepository loanRepository
    ) {
        this.accountRepository = accountRepository;
        this.investmentRepository = investmentRepository;
        this.loanRepository = loanRepository;
    }

    @Transactional(readOnly = true)
    public NetWorthSummaryResponse summarize(String ownerId, String currencyFilter) {
        String normalizedFilter = (currencyFilter == null || currencyFilter.isBlank())
                ? null
                : CurrencyMoney.normalizeAndValidate(currencyFilter, "currencyCode");

        Map<String, Acc> byCurrency = new TreeMap<>();

        for (AccountEntity acct : accountRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByCreatedAtDesc(ownerId)) {
            if (acct.getStatus() == AccountStatus.CLOSED) {
                continue;
            }
            String cur = acct.getCurrencyCode().trim().toUpperCase(Locale.ROOT);
            if (normalizedFilter != null && !normalizedFilter.equals(cur)) {
                continue;
            }
            Acc acc = byCurrency.computeIfAbsent(cur, k -> new Acc());
            long bal = acct.getCurrentBalanceMinor();
            String type = acct.getType() == null ? "" : acct.getType().trim().toLowerCase(Locale.ROOT);
            if ("credit_card".equals(type) || "credit".equals(type)) {
                acc.creditCardLiabilities = CurrencyMoney.addMinorExact(acc.creditCardLiabilities, Math.abs(bal));
            } else if ("loan".equals(type)) {
                acc.borrowedLoans = CurrencyMoney.addMinorExact(acc.borrowedLoans, Math.abs(bal));
            } else if (bal >= 0) {
                acc.liquidAssets = CurrencyMoney.addMinorExact(acc.liquidAssets, bal);
            } else {
                acc.creditCardLiabilities = CurrencyMoney.addMinorExact(acc.creditCardLiabilities, Math.abs(bal));
            }
        }

        for (InvestmentEntity inv : investmentRepository
                .findAllByOwnerIdAndDeletedAtIsNullOrderByStartDateDescCreatedAtDesc(ownerId)) {
            if (inv.getStatus() != InvestmentStatus.ACTIVE) {
                continue;
            }
            String cur = inv.getCurrencyCode().trim().toUpperCase(Locale.ROOT);
            if (normalizedFilter != null && !normalizedFilter.equals(cur)) {
                continue;
            }
            Acc acc = byCurrency.computeIfAbsent(cur, k -> new Acc());
            acc.investmentAssets = CurrencyMoney.addMinorExact(acc.investmentAssets, inv.getCurrentValueMinor());
        }

        for (LoanEntity loan : loanRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByStartDateDesc(ownerId)) {
            if (loan.getStatus() != LoanStatus.ACTIVE) {
                continue;
            }
            String cur = loan.getCurrencyCode().trim().toUpperCase(Locale.ROOT);
            if (normalizedFilter != null && !normalizedFilter.equals(cur)) {
                continue;
            }
            Acc acc = byCurrency.computeIfAbsent(cur, k -> new Acc());
            if (loan.getLoanType() == LoanType.LENT) {
                acc.lentReceivables = CurrencyMoney.addMinorExact(acc.lentReceivables, loan.getOutstandingMinor());
            } else {
                acc.borrowedLoans = CurrencyMoney.addMinorExact(acc.borrowedLoans, loan.getOutstandingMinor());
            }
        }

        List<CurrencyNetWorthBreakdown> breakdowns = byCurrency.entrySet().stream()
                .map(entry -> {
                    Acc a = entry.getValue();
                    long totalAssets = CurrencyMoney.addMinorExact(
                            CurrencyMoney.addMinorExact(a.liquidAssets, a.investmentAssets),
                            a.lentReceivables
                    );
                    long totalLiabilities = CurrencyMoney.addMinorExact(a.creditCardLiabilities, a.borrowedLoans);
                    long netWorth = CurrencyMoney.subtractMinorExact(totalAssets, totalLiabilities);
                    return new CurrencyNetWorthBreakdown(
                            entry.getKey(),
                            a.liquidAssets,
                            a.investmentAssets,
                            a.lentReceivables,
                            totalAssets,
                            a.creditCardLiabilities,
                            a.borrowedLoans,
                            totalLiabilities,
                            netWorth
                    );
                })
                .toList();

        return new NetWorthSummaryResponse(
                Instant.now(),
                breakdowns,
                List.of(
                        "Net Worth = (Liquid Cash/Bank + Active Investments + Lent Receivables) - (Credit Card Balances + Active Borrowed Loans).",
                        "Amounts are grouped strictly per ISO currency and never summed across currencies."
                )
        );
    }

    private static final class Acc {
        long liquidAssets;
        long investmentAssets;
        long lentReceivables;
        long creditCardLiabilities;
        long borrowedLoans;
    }
}
