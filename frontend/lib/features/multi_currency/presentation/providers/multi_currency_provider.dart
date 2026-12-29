import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../../shared/providers/database_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../data/models/exchange_rate.dart';
import '../../data/repositories/multi_currency_repository.dart';

class MultiCurrencyState {
  final List<ExchangeRate> rates;
  final List<CurrencyBalanceSummary> balanceSummaries;
  final CurrencyConversionResult? lastConversion;
  final bool isLoading;
  final String? error;

  const MultiCurrencyState({
    this.rates = const [],
    this.balanceSummaries = const [],
    this.lastConversion,
    this.isLoading = false,
    this.error,
  });

  MultiCurrencyState copyWith({
    List<ExchangeRate>? rates,
    List<CurrencyBalanceSummary>? balanceSummaries,
    CurrencyConversionResult? lastConversion,
    bool clearConversion = false,
    bool? isLoading,
    String? error,
    bool clearError = false,
  }) {
    return MultiCurrencyState(
      rates: rates ?? this.rates,
      balanceSummaries: balanceSummaries ?? this.balanceSummaries,
      lastConversion: clearConversion
          ? null
          : (lastConversion ?? this.lastConversion),
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class MultiCurrencyNotifier extends StateNotifier<MultiCurrencyState> {
  final MultiCurrencyRepository repository;
  final String ownerId;

  MultiCurrencyNotifier({
    required this.repository,
    required this.ownerId,
    bool autoLoad = true,
  }) : super(const MultiCurrencyState()) {
    if (autoLoad) {
      load();
    }
  }

  Future<void> load() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final rates = await repository.getRates(ownerId: ownerId);
      final summaries = await repository.getCurrencyBalanceSummaries(
        ownerId: ownerId,
      );
      state = state.copyWith(
        rates: rates,
        balanceSummaries: summaries,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> upsertRate({
    required String baseCurrency,
    required String quoteCurrency,
    required double rate,
    required String source,
    DateTime? effectiveAtUtc,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await repository.upsertRate(
        ownerId: ownerId,
        baseCurrency: baseCurrency,
        quoteCurrency: quoteCurrency,
        rate: rate,
        source: source,
        effectiveAtUtc: effectiveAtUtc,
      );
      await load();
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> deleteRate(String id) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await repository.deleteRate(ownerId: ownerId, id: id);
      await load();
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> convertAmount({
    required double amount,
    required String fromCurrency,
    required String toCurrency,
    bool allowStaleRate = false,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final result = await repository.convertAmount(
        ownerId: ownerId,
        amount: amount,
        fromCurrency: fromCurrency,
        toCurrency: toCurrency,
        allowStaleRate: allowStaleRate,
      );
      state = state.copyWith(lastConversion: result, isLoading: false);
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        clearConversion: true,
        error: e.toString(),
      );
    }
  }
}

final multiCurrencyProvider =
    StateNotifierProvider<MultiCurrencyNotifier, MultiCurrencyState>((ref) {
      final repository = ref.watch(multiCurrencyRepositoryProvider);
      final userId = ref.watch(authProvider.select((s) => s.user?.id));
      return MultiCurrencyNotifier(
        repository: repository,
        ownerId: userId ?? 'usr_demo_primary',
      );
    });
