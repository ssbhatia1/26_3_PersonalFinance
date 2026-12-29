import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/currency_formatter.dart';
import '../providers/commitment_analyzer_provider.dart';

class CommitmentAnalyzerScreen extends ConsumerWidget {
  const CommitmentAnalyzerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(commitmentAnalyzerProvider);
    final analysis = state.analysis;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Subscriptions & Commitments'),
        actions: [
          IconButton(
            tooltip: 'Reset Dismissed',
            icon: const Icon(Icons.restore),
            onPressed: () => ref
                .read(commitmentAnalyzerProvider.notifier)
                .resetReviewOverrides(),
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () =>
                ref.read(commitmentAnalyzerProvider.notifier).load(),
          ),
        ],
      ),
      body: state.isLoading && analysis == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (state.error != null)
                  Card(
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(state.error!),
                    ),
                  ),
                if (analysis != null && analysis.disclaimers.isNotEmpty)
                  Card(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: analysis.disclaimers
                            .map(
                              (d) => Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  d,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  'Commitment Summary by Currency',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (analysis == null || analysis.currencySummaries.isEmpty)
                  const Card(
                    child: ListTile(
                      title: Text('No recurring commitments detected'),
                      subtitle: Text(
                        'Add recurring schedules or record repeated subscriptions to analyze monthly/annual commitments.',
                      ),
                    ),
                  )
                else
                  ...analysis.currencySummaries.map(
                    (summary) => Card(
                      child: ListTile(
                        leading: CircleAvatar(child: Text(summary.currencyCode)),
                        title: Text(
                          '${CurrencyFormatter.formatCurrency(summary.monthlyCommitmentAmount, summary.currencyCode)} / mo',
                        ),
                        subtitle: Text(
                          'Annual: ${CurrencyFormatter.formatCurrency(summary.annualCommitmentAmount, summary.currencyCode)} • '
                          'Active: ${summary.activeCount} • Review: ${summary.reviewNeededCount} • Paused: ${summary.pausedCount}',
                        ),
                      ),
                    ),
                  ),
                if (analysis != null && analysis.duplicateGroups.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Duplicate Schedule Warnings',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  ...analysis.duplicateGroups.map(
                    (dup) => Card(
                      color: Theme.of(context).colorScheme.tertiaryContainer,
                      child: ListTile(
                        leading: const Icon(Icons.warning_amber_rounded),
                        title: Text(
                          '${dup.merchantKey} (${dup.currencyCode})',
                        ),
                        subtitle: Text(
                          '${dup.reason} (${dup.scheduleIds.length} schedules)',
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Text(
                  'Detected Commitments',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (analysis != null)
                  ...analysis.commitments.map(
                    (item) => Card(
                      child: ListTile(
                        title: Text(item.title),
                        subtitle: Text(
                          '${CurrencyFormatter.formatCurrency(item.normalizedMonthlyAmount, item.currencyCode)}/mo • '
                          '${item.frequency} • ${item.status}'
                          '${item.uncertaintyReason != null ? '\n${item.uncertaintyReason}' : ''}',
                        ),
                        isThreeLine: item.uncertaintyReason != null,
                        trailing: PopupMenuButton<String>(
                          onSelected: (action) {
                            final notifier = ref.read(
                              commitmentAnalyzerProvider.notifier,
                            );
                            if (action == 'confirm') {
                              notifier.confirmCommitment(item.id);
                            } else if (action == 'dismiss') {
                              notifier.dismissFalsePositive(item.id);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'confirm',
                              child: Text('Confirm Commitment'),
                            ),
                            PopupMenuItem(
                              value: 'dismiss',
                              child: Text('Dismiss False Positive'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
