import 'dart:typed_data';

import '../models/receipt_ocr_record.dart';

class OcrProviderBlockedException implements Exception {
  final String errorCode;
  final String message;

  const OcrProviderBlockedException({
    required this.errorCode,
    required this.message,
  });

  @override
  String toString() => message;
}

class OcrProviderExtractionOutput {
  final String providerName;
  final String rawText;
  final String rawPayloadJson;

  const OcrProviderExtractionOutput({
    required this.providerName,
    required this.rawText,
    required this.rawPayloadJson,
  });
}

abstract class ReceiptOcrProvider {
  String get providerName;
  bool get isConfigured;
  List<String> get supportedMimeTypes;

  Future<OcrProviderExtractionOutput> extractText({
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  });
}

/// Fail-closed local provider when no OCR engine or API key is configured.
/// Never fabricates OCR text or amounts.
class UnconfiguredLocalReceiptOcrProvider implements ReceiptOcrProvider {
  const UnconfiguredLocalReceiptOcrProvider();

  static const List<String> _supported = [
    'image/jpeg',
    'image/png',
    'image/webp',
    'application/pdf',
    'text/plain',
  ];

  @override
  String get providerName => 'unconfigured';

  @override
  bool get isConfigured => false;

  @override
  List<String> get supportedMimeTypes => _supported;

  @override
  Future<OcrProviderExtractionOutput> extractText({
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    if (!_supported.contains(mimeType.toLowerCase())) {
      throw ArgumentError('Unsupported receipt format for OCR: $mimeType');
    }
    throw const OcrProviderBlockedException(
      errorCode: 'OCR_PROVIDER_NOT_CONFIGURED',
      message:
          'Live OCR processing is BLOCKED: no external or on-device OCR provider '
          'is configured in this build. You can still preview your receipt, '
          'enter/edit fields manually, and confirm transaction creation.',
    );
  }
}

class NormalizedReceiptExtraction {
  final String? merchantName;
  final String? receiptDateTime;
  final String? currencyCode;
  final double? totalAmount;
  final double? subtotalAmount;
  final double? taxAmount;
  final double? discountAmount;
  final String? paymentMethod;
  final List<ReceiptLineItem> lineItems;
  final Map<String, double> confidence;
  final List<String> warnings;

  const NormalizedReceiptExtraction({
    this.merchantName,
    this.receiptDateTime,
    this.currencyCode,
    this.totalAmount,
    this.subtotalAmount,
    this.taxAmount,
    this.discountAmount,
    this.paymentMethod,
    this.lineItems = const [],
    this.confidence = const {},
    this.warnings = const [],
  });
}

/// Deterministic parser & arithmetic validator for raw OCR receipt text.
class ReceiptTextNormalizer {
  const ReceiptTextNormalizer();

  NormalizedReceiptExtraction normalize(String rawText) {
    final warnings = <String>[];
    final confidence = <String, double>{};
    if (rawText.trim().isEmpty) {
      warnings.add('OCR returned no readable text.');
      return NormalizedReceiptExtraction(warnings: warnings, confidence: confidence);
    }

    final lines = rawText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final merchantName = _extractMerchant(lines, confidence, warnings);
    final currencyCode = _detectCurrency(rawText, confidence, warnings);
    final receiptDateTime = _extractDate(rawText, confidence, warnings);
    final paymentMethod = _extractPaymentMethod(rawText, confidence);

    final totalCandidates = <double>[];
    double? subtotal;
    double? tax;
    double? discount;
    final lineItems = <ReceiptLineItem>[];

    for (final line in lines) {
      final lower = line.toLowerCase();
      if (lower.contains('subtotal') ||
          lower.contains('sub total') ||
          lower.contains('sub-total')) {
        final v = extractLastAmount(line);
        if (v != null && v >= 0) {
          subtotal = v;
          confidence['subtotalAmount'] = 0.85;
        }
        continue;
      }
      if (RegExp(r'\b(tax|gst|vat|cgst|sgst|igst)\b').hasMatch(lower)) {
        final v = extractLastAmount(line);
        if (v != null && v >= 0) {
          tax = (tax ?? 0.0) + v;
          confidence['taxAmount'] = 0.82;
        }
        continue;
      }
      if (lower.contains('discount') ||
          lower.contains('savings') ||
          lower.contains('promo')) {
        final v = extractLastAmount(line);
        if (v != null) {
          discount = v.abs();
          confidence['discountAmount'] = 0.80;
        }
        continue;
      }
      if ((lower.contains('grand total') ||
              lower.contains('amount due') ||
              lower.contains('net payable') ||
              RegExp(r'\btotal\b').hasMatch(lower)) &&
          !lower.contains('subtotal')) {
        final v = extractLastAmount(line);
        if (v != null && v > 0) {
          totalCandidates.add(v);
        }
        continue;
      }
      final item = _parseLineItem(line);
      if (item != null) lineItems.add(item);
    }

    double? total;
    if (totalCandidates.isNotEmpty) {
      total = totalCandidates.last;
      if (totalCandidates.toSet().length > 1) {
        confidence['totalAmount'] = 0.62;
        warnings.add(
          'Multiple candidate totals found; selected final total for review.',
        );
      } else {
        confidence['totalAmount'] = 0.90;
      }
    } else {
      warnings.add('Total amount was not clearly identified.');
    }

    if (subtotal != null && total != null) {
      final expected = subtotal + (tax ?? 0.0) - (discount ?? 0.0);
      if ((expected - total).abs() > 0.02) {
        warnings.add(
          'Arithmetic mismatch: subtotal + tax - discount (${expected.toStringAsFixed(2)}) '
          'differs from total (${total.toStringAsFixed(2)}).',
        );
      }
    }

    if (currencyCode == null) {
      warnings.add(
        'Currency could not be identified unambiguously; verify currency before posting.',
      );
    }

    return NormalizedReceiptExtraction(
      merchantName: merchantName,
      receiptDateTime: receiptDateTime,
      currencyCode: currencyCode,
      totalAmount: total,
      subtotalAmount: subtotal,
      taxAmount: tax,
      discountAmount: discount,
      paymentMethod: paymentMethod,
      lineItems: lineItems,
      confidence: confidence,
      warnings: warnings,
    );
  }

  String? _extractMerchant(
    List<String> lines,
    Map<String, double> confidence,
    List<String> warnings,
  ) {
    for (final line in lines) {
      final lower = line.toLowerCase();
      if (lower.startsWith('receipt') ||
          lower.startsWith('invoice') ||
          lower.startsWith('tax invoice') ||
          lower.startsWith('date') ||
          RegExp(r'^[0-9\W]+$').hasMatch(line)) {
        continue;
      }
      if (line.length >= 2 && line.length <= 100) {
        confidence['merchantName'] = 0.78;
        return line;
      }
    }
    warnings.add('Merchant name could not be determined.');
    return null;
  }

  String? _detectCurrency(
    String text,
    Map<String, double> confidence,
    List<String> warnings,
  ) {
    final found = <String>{};
    for (final m in RegExp(
      r'\b(INR|USD|EUR|GBP|JPY|AUD|CAD|SGD|AED|BHD|KWD)\b',
      caseSensitive: false,
    ).allMatches(text)) {
      found.add(m.group(1)!.toUpperCase());
    }
    if (text.contains('₹') || text.toUpperCase().contains('RS.')) {
      found.add('INR');
    }
    if (text.contains('€')) found.add('EUR');
    if (text.contains('£')) found.add('GBP');
    if (text.contains('¥')) found.add('JPY');
    if (text.contains(r'$')) found.add('USD');

    if (found.length == 1) {
      confidence['currencyCode'] = 0.90;
      return found.first;
    }
    if (found.length > 1) {
      confidence['currencyCode'] = 0.45;
      warnings.add('Multiple currency markers found: ${found.join(', ')}.');
      return null;
    }
    return null;
  }

  String? _extractDate(
    String text,
    Map<String, double> confidence,
    List<String> warnings,
  ) {
    final iso = RegExp(
      r'\b(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?:[T\s](\d{1,2}:\d{2}(?::\d{2})?))?\b',
    ).firstMatch(text);
    if (iso != null) {
      final y = int.parse(iso.group(1)!);
      final m = int.parse(iso.group(2)!);
      final d = int.parse(iso.group(3)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        confidence['receiptDateTime'] = 0.92;
        final padded =
            '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
        return iso.group(4) != null ? '$padded ${iso.group(4)}' : padded;
      }
    }

    final slash = RegExp(
      r'\b(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})(?:[\s,]+(\d{1,2}:\d{2}(?::\d{2})?))?\b',
    ).firstMatch(text);
    if (slash != null) {
      final first = int.parse(slash.group(1)!);
      final second = int.parse(slash.group(2)!);
      final yrRaw = int.parse(slash.group(3)!);
      final year = yrRaw < 100 ? 2000 + yrRaw : yrRaw;
      final time = slash.group(4);

      if (first <= 12 && second <= 12 && first != second) {
        warnings.add(
          'Date "${slash.group(0)}" is ambiguous (DD/MM vs MM/DD); verify before confirming.',
        );
        confidence['receiptDateTime'] = 0.40;
        final dmy =
            '${year.toString().padLeft(4, '0')}-${second.toString().padLeft(2, '0')}-${first.toString().padLeft(2, '0')}';
        return time != null ? '$dmy $time' : dmy;
      }
      if (first > 12 && second <= 12) {
        confidence['receiptDateTime'] = 0.85;
        final dmy =
            '${year.toString().padLeft(4, '0')}-${second.toString().padLeft(2, '0')}-${first.toString().padLeft(2, '0')}';
        return time != null ? '$dmy $time' : dmy;
      }
      if (second > 12 && first <= 12) {
        confidence['receiptDateTime'] = 0.85;
        final mdy =
            '${year.toString().padLeft(4, '0')}-${first.toString().padLeft(2, '0')}-${second.toString().padLeft(2, '0')}';
        return time != null ? '$mdy $time' : mdy;
      }
    }
    return null;
  }

  String? _extractPaymentMethod(String text, Map<String, double> confidence) {
    final upper = text.toUpperCase();
    for (final method in const [
      'UPI',
      'VISA',
      'MASTERCARD',
      'AMEX',
      'DEBIT CARD',
      'CREDIT CARD',
      'CARD',
      'CASH',
      'NET BANKING',
    ]) {
      if (upper.contains(method)) {
        confidence['paymentMethod'] = 0.75;
        return method;
      }
    }
    return null;
  }

  ReceiptLineItem? _parseLineItem(String line) {
    final qtyMatch = RegExp(
      r'^(.{2,60}?)\s+(\d+(?:\.\d+)?)\s*[xX*]\s*([₹$€£¥]?\d+(?:[.,]\d{1,2})?)\s+([₹$€£¥]?\d+(?:[.,]\d{1,2})?)$',
    ).firstMatch(line);
    if (qtyMatch != null) {
      final unit = parseLocaleAmount(qtyMatch.group(3)!);
      final total = parseLocaleAmount(qtyMatch.group(4)!);
      if (unit != null && total != null) {
        return ReceiptLineItem(
          description: qtyMatch.group(1)!.trim(),
          quantity: double.tryParse(qtyMatch.group(2)!) ?? 1.0,
          unitPrice: unit,
          lineTotal: total,
        );
      }
    }
    final simple = RegExp(
      r"^([A-Za-z][A-Za-z0-9\s&'\-./]{1,48}?)\s{2,}([₹$€£¥]?\d{1,6}(?:[.,]\d{1,2})?)$",
    ).firstMatch(line);
    if (simple != null) {
      final total = parseLocaleAmount(simple.group(2)!);
      if (total != null && total > 0) {
        return ReceiptLineItem(
          description: simple.group(1)!.trim(),
          quantity: 1.0,
          unitPrice: total,
          lineTotal: total,
        );
      }
    }
    return null;
  }

  static double? extractLastAmount(String line) {
    final matches = RegExp(
      r'(-?(?:\d{1,3}(?:[.,]\d{3})+|\d+)(?:[.,]\d{1,3})?)',
    ).allMatches(line).toList();
    if (matches.isEmpty) return null;
    return parseLocaleAmount(matches.last.group(1)!);
  }

  static double? parseLocaleAmount(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^0-9.,\-]'), '').trim();
    if (cleaned.isEmpty || cleaned == '-') return null;
    final lastComma = cleaned.lastIndexOf(',');
    final lastDot = cleaned.lastIndexOf('.');
    String normalized;
    if (lastComma > -1 && lastDot > -1) {
      if (lastComma > lastDot) {
        normalized = cleaned.replaceAll('.', '').replaceAll(',', '.');
      } else {
        normalized = cleaned.replaceAll(',', '');
      }
    } else if (lastComma > -1) {
      final digitsAfter = cleaned.length - lastComma - 1;
      if (digitsAfter == 2 || digitsAfter == 1) {
        normalized = cleaned.replaceAll(',', '.');
      } else {
        normalized = cleaned.replaceAll(',', '');
      }
    } else {
      normalized = cleaned;
    }
    return double.tryParse(normalized);
  }
}
