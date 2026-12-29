import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/currency_formatter.dart';
import '../../../accounts/data/models/account_validation.dart';
import '../providers/multi_currency_provider.dart';

class MultiCurrencyScreen extends ConsumerStatefulWidget {
  const MultiCurrencyScreen({super.key});

  @override
  ConsumerState<MultiCurrencyScreen> createState() =>
      _MultiCurrencyScreenState();
}

class _MultiCurrencyScreenState extends ConsumerState<MultiCurrencyScreen> {
  final _amountController = TextEditingController(text: '100');
  String _fromCurrency = 'USD';
  String _toCurrency = 'INR';
  bool _allowStale = false;

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(multiCurrencyProvider);
    final nowUtc = DateTime.now().toUtc();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Multi-Currency'),
        actions: [
          IconButton(
            tooltip: 'Add Exchange Rate',
            icon: const Icon(Icons.add),
            onPressed: () => _showAddRateDialog(context),
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.read(multiCurrencyProvider.notifier).load(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (state.error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  state.error!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ),
          Text(
            'Account Balances by Currency',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (state.balanceSummaries.isEmpty)
            const Card(
              child: ListTile(
                title: Text('No active accounts recorded'),
                subtitle: Text(
                  'Balances are always grouped per currency and never summed across currencies.',
                ),
              ),
            )
          else
            ...state.balanceSummaries.map(
              (summary) => Card(
                child: ListTile(
                  leading: CircleAvatar(child: Text(summary.currency)),
                  title: Text(
                    CurrencyFormatter.formatCurrency(
                      summary.totalAmount,
                      summary.currency,
                    ),
                  ),
                  subtitle: Text('${summary.accountCount} active account(s)'),
                ),
              ),
            ),
          const SizedBox(height: 16),
          Text(
            'Explicit Currency Converter',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _amountController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Amount',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _fromCurrency,
                          decoration: const InputDecoration(
                            labelText: 'From',
                            border: OutlineInputBorder(),
                          ),
                          items: AccountValidation.commonCurrencies
                              .map(
                                (c) => DropdownMenuItem(
                                  value: c,
                                  child: Text(c),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _fromCurrency = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _toCurrency,
                          decoration: const InputDecoration(
                            labelText: 'To',
                            border: OutlineInputBorder(),
                          ),
                          items: AccountValidation.commonCurrencies
                              .map(
                                (c) => DropdownMenuItem(
                                  value: c,
                                  child: Text(c),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _toCurrency = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Allow stale rates (>24h old)'),
                    value: _allowStale,
                    onChanged: (v) => setState(() => _allowStale = v ?? false),
                  ),
                  ElevatedButton.icon(
                    onPressed: () {
                      final parsed = double.tryParse(
                        _amountController.text.trim(),
                      );
                      if (parsed == null) return;
                      ref
                          .read(multiCurrencyProvider.notifier)
                          .convertAmount(
                            amount: parsed,
                            fromCurrency: _fromCurrency,
                            toCurrency: _toCurrency,
                            allowStaleRate: _allowStale,
                          );
                    },
                    icon: const Icon(Icons.currency_exchange),
                    label: const Text('Convert Using Recorded Rate'),
                  ),
                  if (state.lastConversion != null) ...[
                    const Divider(height: 24),
                    Text(
                      '${CurrencyFormatter.formatCurrency(state.lastConversion!.originalAmount, state.lastConversion!.originalCurrency)} '
                      '= ${CurrencyFormatter.formatCurrency(state.lastConversion!.convertedAmount, state.lastConversion!.targetCurrency)}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Rate: ${state.lastConversion!.rate} | Source: ${state.lastConversion!.source} | '
                      'Effective: ${state.lastConversion!.effectiveAtUtc.toIso8601String()}'
                      '${state.lastConversion!.isStale ? ' (STALE)' : ''}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Recorded Exchange Rates',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (state.rates.isEmpty)
            const Card(
              child: ListTile(
                title: Text('No exchange rates recorded'),
                subtitle: Text(
                  'Tap + to record an exchange rate with an explicit source and timestamp.',
                ),
              ),
            )
          else
            ...state.rates.map((rate) {
              final stale = rate.isStaleAt(
                nowUtc,
                const Duration(hours: 24),
              );
              return Card(
                child: ListTile(
                  title: Text(
                    '1 ${rate.baseCurrency} = ${rate.rate} ${rate.quoteCurrency}',
                  ),
                  subtitle: Text(
                    'Source: ${rate.source} • ${rate.effectiveAtUtc.toIso8601String()}'
                    '${stale ? ' • STALE' : ''}',
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => ref
                        .read(multiCurrencyProvider.notifier)
                        .deleteRate(rate.id),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Future<void> _showAddRateDialog(BuildContext context) async {
    String base = _fromCurrency;
    String quote = _toCurrency;
    final rateController = TextEditingController();
    final sourceController = TextEditingController(text: 'Manual Entry');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Record Exchange Rate'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              value: base,
              decoration: const InputDecoration(labelText: 'Base Currency'),
              items: AccountValidation.commonCurrencies
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: (v) {
                if (v != null) base = v;
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: quote,
              decoration: const InputDecoration(labelText: 'Quote Currency'),
              items: AccountValidation.commonCurrencies
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: (v) {
                if (v != null) quote = v;
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: rateController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'Rate (> 0)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: sourceController,
              decoration: const InputDecoration(labelText: 'Source'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final rate = double.tryParse(rateController.text.trim());
              if (rate == null || rate <= 0) return;
              ref
                  .read(multiCurrencyProvider.notifier)
                  .upsertRate(
                    baseCurrency: base,
                    quoteCurrency: quote,
                    rate: rate,
                    source: sourceController.text.trim(),
                  );
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    rateController.dispose();
    sourceController.dispose();
  }
}
