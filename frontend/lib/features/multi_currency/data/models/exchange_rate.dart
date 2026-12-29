class ExchangeRate {
  final String id;
  final String ownerId;
  final String baseCurrency;
  final String quoteCurrency;
  final double rate;
  final String source;
  final DateTime effectiveAtUtc;
  final DateTime createdAt;
  final DateTime updatedAt;

  const ExchangeRate({
    required this.id,
    required this.ownerId,
    required this.baseCurrency,
    required this.quoteCurrency,
    required this.rate,
    required this.source,
    required this.effectiveAtUtc,
    required this.createdAt,
    required this.updatedAt,
  });

  bool isStaleAt(DateTime nowUtc, Duration maxAge) {
    final age = nowUtc.difference(effectiveAtUtc);
    return age >= maxAge;
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'owner_id': ownerId,
      'base_currency': baseCurrency,
      'quote_currency': quoteCurrency,
      'rate': rate,
      'source': source,
      'effective_at_utc': effectiveAtUtc.toUtc().toIso8601String(),
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory ExchangeRate.fromMap(Map<String, dynamic> map) {
    return ExchangeRate(
      id: map['id'] as String,
      ownerId: map['owner_id'] as String,
      baseCurrency: (map['base_currency'] as String).trim().toUpperCase(),
      quoteCurrency: (map['quote_currency'] as String).trim().toUpperCase(),
      rate: (map['rate'] as num).toDouble(),
      source: map['source'] as String,
      effectiveAtUtc: DateTime.parse(map['effective_at_utc'] as String).toUtc(),
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
      updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
    );
  }
}

class CurrencyConversionResult {
  final double originalAmount;
  final String originalCurrency;
  final int originalMinorUnits;
  final double convertedAmount;
  final String targetCurrency;
  final int convertedMinorUnits;
  final double rate;
  final String source;
  final DateTime effectiveAtUtc;
  final bool isStale;

  const CurrencyConversionResult({
    required this.originalAmount,
    required this.originalCurrency,
    required this.originalMinorUnits,
    required this.convertedAmount,
    required this.targetCurrency,
    required this.convertedMinorUnits,
    required this.rate,
    required this.source,
    required this.effectiveAtUtc,
    required this.isStale,
  });
}

class CurrencyBalanceSummary {
  final String currency;
  final int accountCount;
  final int totalMinorUnits;
  final double totalAmount;

  const CurrencyBalanceSummary({
    required this.currency,
    required this.accountCount,
    required this.totalMinorUnits,
    required this.totalAmount,
  });
}
