import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../../core/utils/currency_amount.dart';
import '../../../accounts/data/models/account_validation.dart';
import '../models/exchange_rate.dart';

class MultiCurrencyRepository {
  final AppDatabase dbManager;
  final Duration maxRateAge;
  final DateTime Function() _nowUtc;
  final Uuid _uuid;

  MultiCurrencyRepository({
    required this.dbManager,
    this.maxRateAge = const Duration(hours: 24),
    DateTime Function()? nowProvider,
    Uuid? uuid,
  }) : _nowUtc = nowProvider ?? (() => DateTime.now().toUtc()),
       _uuid = uuid ?? const Uuid();

  Future<List<ExchangeRate>> getRates({required String ownerId}) async {
    final db = await dbManager.database;
    final rows = await db.query(
      DatabaseTables.exchangeRates,
      where: 'owner_id = ?',
      whereArgs: [ownerId],
      orderBy: 'base_currency ASC, quote_currency ASC',
    );
    return rows.map(ExchangeRate.fromMap).toList();
  }

  Future<ExchangeRate> upsertRate({
    required String ownerId,
    required String baseCurrency,
    required String quoteCurrency,
    required double rate,
    required String source,
    DateTime? effectiveAtUtc,
  }) async {
    final normalizedBase = _normalizeAndValidateCurrency(
      baseCurrency,
      'baseCurrency',
    );
    final normalizedQuote = _normalizeAndValidateCurrency(
      quoteCurrency,
      'quoteCurrency',
    );
    if (normalizedBase == normalizedQuote) {
      throw ArgumentError(
        'baseCurrency and quoteCurrency must be different ($normalizedBase)',
      );
    }
    if (!rate.isFinite || rate <= 0) {
      throw ArgumentError('Exchange rate must be a positive finite number');
    }
    final cleanSource = source.trim();
    if (cleanSource.isEmpty || cleanSource.length > 120) {
      throw ArgumentError('Exchange rate source must be 1 to 120 characters');
    }

    final db = await dbManager.database;
    final now = _nowUtc().toUtc();
    final effective = (effectiveAtUtc ?? now).toUtc();

    final existing = await db.query(
      DatabaseTables.exchangeRates,
      where: 'owner_id = ? AND base_currency = ? AND quote_currency = ?',
      whereArgs: [ownerId, normalizedBase, normalizedQuote],
      limit: 1,
    );

    if (existing.isNotEmpty) {
      final current = ExchangeRate.fromMap(existing.first);
      final updated = ExchangeRate(
        id: current.id,
        ownerId: ownerId,
        baseCurrency: normalizedBase,
        quoteCurrency: normalizedQuote,
        rate: rate,
        source: cleanSource,
        effectiveAtUtc: effective,
        createdAt: current.createdAt,
        updatedAt: now,
      );
      await db.update(
        DatabaseTables.exchangeRates,
        {
          'rate': updated.rate,
          'source': updated.source,
          'effective_at_utc': updated.effectiveAtUtc.toIso8601String(),
          'updated_at': updated.updatedAt.toIso8601String(),
        },
        where: 'id = ? AND owner_id = ?',
        whereArgs: [current.id, ownerId],
      );
      return updated;
    }

    final created = ExchangeRate(
      id: 'fx_${_uuid.v4()}',
      ownerId: ownerId,
      baseCurrency: normalizedBase,
      quoteCurrency: normalizedQuote,
      rate: rate,
      source: cleanSource,
      effectiveAtUtc: effective,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert(
      DatabaseTables.exchangeRates,
      created.toMap(),
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
    return created;
  }

  Future<void> deleteRate({required String ownerId, required String id}) async {
    final db = await dbManager.database;
    final deleted = await db.delete(
      DatabaseTables.exchangeRates,
      where: 'id = ? AND owner_id = ?',
      whereArgs: [id, ownerId],
    );
    if (deleted == 0) {
      throw StateError('Exchange rate not found or not owned by user: $id');
    }
  }

  Future<CurrencyConversionResult> convertAmount({
    required String ownerId,
    required double amount,
    required String fromCurrency,
    required String toCurrency,
    bool allowStaleRate = false,
  }) async {
    if (!amount.isFinite || amount < 0) {
      throw ArgumentError('Amount to convert must be non-negative and finite');
    }
    final normalizedFrom = _normalizeAndValidateCurrency(
      fromCurrency,
      'fromCurrency',
    );
    final normalizedTo = _normalizeAndValidateCurrency(
      toCurrency,
      'toCurrency',
    );

    final originalMinor = CurrencyAmount.toMinorUnits(amount, normalizedFrom);
    final normalizedOriginal = CurrencyAmount.fromMinorUnits(
      originalMinor,
      normalizedFrom,
    );
    final now = _nowUtc().toUtc();

    if (normalizedFrom == normalizedTo) {
      return CurrencyConversionResult(
        originalAmount: normalizedOriginal,
        originalCurrency: normalizedFrom,
        originalMinorUnits: originalMinor,
        convertedAmount: normalizedOriginal,
        targetCurrency: normalizedTo,
        convertedMinorUnits: originalMinor,
        rate: 1.0,
        source: 'identity',
        effectiveAtUtc: now,
        isStale: false,
      );
    }

    final db = await dbManager.database;
    final rows = await db.query(
      DatabaseTables.exchangeRates,
      where: 'owner_id = ? AND base_currency = ? AND quote_currency = ?',
      whereArgs: [ownerId, normalizedFrom, normalizedTo],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw StateError(
        'No recorded exchange rate for $normalizedFrom -> $normalizedTo',
      );
    }

    final rateRecord = ExchangeRate.fromMap(rows.first);
    final isStale = rateRecord.isStaleAt(now, maxRateAge);
    if (isStale && !allowStaleRate) {
      throw StateError(
        'Recorded exchange rate for $normalizedFrom -> $normalizedTo is stale '
        '(effectiveAtUtc=${rateRecord.effectiveAtUtc.toIso8601String()})',
      );
    }

    final fromScale = CurrencyAmount.scale(normalizedFrom);
    final toScale = CurrencyAmount.scale(normalizedTo);
    final convertedMajorRaw = (originalMinor / fromScale) * rateRecord.rate;
    final convertedMinor = (convertedMajorRaw * toScale).round();
    final convertedMajor = CurrencyAmount.fromMinorUnits(
      convertedMinor,
      normalizedTo,
    );

    return CurrencyConversionResult(
      originalAmount: normalizedOriginal,
      originalCurrency: normalizedFrom,
      originalMinorUnits: originalMinor,
      convertedAmount: convertedMajor,
      targetCurrency: normalizedTo,
      convertedMinorUnits: convertedMinor,
      rate: rateRecord.rate,
      source: rateRecord.source,
      effectiveAtUtc: rateRecord.effectiveAtUtc,
      isStale: isStale,
    );
  }

  /// Returns account balance totals strictly grouped by currency (never summing across currencies).
  Future<List<CurrencyBalanceSummary>> getCurrencyBalanceSummaries({
    required String ownerId,
  }) async {
    final db = await dbManager.database;
    final rows = await db.query(
      DatabaseTables.accounts,
      columns: ['currency', 'current_balance'],
      where:
          "(user_id = ? OR (user_id IS NULL AND ? = 'usr_demo_primary')) "
          "AND LOWER(COALESCE(status, 'active')) != 'archived'",
      whereArgs: [ownerId, ownerId],
    );

    final minorByCurrency = <String, int>{};
    final countByCurrency = <String, int>{};
    for (final row in rows) {
      final rawCurrency = (row['currency'] as String? ?? 'INR')
          .trim()
          .toUpperCase();
      final balance = (row['current_balance'] as num?)?.toDouble() ?? 0.0;
      final minor = CurrencyAmount.toMinorUnits(balance, rawCurrency);
      minorByCurrency[rawCurrency] =
          (minorByCurrency[rawCurrency] ?? 0) + minor;
      countByCurrency[rawCurrency] = (countByCurrency[rawCurrency] ?? 0) + 1;
    }

    final currencies = minorByCurrency.keys.toList()..sort();
    return currencies
        .map(
          (currency) => CurrencyBalanceSummary(
            currency: currency,
            accountCount: countByCurrency[currency] ?? 0,
            totalMinorUnits: minorByCurrency[currency] ?? 0,
            totalAmount: CurrencyAmount.fromMinorUnits(
              minorByCurrency[currency] ?? 0,
              currency,
            ),
          ),
        )
        .toList();
  }

  static String _normalizeAndValidateCurrency(String code, String fieldName) {
    final normalized = code.trim().toUpperCase();
    if (normalized.length != 3 ||
        !AccountValidation.validIsoCurrencies.contains(normalized)) {
      throw ArgumentError(
        'Unsupported ISO 4217 currency code for $fieldName: $code',
      );
    }
    return normalized;
  }
}
