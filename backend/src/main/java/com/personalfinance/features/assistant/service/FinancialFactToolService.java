package com.personalfinance.features.assistant.service;

import com.personalfinance.features.accounts.entity.AccountEntity;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.budgets.entity.BudgetEntity;
import com.personalfinance.features.budgets.repository.BudgetRepository;
import com.personalfinance.features.budgets.repository.BudgetSpendRow;
import com.personalfinance.features.categories.entity.CategoryEntity;
import com.personalfinance.features.categories.repository.CategoryRepository;
import com.personalfinance.features.financialgoals.entity.FinancialGoalEntity;
import com.personalfinance.features.financialgoals.repository.FinancialGoalRepository;
import com.personalfinance.features.loans.entity.LoanEntity;
import com.personalfinance.features.loans.repository.LoanRepository;
import com.personalfinance.features.recurringtransactions.entity.RecurringTransactionEntity;
import com.personalfinance.features.recurringtransactions.repository.RecurringTransactionRepository;
import com.personalfinance.features.transactions.entity.TransactionEntity;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.repository.TransactionRepository;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.TreeMap;

/**
 * Read-only deterministic financial fact and insight calculator for Module #36.
 * All monetary math is performed here in integer minor units grouped by ISO currency,
 * never guessed by an LLM and never mutating financial records.
 */
@Service
public class FinancialFactToolService {
    private final AccountRepository accountRepository;
    private final TransactionRepository transactionRepository;
    private final CategoryRepository categoryRepository;
    private final BudgetRepository budgetRepository;
    private final RecurringTransactionRepository recurringRepository;
    private final LoanRepository loanRepository;
    private final FinancialGoalRepository goalRepository;

    public FinancialFactToolService(
            AccountRepository accountRepository,
            TransactionRepository transactionRepository,
            CategoryRepository categoryRepository,
            BudgetRepository budgetRepository,
            RecurringTransactionRepository recurringRepository,
            LoanRepository loanRepository,
            FinancialGoalRepository goalRepository) {
        this.accountRepository = accountRepository;
        this.transactionRepository = transactionRepository;
        this.categoryRepository = categoryRepository;
        this.budgetRepository = budgetRepository;
        this.recurringRepository = recurringRepository;
        this.loanRepository = loanRepository;
        this.goalRepository = goalRepository;
    }

    public String detectIntent(String question) {
        String q = question == null ? "" : question.toLowerCase(Locale.ROOT);
        if (q.contains("balance") || q.contains("account")) return "account_balances";
        if (q.contains("budget")) return "budget_utilization";
        if (q.contains("category") || q.contains("categories") || q.contains("largest expense")) return "top_categories";
        if (q.contains("recurring") || q.contains("bill") || q.contains("subscription")) return "recurring_and_bills";
        if (q.contains("loan") || q.contains("debt") || q.contains("repayment")) return "debt_summary";
        if (q.contains("save") || q.contains("saving") || q.contains("goal")) return "savings_goals";
        if (q.contains("change") || q.contains("trend") || q.contains("unusual") || q.contains("compare")) return "spending_trends";
        if (q.contains("income") || q.contains("earn")) return "income_summary";
        if (q.contains("spend") || q.contains("expense") || q.contains("cash flow")) return "spending_and_cashflow";
        return "financial_overview";
    }

    @Transactional(readOnly = true)
    public FactBundle gatherFacts(
            String ownerId,
            String intent,
            LocalDate periodStart,
            LocalDate periodEnd,
            String currencyFilter) {
        LocalDate start = periodStart != null ? periodStart : LocalDate.now().withDayOfMonth(1);
        LocalDate end = periodEnd != null ? periodEnd : LocalDate.now();
        if (end.isBefore(start)) {
            throw new IllegalArgumentException("periodEnd must not be before periodStart.");
        }
        String normalizedCurrency = currencyFilter == null || currencyFilter.isBlank()
                ? null : currencyFilter.trim().toUpperCase(Locale.ROOT);

        List<AccountEntity> accounts = accountRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByCreatedAtDesc(ownerId);
        List<TransactionEntity> transactions = transactionRepository
                .findAllByOwnerIdAndDeletedAtIsNullOrderByOccurredAtUtcDescIdDesc(ownerId);
        Map<String, String> categoryNames = new HashMap<>();
        for (CategoryEntity c : categoryRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByNameAsc(ownerId)) {
            categoryNames.put(c.getId(), c.getName());
        }

        // 1. Account balances by currency (never summed across currencies)
        Map<String, Long> balancesByCurrency = new TreeMap<>();
        List<Map<String, Object>> accountSummaries = new ArrayList<>();
        for (AccountEntity a : accounts) {
            String cur = a.getCurrencyCode().trim().toUpperCase(Locale.ROOT);
            if (normalizedCurrency != null && !normalizedCurrency.equals(cur)) continue;
            balancesByCurrency.merge(cur, a.getCurrentBalanceMinor(), Long::sum);
            Map<String, Object> row = new LinkedHashMap<>();
            row.put("name", a.getName());
            row.put("type", a.getType());
            row.put("currency", cur);
            row.put("balanceMinor", a.getCurrentBalanceMinor());
            accountSummaries.add(row);
        }

        // 2. Period income, expense, top categories, and prior-period comparison
        long days = Math.max(1L, java.time.temporal.ChronoUnit.DAYS.between(start, end) + 1L);
        LocalDate prevEnd = start.minusDays(1);
        LocalDate prevStart = prevEnd.minusDays(days - 1);

        Map<String, Long> incomeByCur = new TreeMap<>();
        Map<String, Long> expenseByCur = new TreeMap<>();
        Map<String, Long> prevExpenseByCur = new TreeMap<>();
        Map<String, Map<String, Long>> expenseByCatPerCur = new TreeMap<>();
        int completedPeriodCount = 0;

        for (TransactionEntity tx : transactions) {
            if (tx.getStatus() != TransactionStatus.COMPLETED) continue;
            LocalDate d = tx.getLocalDate();
            if (d == null) continue;
            String cur = tx.getCurrencyCode().trim().toUpperCase(Locale.ROOT);
            if (normalizedCurrency != null && !normalizedCurrency.equals(cur)) continue;

            if (!d.isBefore(start) && !d.isAfter(end)) {
                completedPeriodCount++;
                if (tx.getType() == TransactionType.INCOME || tx.getType() == TransactionType.REFUND) {
                    incomeByCur.merge(cur, tx.getAmountMinor(), Long::sum);
                } else if (tx.getType() == TransactionType.EXPENSE || tx.getType() == TransactionType.REVERSAL) {
                    expenseByCur.merge(cur, tx.getAmountMinor(), Long::sum);
                    String catName = tx.getCategoryId() == null
                            ? "Uncategorized"
                            : categoryNames.getOrDefault(tx.getCategoryId(), "Uncategorized");
                    expenseByCatPerCur.computeIfAbsent(cur, k -> new HashMap<>())
                            .merge(catName, tx.getAmountMinor(), Long::sum);
                }
            } else if (!d.isBefore(prevStart) && !d.isAfter(prevEnd)) {
                if (tx.getType() == TransactionType.EXPENSE || tx.getType() == TransactionType.REVERSAL) {
                    prevExpenseByCur.merge(cur, tx.getAmountMinor(), Long::sum);
                }
            }
        }

        // 3. Budget utilization
        List<Map<String, Object>> budgets = new ArrayList<>();
        for (BudgetSpendRow row : budgetRepository.findAllWithSpendByOwner(ownerId)) {
            BudgetEntity b = row.budget();
            String cur = b.getCurrencyCode().trim().toUpperCase(Locale.ROOT);
            if (normalizedCurrency != null && !normalizedCurrency.equals(cur)) continue;
            long spent = row.spentMinor() == null ? 0L : row.spentMinor();
            double pct = b.getAmountLimitMinor() > 0 ? (spent * 100.0) / b.getAmountLimitMinor() : 0.0;
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("name", b.getName() != null ? b.getName() : b.getScope().value());
            m.put("currency", cur);
            m.put("limitMinor", b.getAmountLimitMinor());
            m.put("spentMinor", spent);
            m.put("utilizationPercent", Math.round(pct * 10.0) / 10.0);
            budgets.add(m);
        }

        // 4. Recurring & upcoming items
        List<Map<String, Object>> recurring = new ArrayList<>();
        for (RecurringTransactionEntity r : recurringRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByNextExecutionDateAsc(ownerId)) {
            if (!r.isActive()) continue;
            String cur = r.getCurrencyCode().trim().toUpperCase(Locale.ROOT);
            if (normalizedCurrency != null && !normalizedCurrency.equals(cur)) continue;
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("title", r.getTitle());
            m.put("type", r.getType().value());
            m.put("currency", cur);
            m.put("amountMinor", r.getAmountMinor());
            m.put("nextDueDate", r.getNextExecutionDate() != null ? r.getNextExecutionDate().toString() : null);
            recurring.add(m);
        }

        // 5. Loans / debt summary
        Map<String, Long> borrowedDebtByCur = new TreeMap<>();
        for (LoanEntity l : loanRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByStartDateDesc(ownerId)) {
            if (!"active".equals(l.getStatus().value()) || !"borrowed".equals(l.getLoanType().value())) continue;
            String cur = l.getCurrencyCode().trim().toUpperCase(Locale.ROOT);
            if (normalizedCurrency != null && !normalizedCurrency.equals(cur)) continue;
            borrowedDebtByCur.merge(cur, l.getOutstandingMinor(), Long::sum);
        }

        // 6. Savings goals
        List<Map<String, Object>> goals = new ArrayList<>();
        for (FinancialGoalEntity g : goalRepository.findAllByOwnerIdAndDeletedAtIsNullOrderByTargetDateAscCreatedAtAsc(ownerId)) {
            String cur = g.getCurrencyCode().trim().toUpperCase(Locale.ROOT);
            if (normalizedCurrency != null && !normalizedCurrency.equals(cur)) continue;
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("name", g.getName());
            m.put("currency", cur);
            m.put("currentMinor", g.getCurrentMinor());
            m.put("targetMinor", g.getTargetMinor());
            goals.add(m);
        }

        // Top categories per currency
        Map<String, List<Map<String, Object>>> topCategoriesByCur = new TreeMap<>();
        for (Map.Entry<String, Map<String, Long>> e : expenseByCatPerCur.entrySet()) {
            List<Map<String, Object>> sorted = e.getValue().entrySet().stream()
                    .sorted(Map.Entry.<String, Long>comparingByValue(Comparator.reverseOrder()))
                    .limit(5)
                    .map(cat -> {
                        Map<String, Object> m = new LinkedHashMap<>();
                        m.put("category", cat.getKey());
                        m.put("amountMinor", cat.getValue());
                        return m;
                    })
                    .toList();
            topCategoriesByCur.put(e.getKey(), sorted);
        }

        List<String> missingDataNotes = new ArrayList<>();
        if (accounts.isEmpty()) missingDataNotes.add("No active accounts recorded.");
        if (completedPeriodCount == 0) missingDataNotes.add("No completed transactions found in " + start + " to " + end + ".");

        Map<String, Object> facts = new LinkedHashMap<>();
        facts.put("intent", intent);
        facts.put("periodStart", start.toString());
        facts.put("periodEnd", end.toString());
        facts.put("previousPeriodStart", prevStart.toString());
        facts.put("previousPeriodEnd", prevEnd.toString());
        facts.put("currencyFilter", normalizedCurrency);
        facts.put("balancesByCurrencyMinor", balancesByCurrency);
        facts.put("accounts", accountSummaries);
        facts.put("incomeByCurrencyMinor", incomeByCur);
        facts.put("expenseByCurrencyMinor", expenseByCur);
        facts.put("previousPeriodExpenseByCurrencyMinor", prevExpenseByCur);
        facts.put("topExpenseCategoriesByCurrencyMinor", topCategoriesByCur);
        facts.put("budgets", budgets);
        facts.put("upcomingRecurring", recurring);
        facts.put("activeBorrowedDebtByCurrencyMinor", borrowedDebtByCur);
        facts.put("financialGoals", goals);
        facts.put("missingDataNotes", missingDataNotes);

        String deterministicSummary = buildDeterministicSummary(
                intent, start, end, balancesByCurrency, incomeByCur, expenseByCur,
                prevExpenseByCur, topCategoriesByCur, budgets, recurring,
                borrowedDebtByCur, goals, missingDataNotes);

        return new FactBundle(start, end, normalizedCurrency, facts, deterministicSummary);
    }

    private String buildDeterministicSummary(
            String intent,
            LocalDate start,
            LocalDate end,
            Map<String, Long> balancesByCur,
            Map<String, Long> incomeByCur,
            Map<String, Long> expenseByCur,
            Map<String, Long> prevExpenseByCur,
            Map<String, List<Map<String, Object>>> topCategoriesByCur,
            List<Map<String, Object>> budgets,
            List<Map<String, Object>> recurring,
            Map<String, Long> borrowedDebtByCur,
            List<Map<String, Object>> goals,
            List<String> missingNotes) {
        StringBuilder sb = new StringBuilder();
        sb.append("Deterministic Financial Summary (").append(start).append(" to ").append(end).append(")\n");
        if (!missingNotes.isEmpty()) {
            sb.append("Data notes: ").append(String.join(" ", missingNotes)).append('\n');
        }
        if ("account_balances".equals(intent) || "financial_overview".equals(intent)) {
            sb.append("Account balances (minor units by currency): ").append(balancesByCur).append('\n');
        }
        if ("spending_and_cashflow".equals(intent) || "income_summary".equals(intent)
                || "spending_trends".equals(intent) || "financial_overview".equals(intent)) {
            sb.append("Income (minor units): ").append(incomeByCur).append('\n');
            sb.append("Expenses (minor units): ").append(expenseByCur).append('\n');
            if ("spending_trends".equals(intent)) {
                sb.append("Prior-period expenses (minor units): ").append(prevExpenseByCur).append('\n');
            }
        }
        if ("top_categories".equals(intent) || "financial_overview".equals(intent)) {
            sb.append("Top expense categories (minor units): ").append(topCategoriesByCur).append('\n');
        }
        if ("budget_utilization".equals(intent) || "financial_overview".equals(intent)) {
            sb.append("Budgets: ").append(budgets.size()).append(" active/recorded: ").append(budgets).append('\n');
        }
        if ("recurring_and_bills".equals(intent)) {
            sb.append("Active recurring schedules: ").append(recurring).append('\n');
        }
        if ("debt_summary".equals(intent)) {
            sb.append("Active borrowed debt (minor units): ").append(borrowedDebtByCur).append('\n');
        }
        if ("savings_goals".equals(intent)) {
            sb.append("Financial goals: ").append(goals).append('\n');
        }
        return sb.toString().trim();
    }

    public record FactBundle(
            LocalDate periodStart,
            LocalDate periodEnd,
            String currencyFilter,
            Map<String, Object> facts,
            String deterministicSummary
    ) { }
}
