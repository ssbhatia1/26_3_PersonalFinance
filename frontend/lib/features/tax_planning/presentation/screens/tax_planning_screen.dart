import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../accounts/data/models/account_validation.dart';
import '../../../categories/data/models/category.dart';
import '../../../categories/presentation/providers/category_provider.dart';
import '../../data/models/tax_models.dart';
import '../providers/tax_planning_provider.dart';

class TaxPlanningScreen extends ConsumerStatefulWidget {
  const TaxPlanningScreen({super.key});

  @override
  ConsumerState<TaxPlanningScreen> createState() => _TaxPlanningScreenState();
}

class _TaxPlanningScreenState extends ConsumerState<TaxPlanningScreen> {
  final _rateController = TextEditingController();
  String? _rateError;

  @override
  void dispose() {
    _rateController.dispose();
    super.dispose();
  }

  void _applyRate() {
    final raw = _rateController.text.trim();
    if (raw.isEmpty) {
      setState(() => _rateError = null);
      ref.read(taxPlanningProvider.notifier).loadSummary(clearRate: true);
      return;
    }
    final parsed = double.tryParse(raw);
    if (parsed == null || !parsed.isFinite || parsed < 0 || parsed > 100) {
      setState(() => _rateError = 'Rate must be 0 to 100%.');
      return;
    }
    setState(() => _rateError = null);
    ref.read(taxPlanningProvider.notifier).loadSummary(assumedRate: parsed);
  }

  Future<void> _exportCsv() async {
    final path = await ref.read(taxPlanningProvider.notifier).exportCsvToFile();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          path == null
              ? 'Tax summary export cancelled.'
              : 'Tax summary exported to $path',
        ),
      ),
    );
  }

  Future<void> _showTagDialog(Category category, TaxCategoryTag? existing) async {
    String selectedClass =
        existing?.taxClassification ?? TaxCategoryTag.classifications.first;
    final sectionController = TextEditingController(
      text: existing?.sectionLabel ?? '',
    );

    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text('Tax Tag: ${category.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: selectedClass,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Tax Classification',
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'taxable_income',
                    child: Text('Taxable Income'),
                  ),
                  DropdownMenuItem(
                    value: 'exempt_income',
                    child: Text('Exempt Income'),
                  ),
                  DropdownMenuItem(
                    value: 'deductible_expense',
                    child: Text('Deductible Expense'),
                  ),
                  DropdownMenuItem(
                    value: 'tax_paid',
                    child: Text('Tax Paid / Withheld'),
                  ),
                  DropdownMenuItem(
                    value: 'non_taxable',
                    child: Text('Non-Taxable / Personal'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setDlgState(() => selectedClass = val);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: sectionController,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'User Section / Reference Label (Optional)',
                  hintText: 'e.g. Schedule C, 80C, Standard',
                  counterText: '',
                ),
              ),
            ],
          ),
          actions: [
            if (existing != null)
              TextButton(
                onPressed: () async {
                  await ref
                      .read(taxPlanningProvider.notifier)
                      .untagCategory(category.id);
                  if (ctx.mounted) Navigator.pop(ctx, false);
                },
                child: const Text('Remove Tag'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save Tag'),
            ),
          ],
        ),
      ),
    );

    if (save == true) {
      await ref.read(taxPlanningProvider.notifier).tagCategory(
            categoryId: category.id,
            taxClassification: selectedClass,
            sectionLabel: sectionController.text.trim(),
          );
    }
    sectionController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final taxState = ref.watch(taxPlanningProvider);
    final categories = ref.watch(categoriesProvider('all')).value ?? [];
    final tagsByCategory = {
      for (final tag in taxState.tags) tag.categoryId: tag,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tax Planning & Reports'),
        actions: [
          IconButton(
            tooltip: 'Export Tax Summary CSV',
            icon: const Icon(Icons.file_download_outlined),
            onPressed: taxState.summaries.isEmpty ? null : _exportCsv,
          ),
        ],
      ),
      body: taxState.isLoading && taxState.summaries.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Financial Year ${taxState.financialYearStartYear}-${taxState.financialYearStartYear + 1}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Previous FY',
                              icon: const Icon(Icons.chevron_left),
                              onPressed: () => ref
                                  .read(taxPlanningProvider.notifier)
                                  .loadSummary(
                                    startYear:
                                        taxState.financialYearStartYear - 1,
                                  ),
                            ),
                            IconButton(
                              tooltip: 'Next FY',
                              icon: const Icon(Icons.chevron_right),
                              onPressed: () => ref
                                  .read(taxPlanningProvider.notifier)
                                  .loadSummary(
                                    startYear:
                                        taxState.financialYearStartYear + 1,
                                  ),
                            ),
                          ],
                        ),
                        Text(
                          'Starts month ${DateFormat.MMM().format(DateTime(2026, taxState.financialYearStartMonth))}. '
                          'Actual recorded transactions remain separate from illustrative estimates.',
                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _rateController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                decoration: InputDecoration(
                                  labelText:
                                      'Optional Assumed Effective Rate % (Estimate Only)',
                                  errorText: _rateError,
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            FilledButton(
                              onPressed: _applyRate,
                              child: const Text('Apply'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (taxState.summaries.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text(
                          'No completed transactions found in the selected financial year.',
                        ),
                      ),
                    ),
                  )
                else
                  for (final summary in taxState.summaries)
                    _CurrencyTaxSummaryCard(summary: summary),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Category Tax Tagging',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Tag your categories so completed income & expenses classify accurately in tax summaries.',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        const Divider(height: 20),
                        for (final cat in categories.where(
                          (c) => c.type != 'transfer',
                        ))
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${cat.name} (${cat.type})'),
                            subtitle: Text(
                              tagsByCategory[cat.id] == null
                                  ? 'Unclassified'
                                  : '${tagsByCategory[cat.id]!.taxClassification}'
                                        '${tagsByCategory[cat.id]!.sectionLabel == null ? '' : ' • ${tagsByCategory[cat.id]!.sectionLabel}'}',
                            ),
                            trailing: OutlinedButton(
                              onPressed: () =>
                                  _showTagDialog(cat, tagsByCategory[cat.id]),
                              child: Text(
                                tagsByCategory[cat.id] == null ? 'Tag' : 'Edit',
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _CurrencyTaxSummaryCard extends StatelessWidget {
  final CurrencyTaxSummary summary;
  const _CurrencyTaxSummaryCard({required this.summary});

  @override
  Widget build(BuildContext context) {
    final symbol = switch (summary.currencyCode.toUpperCase()) {
      'INR' => '₹',
      'USD' => '\$',
      'EUR' => '€',
      'GBP' => '£',
      'JPY' => '¥',
      _ => '${summary.currencyCode} ',
    };
    final digits = AccountValidation.decimalDigitsForCurrency(
      summary.currencyCode,
    );

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Chip(label: Text(summary.currencyCode)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Actual Recorded vs Estimated Tax Summary',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
              ],
            ),
            const Divider(height: 18),
            const Text(
              'ACTUAL RECORDED TRANSACTIONS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: AppColors.income,
              ),
            ),
            _metricRow('Taxable Income', summary.taxableIncomeActual, symbol, digits),
            _metricRow('Exempt Income', summary.exemptIncomeActual, symbol, digits),
            _metricRow('Deductible Expenses', summary.deductibleExpenseActual, symbol, digits),
            _metricRow('Tax Already Paid', summary.taxPaidActual, symbol, digits),
            _metricRow('Unclassified Income', summary.unclassifiedIncomeActual, symbol, digits),
            _metricRow('Unclassified Expenses', summary.unclassifiedExpenseActual, symbol, digits),
            const Divider(height: 18),
            const Text(
              'ESTIMATED / ILLUSTRATIVE ONLY (NO HARDCODED TAX SLABS)',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: AppColors.warning,
              ),
            ),
            _metricRow('Estimated Taxable Base', summary.estimatedTaxableBase, symbol, digits),
            if (summary.estimatedGrossTax != null)
              _metricRow(
                'Illustrative Tax (${summary.assumedEffectiveRatePercent!.toStringAsFixed(1)}%)',
                summary.estimatedGrossTax!,
                symbol,
                digits,
              ),
            if (summary.estimatedRemainingOrRefund != null)
              _metricRow(
                'Estimated Net Balance Due / (-) Overpaid',
                summary.estimatedRemainingOrRefund!,
                symbol,
                digits,
              ),
            const SizedBox(height: 10),
            for (final warning in summary.warnings)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 15,
                      color: AppColors.warning,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        warning,
                        style: const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _metricRow(String label, double value, String symbol, int digits) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
          Text(
            CurrencyFormatter.format(
              value,
              symbol: symbol,
              decimalDigits: digits,
            ),
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
