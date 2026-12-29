import 'dart:convert';

class ReceiptOcrStatuses {
  ReceiptOcrStatuses._();

  static const String pending = 'pending';
  static const String processing = 'processing';
  static const String completed = 'completed';
  static const String failed = 'failed';
  static const String blocked = 'blocked';

  static const List<String> all = [
    pending,
    processing,
    completed,
    failed,
    blocked,
  ];
}

class ReceiptReviewStatuses {
  ReceiptReviewStatuses._();

  static const String unreviewed = 'unreviewed';
  static const String edited = 'edited';
  static const String confirmed = 'confirmed';
  static const String rejected = 'rejected';
}

class ReceiptLineItem {
  final String description;
  final double quantity;
  final double unitPrice;
  final double lineTotal;

  const ReceiptLineItem({
    required this.description,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
  });

  Map<String, dynamic> toJson() => {
    'description': description,
    'quantity': quantity,
    'unitPrice': unitPrice,
    'lineTotal': lineTotal,
  };

  factory ReceiptLineItem.fromJson(Map<String, dynamic> json) => ReceiptLineItem(
    description: (json['description'] as String?) ?? '',
    quantity: (json['quantity'] as num?)?.toDouble() ?? 1.0,
    unitPrice: (json['unitPrice'] as num?)?.toDouble() ?? 0.0,
    lineTotal: (json['lineTotal'] as num?)?.toDouble() ?? 0.0,
  );
}

class ReceiptOcrRecord {
  final String id;
  final String ownerId;
  final String attachmentId;
  final String? accountId;
  final String? confirmedTransactionId;
  final String providerName;
  final String ocrStatus;
  final String reviewStatus;
  final String? rawOcrText;
  final String? rawProviderPayloadJson;
  final String? merchantName;
  final String? receiptDateTime;
  final String? currencyCode;
  final double? totalAmount;
  final double? subtotalAmount;
  final double? taxAmount;
  final double? discountAmount;
  final String? paymentMethod;
  final List<ReceiptLineItem> lineItems;
  final Map<String, double> fieldConfidence;
  final List<String> warnings;
  final String? errorCode;
  final String? errorMessage;
  final int retryCount;
  final String? idempotencyKey;
  final String syncStatus;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? processedAt;
  final DateTime? confirmedAt;

  const ReceiptOcrRecord({
    required this.id,
    required this.ownerId,
    required this.attachmentId,
    this.accountId,
    this.confirmedTransactionId,
    required this.providerName,
    required this.ocrStatus,
    required this.reviewStatus,
    this.rawOcrText,
    this.rawProviderPayloadJson,
    this.merchantName,
    this.receiptDateTime,
    this.currencyCode,
    this.totalAmount,
    this.subtotalAmount,
    this.taxAmount,
    this.discountAmount,
    this.paymentMethod,
    this.lineItems = const [],
    this.fieldConfidence = const {},
    this.warnings = const [],
    this.errorCode,
    this.errorMessage,
    this.retryCount = 0,
    this.idempotencyKey,
    this.syncStatus = 'local_only',
    required this.createdAt,
    required this.updatedAt,
    this.processedAt,
    this.confirmedAt,
  });

  bool get isConfirmed =>
      reviewStatus == ReceiptReviewStatuses.confirmed &&
      confirmedTransactionId != null;

  bool get isRejected => reviewStatus == ReceiptReviewStatuses.rejected;

  factory ReceiptOcrRecord.fromMap(Map<String, dynamic> map) {
    final itemsRaw = map['line_items_json'] as String?;
    final confRaw = map['field_confidence_json'] as String?;
    final warnRaw = map['warnings_json'] as String?;

    final items = <ReceiptLineItem>[];
    if (itemsRaw != null && itemsRaw.isNotEmpty) {
      final decoded = jsonDecode(itemsRaw);
      if (decoded is List) {
        for (final entry in decoded) {
          if (entry is Map<String, dynamic>) {
            items.add(ReceiptLineItem.fromJson(entry));
          }
        }
      }
    }

    final confidence = <String, double>{};
    if (confRaw != null && confRaw.isNotEmpty) {
      final decoded = jsonDecode(confRaw);
      if (decoded is Map) {
        decoded.forEach((k, v) {
          if (v is num) confidence[k.toString()] = v.toDouble();
        });
      }
    }

    final warnings = <String>[];
    if (warnRaw != null && warnRaw.isNotEmpty) {
      final decoded = jsonDecode(warnRaw);
      if (decoded is List) {
        warnings.addAll(decoded.map((e) => e.toString()));
      }
    }

    return ReceiptOcrRecord(
      id: map['id'] as String,
      ownerId: map['owner_id'] as String,
      attachmentId: map['attachment_id'] as String,
      accountId: map['account_id'] as String?,
      confirmedTransactionId: map['confirmed_transaction_id'] as String?,
      providerName: map['provider_name'] as String,
      ocrStatus: map['ocr_status'] as String,
      reviewStatus: map['review_status'] as String,
      rawOcrText: map['raw_ocr_text'] as String?,
      rawProviderPayloadJson: map['raw_provider_payload_json'] as String?,
      merchantName: map['merchant_name'] as String?,
      receiptDateTime: map['receipt_date_time'] as String?,
      currencyCode: map['currency_code'] as String?,
      totalAmount: (map['total_amount'] as num?)?.toDouble(),
      subtotalAmount: (map['subtotal_amount'] as num?)?.toDouble(),
      taxAmount: (map['tax_amount'] as num?)?.toDouble(),
      discountAmount: (map['discount_amount'] as num?)?.toDouble(),
      paymentMethod: map['payment_method'] as String?,
      lineItems: items,
      fieldConfidence: confidence,
      warnings: warnings,
      errorCode: map['error_code'] as String?,
      errorMessage: map['error_message'] as String?,
      retryCount: (map['retry_count'] as num?)?.toInt() ?? 0,
      idempotencyKey: map['idempotency_key'] as String?,
      syncStatus: (map['sync_status'] as String?) ?? 'local_only',
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      processedAt: map['processed_at'] != null
          ? DateTime.tryParse(map['processed_at'] as String)
          : null,
      confirmedAt: map['confirmed_at'] != null
          ? DateTime.tryParse(map['confirmed_at'] as String)
          : null,
    );
  }
}
