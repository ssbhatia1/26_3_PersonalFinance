import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';
import '../../data/automation_repository.dart';
import '../../data/automation_rule.dart';
import '../../data/automation_service.dart';

class AutomationScreen extends ConsumerStatefulWidget {
  const AutomationScreen({super.key});

  @override
  ConsumerState<AutomationScreen> createState() => _AutomationScreenState();
}

class _AutomationScreenState extends ConsumerState<AutomationScreen> {
  final _nameController = TextEditingController();
  final _thresholdController = TextEditingController(text: '1000');
  List<AutomationRule> _rules = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    final user = ref.read(authProvider).user;
    if (user == null) return;
    final rules = await AutomationRepository(
      ref.read(appDatabaseProvider),
    ).list(user.id);
    if (mounted) {
      setState(() {
        _rules = rules;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final transactions = ref.watch(
      transactionProvider.select((state) => state.transactions),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Advanced Automation and Rules')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Rules are deterministic and require confirmation. The built-in action only flags matching expenses for review; it never edits ledger records automatically.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: 'Rule name',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _thresholdController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Trigger: expense amount over',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          ElevatedButton(
            onPressed: () async {
              final user = ref.read(authProvider).user;
              final threshold =
                  double.tryParse(_thresholdController.text) ?? -1;
              if (user == null ||
                  _nameController.text.trim().isEmpty ||
                  threshold < 0) {
                return;
              }
              await AutomationRepository(ref.read(appDatabaseProvider)).create(
                ownerId: user.id,
                name: _nameController.text.trim(),
                threshold: threshold,
              );
              _nameController.clear();
              await _load();
            },
            child: const Text('Create rule'),
          ),
          const Divider(height: 32),
          if (_loading)
            const CircularProgressIndicator()
          else if (_rules.isEmpty)
            const Text('No automation rules')
          else
            ..._rules.map((rule) {
              final matches = AutomationService.dryRun(rule, transactions);
              return Card(
                child: ListTile(
                  title: Text(rule.name),
                  subtitle: Text(
                    'Expense over ${rule.threshold.toStringAsFixed(2)} -> flag for review\nDry run: ${matches.length} match(es)',
                  ),
                  trailing: Icon(
                    rule.isActive ? Icons.check_circle : Icons.pause_circle,
                    color: rule.isActive ? Colors.green : Colors.grey,
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
