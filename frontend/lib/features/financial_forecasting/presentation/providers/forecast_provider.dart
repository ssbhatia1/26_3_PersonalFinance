import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../data/forecast_repository.dart';
import '../../data/models/forecast.dart';

final forecastRepositoryProvider = Provider<ForecastRepository>((ref) {
  return ForecastRepository(ref.watch(appDatabaseProvider));
});

final forecastProvider =
    NotifierProvider<ForecastNotifier, AsyncValue<List<FinancialForecast>>>(
      ForecastNotifier.new,
    );

class ForecastNotifier extends Notifier<AsyncValue<List<FinancialForecast>>> {
  @override
  AsyncValue<List<FinancialForecast>> build() {
    refresh();
    return const AsyncValue.loading();
  }

  Future<void> refresh() async {
    final user = ref.read(authProvider).user;
    if (user == null) {
      state = const AsyncValue.data([]);
      return;
    }
    state = await AsyncValue.guard(
      () => ref.read(forecastRepositoryProvider).list(user.id),
    );
  }

  Future<FinancialForecast> create({
    required String baseCurrency,
    required int horizonMonths,
    required double monthlyIncome,
    required double monthlyExpense,
  }) async {
    final user = ref.read(authProvider).user;
    if (user == null) throw StateError('Authentication required');
    final forecast = FinancialForecast(
      id: const Uuid().v4(),
      ownerId: user.id,
      baseCurrency: baseCurrency,
      horizonMonths: horizonMonths,
      projectedIncome: monthlyIncome * horizonMonths,
      projectedExpense: monthlyExpense * horizonMonths,
      projectedSavings: (monthlyIncome - monthlyExpense) * horizonMonths,
      assumptions: {
        'method': 'average_completed_history',
        'horizon_months': horizonMonths,
        'monthly_income': monthlyIncome,
        'monthly_expense': monthlyExpense,
        'historical_months': 6,
      },
      createdAt: DateTime.now(),
    );
    await ref.read(forecastRepositoryProvider).save(forecast);
    await refresh();
    return forecast;
  }
}
