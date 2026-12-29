import 'dart:math' as math;

import 'package:sqflite/sqflite.dart';

/// Shared currency-exponent and minor-unit conversion contract for local money
/// calculations and sync payloads. Values persisted by the local schema remain
/// major-unit REALs for backward compatibility, but each balance delta is
/// rounded to the currency's minor-unit boundary before storage.
class CurrencyAmount {
  CurrencyAmount._();

  // Keep these as decimal strings so the source remains valid on JavaScript,
  // where the corresponding 64-bit integer literals cannot be represented.
  static final BigInt _minMinorUnits = BigInt.parse('-9223372036854775807');
  static final BigInt _maxMinorUnits = BigInt.parse('9223372036854775807');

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

  static int decimalDigits(String currencyCode) {
    final code = currencyCode.trim().toUpperCase();
    if (_zeroDigitCurrencies.contains(code)) return 0;
    if (_threeDigitCurrencies.contains(code)) return 3;
    return 2;
  }

  static int scale(String currencyCode) =>
      math.pow(10, decimalDigits(currencyCode)).toInt();

  static int toMinorUnits(double amount, String currencyCode) {
    if (!amount.isFinite) {
      throw ArgumentError.value(amount, 'amount', 'Must be finite.');
    }
    final minor = (amount * scale(currencyCode)).round();
    final minorBigInt = BigInt.from(minor);
    if (minorBigInt < _minMinorUnits || minorBigInt > _maxMinorUnits) {
      throw ArgumentError.value(
        amount,
        'amount',
        'Amount exceeds the supported minor-unit range.',
      );
    }
    return minor;
  }

  static int parseMinorUnits(String amount, String currencyCode) {
    final match = RegExp(
      r'^([+-]?)(\d+)(?:\.(\d*))?$',
    ).firstMatch(amount.trim());
    if (match == null) {
      throw FormatException('Invalid decimal amount.');
    }
    final digits = decimalDigits(currencyCode);
    final fraction = match.group(3) ?? '';
    if (fraction.length > digits &&
        fraction.substring(digits).contains(RegExp(r'[^0]'))) {
      throw FormatException(
        'Amount has more fractional digits than $currencyCode supports.',
      );
    }
    final kept = fraction.padRight(digits, '0').substring(0, digits);
    final factor = BigInt.from(math.pow(10, digits).toInt());
    final minor =
        BigInt.parse(match.group(2)!) * factor +
        BigInt.parse(kept.isEmpty ? '0' : kept);
    final signed = match.group(1) == '-' ? -minor : minor;
    if (signed < _minMinorUnits || signed > _maxMinorUnits) {
      throw FormatException('Amount exceeds the supported minor-unit range.');
    }
    return signed.toInt();
  }

  static double fromMinorUnits(int amount, String currencyCode) =>
      amount / scale(currencyCode);

  static double roundMajorUnits(double amount, String currencyCode) =>
      toMinorUnits(amount, currencyCode) / scale(currencyCode);

  /// Returns whether [amount] is already representable at the currency's
  /// minor-unit precision. A tiny tolerance only absorbs binary floating-point
  /// noise; it does not permit an additional user-entered decimal place.
  static bool isRepresentableMajorUnits(double amount, String currencyCode) {
    if (!amount.isFinite) return false;
    final rounded = roundMajorUnits(amount, currencyCode);
    return (amount - rounded).abs() <= 1e-9;
  }

  /// Adds a signed minor-unit delta to a SQLite major-unit REAL and rounds the
  /// result at the currency exponent. Parameters are bound, never interpolated.
  static Future<void> applySqliteBalanceDelta(
    DatabaseExecutor executor, {
    required String accountId,
    required String currencyCode,
    required int deltaMinor,
  }) async {
    final factor = scale(currencyCode).toDouble();
    await executor.rawUpdate(
      '''UPDATE accounts
         SET current_balance = ROUND(current_balance * ? + ?, 0) / ?,
             current_balance_minor = COALESCE(current_balance_minor, 0) + ?
         WHERE id = ?''',
      [factor, deltaMinor, factor, deltaMinor, accountId],
    );
  }
}
