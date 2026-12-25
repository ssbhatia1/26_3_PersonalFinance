import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/forecast_calculator.dart';
import '../../../transactions/data/models/transaction.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../providers/forecast_provider.dart';

class ForecastScreen extends ConsumerStatefulWidget {
  const ForecastScreen({super.key});

  @override
  ConsumerState<ForecastScreen> createState() => _ForecastScreenState();
}

class _ForecastScreenState extends ConsumerState<ForecastScreen> {
  int _horizon = 6;
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final transactionsAsync = ref.watch(allTransactionsProvider);
    final transactions = transactionsAsync.when(
      data: (items) => items,
      loading: () => const <TransactionModel>[],
      error: (_, __) => const <TransactionModel>[],
    );
    final monthly = ForecastCalculator.calculate(transactions, 6);
    final currency = ref.watch(settingsProvider).currency;
    final projected = monthly;

    return Scaffold(
      appBar: AppBar(title: const Text('Financial Forecasting')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Historical average / month',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Income: $currency ${monthly.income.toStringAsFixed(2)}',
                  ),
                  Text(
                    'Expense: $currency ${monthly.expense.toStringAsFixed(2)}',
                  ),
                  Text(
                    'Savings: $currency ${monthly.savings.toStringAsFixed(2)}',
                  ),
                  const SizedBox(height: 12),
                  DropdownButton<int>(
                    value: _horizon,
                    items: const [3, 6, 12, 24]
                        .map(
                          (months) => DropdownMenuItem(
                            value: months,
                            child: Text('$months months'),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setState(() => _horizon = value ?? 6),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Projection: $currency ${(projected.savings * _horizon).toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Projection is illustrative and uses the average of completed income and expenses over the last 6 months.',
                    style: TextStyle(color: Colors.grey),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: user == null || _saving
                        ? null
                        : () async {
                            setState(() => _saving = true);
                            await ref
                                .read(forecastProvider.notifier)
                                .create(
                                  baseCurrency: currency,
                                  horizonMonths: _horizon,
                                  monthlyIncome: monthly.income,
                                  monthlyExpense: monthly.expense,
                                );
                            if (mounted) setState(() => _saving = false);
                          },
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Save forecast'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          ref
              .watch(forecastProvider)
              .when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => Text('Unable to load forecasts: $error'),
                data: (forecasts) => forecasts.isEmpty
                    ? const Text('No saved forecasts')
                    : Column(
                        children: forecasts
                            .map(
                              (forecast) => ListTile(
                                title: Text(
                                  '${forecast.horizonMonths} months - ${forecast.baseCurrency}',
                                ),
                                subtitle: Text(
                                  'Projected savings: ${forecast.projectedSavings.toStringAsFixed(2)}',
                                ),
                                trailing: Text(
                                  forecast.createdAt
                                      .toLocal()
                                      .toString()
                                      .split('.')
                                      .first,
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            )
                            .toList(),
                      ),
              ),
        ],
      ),
    );
  }
}
