import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';
import '../../data/tax_estimator.dart';
import '../../data/tax_repository.dart';

class TaxPlanningScreen extends ConsumerStatefulWidget {
  const TaxPlanningScreen({super.key});

  @override
  ConsumerState<TaxPlanningScreen> createState() => _TaxPlanningScreenState();
}

class _TaxPlanningScreenState extends ConsumerState<TaxPlanningScreen> {
  final _incomeController = TextEditingController();
  final _deductionController = TextEditingController(text: '0');
  final _rateController = TextEditingController(text: '0');
  final String _taxYear = '${DateTime.now().year}-${DateTime.now().year + 1}';

  @override
  Widget build(BuildContext context) {
    final transactions = ref.watch(
      transactionProvider.select((state) => state.transactions),
    );
    final income = transactions
        .where((transaction) => transaction.isIncome)
        .fold<double>(0, (sum, transaction) => sum + transaction.amount);
    final enteredIncome = double.tryParse(_incomeController.text) ?? income;
    final deductions = double.tryParse(_deductionController.text) ?? 0;
    final rate = double.tryParse(_rateController.text) ?? 0;
    final estimate = TaxEstimate.calculate(
      grossIncome: enteredIncome,
      deductions: deductions,
      effectiveRate: rate,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Tax Planning and Tax Reports')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'India planning estimate. This module does not retrieve current tax law, verify eligibility, or provide filing advice.',
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _incomeController,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Planning taxable income',
              helperText:
                  'Recorded income detected: ${income.toStringAsFixed(2)}',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _deductionController,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Deductions / exempt amount',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _rateController,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Effective planning tax rate (%)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Text('Tax year: $_taxYear'),
          Text('Taxable income: ${estimate.taxableIncome.toStringAsFixed(2)}'),
          Text(
            'Estimated tax: ${estimate.estimatedTax.toStringAsFixed(2)}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: () async {
              final user = ref.read(authProvider).user;
              if (user == null) return;
              await TaxRepository(ref.read(appDatabaseProvider)).save(
                ownerId: user.id,
                jurisdiction: 'IN',
                taxYear: _taxYear,
                taxableIncome: estimate.taxableIncome,
                deductions: deductions,
                effectiveRate: rate,
                estimatedTax: estimate.estimatedTax,
              );
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Tax planning estimate saved')),
              );
            },
            icon: const Icon(Icons.save_outlined),
            label: const Text('Save estimate'),
          ),
        ],
      ),
    );
  }
}
