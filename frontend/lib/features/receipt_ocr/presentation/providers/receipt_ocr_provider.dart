import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../../shared/providers/database_provider.dart';
import '../../../accounts/presentation/providers/account_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';
import '../../data/models/receipt_ocr_record.dart';
import '../../data/repositories/receipt_ocr_repository.dart';

class ReceiptOcrState {
  final bool isLoading;
  final bool isProviderConfigured;
  final String providerName;
  final List<ReceiptOcrRecord> records;
  final String? error;

  const ReceiptOcrState({
    this.isLoading = false,
    this.isProviderConfigured = false,
    this.providerName = 'unconfigured',
    this.records = const [],
    this.error,
  });

  ReceiptOcrState copyWith({
    bool? isLoading,
    bool? isProviderConfigured,
    String? providerName,
    List<ReceiptOcrRecord>? records,
    String? error,
    bool clearError = false,
  }) {
    return ReceiptOcrState(
      isLoading: isLoading ?? this.isLoading,
      isProviderConfigured: isProviderConfigured ?? this.isProviderConfigured,
      providerName: providerName ?? this.providerName,
      records: records ?? this.records,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class ReceiptOcrNotifier extends StateNotifier<ReceiptOcrState> {
  final ReceiptOcrRepository _repository;
  final Ref _ref;
  final String? _ownerId;

  ReceiptOcrNotifier(this._repository, this._ref, this._ownerId)
    : super(
        ReceiptOcrState(
          isProviderConfigured: _repository.isOcrProviderConfigured,
          providerName: _repository.ocrProviderName,
        ),
      ) {
    refresh();
  }

  Future<void> refresh() async {
    final ownerId = _ownerId;
    if (ownerId == null || ownerId.isEmpty) {
      state = ReceiptOcrState(
        isProviderConfigured: _repository.isOcrProviderConfigured,
        providerName: _repository.ocrProviderName,
      );
      return;
    }
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final list = await _repository.listRecords(ownerId);
      state = state.copyWith(isLoading: false, records: list);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<ReceiptOcrRecord?> uploadReceipt({
    required String accountId,
    String? sourcePath,
    Uint8List? fileBytes,
    required String fileName,
  }) async {
    final ownerId = _ownerId;
    if (ownerId == null || ownerId.isEmpty) return null;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final created = await _repository.registerAndProcessFile(
        ownerId: ownerId,
        accountId: accountId,
        sourcePath: sourcePath,
        fileBytes: fileBytes,
        fileName: fileName,
      );
      await refresh();
      return created;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return null;
    }
  }

  Future<void> retry(String recordId) async {
    final ownerId = _ownerId;
    if (ownerId == null || ownerId.isEmpty) return;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await _repository.retryRecord(ownerId: ownerId, recordId: recordId);
      await refresh();
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> saveReview({
    required String recordId,
    String? accountId,
    String? merchantName,
    String? receiptDateTime,
    String? currencyCode,
    double? totalAmount,
    double? subtotalAmount,
    double? taxAmount,
    double? discountAmount,
    String? paymentMethod,
    bool reject = false,
  }) async {
    final ownerId = _ownerId;
    if (ownerId == null || ownerId.isEmpty) return;
    try {
      await _repository.saveReview(
        ownerId: ownerId,
        recordId: recordId,
        accountId: accountId,
        merchantName: merchantName,
        receiptDateTime: receiptDateTime,
        currencyCode: currencyCode,
        totalAmount: totalAmount,
        subtotalAmount: subtotalAmount,
        taxAmount: taxAmount,
        discountAmount: discountAmount,
        paymentMethod: paymentMethod,
        reject: reject,
      );
      await refresh();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<ReceiptOcrRecord?> confirmAndCreateTransaction({
    required String recordId,
    required String accountId,
    String? categoryId,
    required double amount,
    required DateTime transactionDate,
    String? merchantName,
    String? paymentMethod,
    String? description,
    String? notes,
  }) async {
    final ownerId = _ownerId;
    if (ownerId == null || ownerId.isEmpty) return null;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final confirmed = await _repository.confirmAndCreateTransaction(
        ownerId: ownerId,
        recordId: recordId,
        accountId: accountId,
        categoryId: categoryId,
        amount: amount,
        transactionDate: transactionDate,
        merchantName: merchantName,
        paymentMethod: paymentMethod,
        description: description,
        notes: notes,
      );
      await _ref.read(accountProvider.notifier).loadAccounts();
      await _ref.read(transactionProvider.notifier).loadTransactions();
      await refresh();
      return confirmed;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return null;
    }
  }
}

final receiptOcrProvider =
    StateNotifierProvider<ReceiptOcrNotifier, ReceiptOcrState>((ref) {
      final repo = ref.watch(receiptOcrRepositoryProvider);
      final ownerId = ref.watch(authProvider.select((s) => s.user?.id));
      return ReceiptOcrNotifier(repo, ref, ownerId);
    });
