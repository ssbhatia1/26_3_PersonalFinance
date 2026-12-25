import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../loans/presentation/providers/loan_provider.dart';
import '../../data/debt_optimizer_service.dart';
import '../../data/debt_plan_repository.dart';

class DebtOptimizerScreen extends ConsumerStatefulWidget {
  const DebtOptimizerScreen({super.key});

  @override
  ConsumerState<DebtOptimizerScreen> createState() =>
      _DebtOptimizerScreenState();
}

class _DebtOptimizerScreenState extends ConsumerState<DebtOptimizerScreen> {
  String _strategy = 'snowball';
  final _extraController = TextEditingController(text: '0');

  @override
  Widget build(BuildContext context) {
    final loans = ref.watch(loanProvider).loans;
    final plan = DebtOptimizationService.buildPlan(loans, _strategy);

    return Scaffold(
      appBar: AppBar(title: const Text('Debt Optimization Planner')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<String>(
            value: _strategy,
            decoration: const InputDecoration(
              labelText: 'Optimization strategy',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(
                value: 'snowball',
                child: Text('Snowball - lowest balance first'),
              ),
              DropdownMenuItem(
                value: 'avalanche',
                child: Text('Avalanche - highest interest first'),
              ),
            ],
            onChanged: (value) =>
                setState(() => _strategy = value ?? 'snowball'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _extraController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Extra monthly payment',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'This is a planning comparison only. It does not alter loan balances or schedule real payments.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 12),
          if (plan.isEmpty)
            const Text('No active borrowed debts found.')
          else
            ...plan.map(
              (item) => Card(
                child: ListTile(
                  leading: CircleAvatar(child: Text('${item.payoffOrder}')),
                  title: Text(item.name),
                  subtitle: Text(
                    'Balance ${item.balance.toStringAsFixed(2)} - ${item.rate.toStringAsFixed(2)}% APR',
                  ),
                ),
              ),
            ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: plan.isEmpty
                ? null
                : () async {
                    final user = ref.read(authProvider).user;
                    if (user == null) return;
                    final extra = double.tryParse(_extraController.text) ?? 0;
                    await DebtPlanRepository(
                      ref.read(appDatabaseProvider),
                    ).save(
                      ownerId: user.id,
                      strategy: _strategy,
                      extraMonthlyPayment: extra,
                      plan: plan
                          .map(
                            (item) => {
                              'loanId': item.loanId,
                              'name': item.name,
                              'balance': item.balance,
                              'rate': item.rate,
                              'payoffOrder': item.payoffOrder,
                            },
                          )
                          .toList(),
                    );
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Debt plan saved')),
                    );
                  },
            icon: const Icon(Icons.save_outlined),
            label: const Text('Save plan'),
          ),
        ],
      ),
    );
  }
}
