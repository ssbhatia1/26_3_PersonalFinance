import 'dart:math' as math;

class AccountTypeSpec {
  final String code;
  final String displayName;
  final String category;
  final bool isLiability;
  final List<String> aliases;

  const AccountTypeSpec({
    required this.code,
    required this.displayName,
    required this.category,
    required this.isLiability,
    required this.aliases,
  });
}

class AccountReconciliation {
  final String accountId;
  final String currencyCode;
  final double openingBalance;
  final double storedCurrentBalance;
  final double ledgerDelta;
  final double expectedCurrentBalance;
  final double discrepancy;
  final bool isReconciled;
  final int activeTransactionCount;
  final int adjustmentCount;

  const AccountReconciliation({
    required this.accountId,
    required this.currencyCode,
    required this.openingBalance,
    required this.storedCurrentBalance,
    required this.ledgerDelta,
    required this.expectedCurrentBalance,
    required this.discrepancy,
    required this.isReconciled,
    required this.activeTransactionCount,
    required this.adjustmentCount,
  });
}

class AccountValidationException implements Exception {
  final String message;
  const AccountValidationException(this.message);

  @override
  String toString() => message;
}

class AccountHasHistoryException implements Exception {
  final String accountId;
  final String message;

  const AccountHasHistoryException(this.accountId, this.message);

  @override
  String toString() => message;
}

class AccountValidation {
  AccountValidation._();

  static const int maxNameLength = 160;
  static const int maxInstitutionLength = 160;
  static const int maxReferenceLength = 80;
  static const int maxTypeLength = 48;

  static const List<String> supportedStatuses = ['active', 'frozen', 'closed'];

  static const Set<String> _zeroDigitCurrencies = {
    'BIF',
    'CLP',
    'DJF',
    'GNF',
    'ISK',
    'JPY',
    'KMF',
    'KRW',
    'PYG',
    'RWF',
    'UGX',
    'VND',
    'VUV',
    'XAF',
    'XOF',
    'XPF',
  };
  static const Set<String> _threeDigitCurrencies = {
    'BHD',
    'IQD',
    'JOD',
    'KWD',
    'LYD',
    'OMR',
    'TND',
  };

  /// Common curated currencies offered by default in UI pickers.
  static const List<String> commonCurrencies = [
    'INR',
    'USD',
    'EUR',
    'GBP',
    'AED',
    'CAD',
    'AUD',
    'JPY',
    'SGD',
    'CHF',
  ];

  /// Full ISO 4217 code set accepted for local creation and backend parity.
  static const Set<String> validIsoCurrencies = {
    'AED',
    'AFN',
    'ALL',
    'AMD',
    'ANG',
    'AOA',
    'ARS',
    'AUD',
    'AWG',
    'AZN',
    'BAM',
    'BBD',
    'BDT',
    'BGN',
    'BHD',
    'BIF',
    'BMD',
    'BND',
    'BOB',
    'BRL',
    'BSD',
    'BTN',
    'BWP',
    'BYN',
    'BZD',
    'CAD',
    'CDF',
    'CHF',
    'CLP',
    'CNY',
    'COP',
    'CRC',
    'CUP',
    'CVE',
    'CZK',
    'DJF',
    'DKK',
    'DOP',
    'DZD',
    'EGP',
    'ERN',
    'ETB',
    'EUR',
    'FJD',
    'FKP',
    'GBP',
    'GEL',
    'GHS',
    'GIP',
    'GMD',
    'GNF',
    'GTQ',
    'GYD',
    'HKD',
    'HNL',
    'HTG',
    'HUF',
    'IDR',
    'ILS',
    'INR',
    'IQD',
    'IRR',
    'ISK',
    'JMD',
    'JOD',
    'JPY',
    'KES',
    'KGS',
    'KHR',
    'KMF',
    'KPW',
    'KRW',
    'KWD',
    'KYD',
    'KZT',
    'LAK',
    'LBP',
    'LKR',
    'LRD',
    'LSL',
    'LYD',
    'MAD',
    'MDL',
    'MGA',
    'MKD',
    'MMK',
    'MNT',
    'MOP',
    'MRU',
    'MUR',
    'MVR',
    'MWK',
    'MXN',
    'MYR',
    'MZN',
    'NAD',
    'NGN',
    'NIO',
    'NOK',
    'NPR',
    'NZD',
    'OMR',
    'PAB',
    'PEN',
    'PGK',
    'PHP',
    'PKR',
    'PLN',
    'PYG',
    'QAR',
    'RON',
    'RSD',
    'RUB',
    'RWF',
    'SAR',
    'SBD',
    'SCR',
    'SDG',
    'SEK',
    'SGD',
    'SHP',
    'SLE',
    'SOS',
    'SRD',
    'SSP',
    'STN',
    'SYP',
    'SZL',
    'THB',
    'TJS',
    'TMT',
    'TND',
    'TOP',
    'TRY',
    'TTD',
    'TWD',
    'TZS',
    'UAH',
    'UGX',
    'USD',
    'UYU',
    'UZS',
    'VES',
    'VND',
    'VUV',
    'WST',
    'XAF',
    'XCD',
    'XOF',
    'XPF',
    'YER',
    'ZAR',
    'ZMW',
    'ZWL',
  };

  static const List<AccountTypeSpec> canonicalTypes = [
    AccountTypeSpec(
      code: 'bank_account',
      displayName: 'Bank Account',
      category: 'bank',
      isLiability: false,
      aliases: [
        'bank',
        'bank_account',
        'bank account',
        'checking',
        'checking_account',
        'checking account',
      ],
    ),
    AccountTypeSpec(
      code: 'savings_account',
      displayName: 'Savings Account',
      category: 'bank',
      isLiability: false,
      aliases: ['savings', 'savings_account', 'savings account'],
    ),
    AccountTypeSpec(
      code: 'current_account',
      displayName: 'Current Account',
      category: 'bank',
      isLiability: false,
      aliases: ['current', 'current_account', 'current account'],
    ),
    AccountTypeSpec(
      code: 'salary_account',
      displayName: 'Salary Account',
      category: 'bank',
      isLiability: false,
      aliases: ['salary', 'salary_account', 'salary account'],
    ),
    AccountTypeSpec(
      code: 'cash',
      displayName: 'Cash',
      category: 'cash',
      isLiability: false,
      aliases: [
        'cash',
        'cash_wallet',
        'cash wallet',
        'petty_cash',
        'petty cash',
      ],
    ),
    AccountTypeSpec(
      code: 'credit_card',
      displayName: 'Credit Card',
      category: 'credit',
      isLiability: true,
      aliases: ['credit_card', 'credit card'],
    ),
    AccountTypeSpec(
      code: 'debit_card',
      displayName: 'Debit Card',
      category: 'bank',
      isLiability: false,
      aliases: ['debit_card', 'debit card'],
    ),
    AccountTypeSpec(
      code: 'upi_digital_wallet',
      displayName: 'UPI / Digital Wallet',
      category: 'wallet',
      isLiability: false,
      aliases: [
        'wallet',
        'digital_wallet',
        'digital wallet',
        'upi',
        'upi_digital_wallet',
        'upi / digital wallet',
        'upi/digital wallet',
        'e_wallet',
        'e-wallet',
      ],
    ),
    AccountTypeSpec(
      code: 'fixed_deposit',
      displayName: 'Fixed Deposit',
      category: 'investment',
      isLiability: false,
      aliases: ['fixed_deposit', 'fixed deposit', 'fd'],
    ),
    AccountTypeSpec(
      code: 'recurring_deposit',
      displayName: 'Recurring Deposit',
      category: 'investment',
      isLiability: false,
      aliases: ['recurring_deposit', 'recurring deposit', 'rd'],
    ),
    AccountTypeSpec(
      code: 'investment_account',
      displayName: 'Investment Account',
      category: 'investment',
      isLiability: false,
      aliases: [
        'investment',
        'investment_account',
        'investment account',
        'brokerage',
      ],
    ),
    AccountTypeSpec(
      code: 'loan_account',
      displayName: 'Loan Account',
      category: 'loan',
      isLiability: true,
      aliases: ['loan', 'loan_account', 'loan account'],
    ),
    AccountTypeSpec(
      code: 'money_lent',
      displayName: 'Money Lent',
      category: 'loan',
      isLiability: false,
      aliases: ['money_lent', 'money lent', 'lent'],
    ),
    AccountTypeSpec(
      code: 'money_borrowed',
      displayName: 'Money Borrowed',
      category: 'loan',
      isLiability: true,
      aliases: ['money_borrowed', 'money borrowed', 'borrowed'],
    ),
    AccountTypeSpec(
      code: 'other',
      displayName: 'Other',
      category: 'other',
      isLiability: false,
      aliases: ['other'],
    ),
  ];

  static final Map<String, AccountTypeSpec> _typeLookup = {
    for (final spec in canonicalTypes)
      for (final alias in spec.aliases) _normalizeKey(alias): spec,
  };

  static List<String> get displayAccountTypes =>
      canonicalTypes.map((e) => e.displayName).toList(growable: false);

  static String _normalizeKey(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static AccountTypeSpec? findTypeSpec(String rawType) =>
      _typeLookup[_normalizeKey(rawType)];

  static String canonicalizeType(String rawType) {
    final trimmed = rawType.trim();
    if (trimmed.isEmpty) {
      throw const AccountValidationException('Account type is required.');
    }
    if (trimmed.length > maxTypeLength) {
      throw const AccountValidationException(
        'Account type must not exceed $maxTypeLength characters.',
      );
    }
    final spec = findTypeSpec(trimmed);
    if (spec == null) {
      throw AccountValidationException('Unsupported account type: "$trimmed".');
    }
    return spec.displayName;
  }

  static String normalizeStatus(String rawStatus) {
    final normalized = rawStatus.trim().toLowerCase();
    if (normalized == 'inactive') {
      return 'closed';
    }
    if (!supportedStatuses.contains(normalized)) {
      throw AccountValidationException(
        'Account status must be active, frozen, or closed.',
      );
    }
    return normalized;
  }

  static String validateName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const AccountValidationException('Account name is required.');
    }
    if (trimmed.length > maxNameLength) {
      throw const AccountValidationException(
        'Account name must not exceed $maxNameLength characters.',
      );
    }
    return trimmed;
  }

  static String? validateOptionalText(
    String? raw,
    int maxLength,
    String fieldName,
  ) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.length > maxLength) {
      throw AccountValidationException(
        '$fieldName must not exceed $maxLength characters.',
      );
    }
    return trimmed;
  }

  static String validateCurrencyCode(String rawCurrency) {
    final normalized = rawCurrency.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(normalized) ||
        normalized == 'XXX' ||
        !validIsoCurrencies.contains(normalized)) {
      throw AccountValidationException(
        'Currency code must be a valid 3-letter ISO 4217 code.',
      );
    }
    return normalized;
  }

  static int decimalDigitsForCurrency(String currencyCode) {
    final code = currencyCode.trim().toUpperCase();
    if (_zeroDigitCurrencies.contains(code)) return 0;
    if (_threeDigitCurrencies.contains(code)) return 3;
    return 2;
  }

  static double roundForCurrency(double amount, String currencyCode) {
    if (!amount.isFinite) {
      throw const AccountValidationException(
        'Financial amount must be a finite number.',
      );
    }
    final digits = decimalDigitsForCurrency(currencyCode);
    final factor = math.pow(10, digits);
    return (amount * factor).roundToDouble() / factor;
  }

  static int toMinorUnits(double amount, String currencyCode) {
    if (!amount.isFinite) {
      throw const AccountValidationException(
        'Financial amount must be a finite number.',
      );
    }
    final digits = decimalDigitsForCurrency(currencyCode);
    final factor = math.pow(10, digits).toInt();
    return (amount * factor).round();
  }

  static double fromMinorUnits(int minorUnits, String currencyCode) {
    final digits = decimalDigitsForCurrency(currencyCode);
    final factor = math.pow(10, digits);
    return minorUnits / factor;
  }

  static double validateCreditLimit(double limit, String currencyCode) {
    if (!limit.isFinite || limit < 0) {
      throw const AccountValidationException(
        'Credit limit must be a non-negative number.',
      );
    }
    return roundForCurrency(limit, currencyCode);
  }

  static double validateInterestRate(double rate) {
    if (!rate.isFinite || rate < 0 || rate > 999.999999) {
      throw const AccountValidationException(
        'Interest rate must be between 0% and 999.999999%.',
      );
    }
    return (rate * 1000000).roundToDouble() / 1000000;
  }

  static double? parseFinancialAmount(String raw, String currencyCode) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite) return null;
    final digits = decimalDigitsForCurrency(currencyCode);
    final dotIndex = trimmed.indexOf('.');
    if (dotIndex != -1 && trimmed.length - dotIndex - 1 > digits) {
      return null;
    }
    return roundForCurrency(parsed, currencyCode);
  }
}
