package com.personalfinance.features.accounts.entity;

import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.function.Function;
import java.util.stream.Collectors;

/**
 * Canonical account types matching the Personal Finance domain model across SQLite and PostgreSQL.
 */
public enum AccountType {
    BANK_ACCOUNT("bank_account", "Bank Account", "bank", false,
            List.of("bank", "bank_account", "bank account", "checking", "checking_account", "checking account")),
    SAVINGS_ACCOUNT("savings_account", "Savings Account", "bank", false,
            List.of("savings", "savings_account", "savings account")),
    CURRENT_ACCOUNT("current_account", "Current Account", "bank", false,
            List.of("current", "current_account", "current account")),
    SALARY_ACCOUNT("salary_account", "Salary Account", "bank", false,
            List.of("salary", "salary_account", "salary account")),
    CASH("cash", "Cash", "cash", false,
            List.of("cash", "cash_wallet", "cash wallet", "petty_cash", "petty cash")),
    CREDIT_CARD("credit_card", "Credit Card", "credit", true,
            List.of("credit_card", "credit card")),
    DEBIT_CARD("debit_card", "Debit Card", "bank", false,
            List.of("debit_card", "debit card")),
    UPI_DIGITAL_WALLET("upi_digital_wallet", "UPI / Digital Wallet", "wallet", false,
            List.of("wallet", "digital_wallet", "digital wallet", "upi", "upi_digital_wallet",
                    "upi / digital wallet", "upi/digital wallet", "e_wallet", "e-wallet")),
    FIXED_DEPOSIT("fixed_deposit", "Fixed Deposit", "investment", false,
            List.of("fixed_deposit", "fixed deposit", "fd")),
    RECURRING_DEPOSIT("recurring_deposit", "Recurring Deposit", "investment", false,
            List.of("recurring_deposit", "recurring deposit", "rd")),
    INVESTMENT_ACCOUNT("investment_account", "Investment Account", "investment", false,
            List.of("investment", "investment_account", "investment account", "brokerage")),
    LOAN_ACCOUNT("loan_account", "Loan Account", "loan", true,
            List.of("loan", "loan_account", "loan account")),
    MONEY_LENT("money_lent", "Money Lent", "loan", false,
            List.of("money_lent", "money lent", "lent")),
    MONEY_BORROWED("money_borrowed", "Money Borrowed", "loan", true,
            List.of("money_borrowed", "money borrowed", "borrowed")),
    OTHER("other", "Other", "other", false,
            List.of("other"));

    private static final Map<String, AccountType> LOOKUP;

    static {
        LOOKUP = java.util.Arrays.stream(values())
                .flatMap(type -> type.aliases().stream()
                        .map(alias -> Map.entry(normalizeKey(alias), type)))
                .collect(Collectors.toUnmodifiableMap(Map.Entry::getKey, Map.Entry::getValue, (a, b) -> a));
    }

    private final String code;
    private final String displayName;
    private final String category;
    private final boolean liability;
    private final List<String> aliases;

    AccountType(String code, String displayName, String category, boolean liability, List<String> aliases) {
        this.code = code;
        this.displayName = displayName;
        this.category = category;
        this.liability = liability;
        this.aliases = aliases;
    }

    public String code() {
        return code;
    }

    public String displayName() {
        return displayName;
    }

    public String category() {
        return category;
    }

    public boolean liability() {
        return liability;
    }

    public List<String> aliases() {
        return aliases;
    }

    public static AccountType fromValue(String rawType) {
        if (rawType == null || rawType.isBlank()) {
            throw new IllegalArgumentException("Account type is required");
        }
        String key = normalizeKey(rawType);
        AccountType match = LOOKUP.get(key);
        if (match == null) {
            throw new IllegalArgumentException("Unsupported account type: " + rawType.trim());
        }
        return match;
    }

    public static String canonicalize(String rawType) {
        return fromValue(rawType).displayName();
    }

    private static String normalizeKey(String value) {
        return value.trim()
                .toLowerCase(Locale.ROOT)
                .replaceAll("\\s+", " ");
    }
}
