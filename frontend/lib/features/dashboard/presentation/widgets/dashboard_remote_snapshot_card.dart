import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/sync/backend_sync_client.dart';
import '../../data/dashboard_remote_provider.dart';

class DashboardRemoteSnapshotCard extends ConsumerWidget {
  final DashboardDateRange dateRange;

  const DashboardRemoteSnapshotCard({super.key, required this.dateRange});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remote = ref.watch(dashboardRemoteProvider(dateRange));
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: remote.when(
          loading: () => const Row(
            children: [
              SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 12),
              Expanded(child: Text('Loading connected backend snapshot…')),
            ],
          ),
          error: (error, _) => Row(
            children: [
              const Icon(Icons.cloud_off_outlined),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  error is SyncHttpException && error.isUnauthorized
                      ? 'Backend session expired. Your local dashboard is still available; reconnect the backend account to refresh server data.'
                      : 'Backend unavailable. Your local dashboard is still available.',
                ),
              ),
              IconButton(
                tooltip: 'Retry backend dashboard',
                onPressed: () =>
                    ref.invalidate(dashboardRemoteProvider(dateRange)),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          data: (snapshot) {
            if (!snapshot.linked) {
              return const Row(
                children: [
                  Icon(Icons.cloud_off_outlined),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Backend account not linked. Showing local SQLite data.',
                    ),
                  ),
                ],
              );
            }
            final data = snapshot.data ?? const <String, dynamic>{};
            final incomeExpenses = _map(data['incomeExpenses']);
            final flows = _list(incomeExpenses['byCurrency']);
            final accounts = _map(data['accounts']);
            final accountTotals = _list(accounts['balancesByCurrency']);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.cloud_done_outlined, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Connected backend snapshot',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh backend snapshot',
                      onPressed: () =>
                          ref.invalidate(dashboardRemoteProvider(dateRange)),
                      icon: const Icon(Icons.refresh, size: 20),
                    ),
                  ],
                ),
                const Text(
                  'Server values are grouped by currency and may lag unsynchronized local changes.',
                ),
                if (flows.isEmpty && accountTotals.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      'No financial records in the connected account for this period.',
                    ),
                  ),
                ...flows.map((flow) => _currencyFlow(flow)),
                if (accountTotals.isNotEmpty) ...[
                  const Divider(),
                  Text('Account balances', style: theme.textTheme.labelLarge),
                  ...accountTotals.map(_accountCurrencyTotal),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _currencyFlow(Map<String, dynamic> flow) {
    final currency = flow['currencyCode']?.toString() ?? '???';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        '$currency  Income ${_major(flow['incomeMinor'], currency)}  •  '
        'Expenses ${_major(flow['expenseMinor'], currency)}  •  '
        'Net ${_major(flow['netCashFlowMinor'], currency)}',
      ),
    );
  }

  Widget _accountCurrencyTotal(Map<String, dynamic> total) {
    final currency = total['currencyCode']?.toString() ?? '???';
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text('$currency  ${_major(total['balanceMinor'], currency)}'),
    );
  }

  static Map<String, dynamic> _map(dynamic value) => value is Map
      ? Map<String, dynamic>.from(value)
      : const <String, dynamic>{};

  static List<Map<String, dynamic>> _list(dynamic value) => value is List
      ? value
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList()
      : const <Map<String, dynamic>>[];

  static String _major(dynamic minorValue, String currency) {
    final minor = minorValue is num
        ? minorValue.toInt()
        : int.tryParse('$minorValue') ?? 0;
    final digits = _minorDigits(currency);
    final major =
        minor /
        (digits == 0
            ? 1
            : digits == 3
            ? 1000
            : 100);
    return major.toStringAsFixed(digits);
  }

  static int _minorDigits(String currency) {
    if (const {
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
      'XAF',
      'XOF',
      'XPF',
    }.contains(currency)) {
      return 0;
    }
    if (const {
      'BHD',
      'IQD',
      'JOD',
      'KWD',
      'LYD',
      'OMR',
      'TND',
    }.contains(currency)) {
      return 3;
    }
    return 2;
  }
}
