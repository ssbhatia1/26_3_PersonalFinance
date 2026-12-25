import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../categories/presentation/providers/category_provider.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';
import '../../data/categorization_repository.dart';
import '../../data/categorization_rule.dart';
import '../../data/categorization_service.dart';

class CategorizationScreen extends ConsumerStatefulWidget {
  const CategorizationScreen({super.key});

  @override
  ConsumerState<CategorizationScreen> createState() =>
      _CategorizationScreenState();
}

class _CategorizationScreenState extends ConsumerState<CategorizationScreen> {
  final _keywordController = TextEditingController();
  String? _categoryId;
  List<dynamic> _rules = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    final user = ref.read(authProvider).user;
    if (user == null) return;
    final rules = await CategorizationRepository(
      ref.read(appDatabaseProvider),
    ).listRules(user.id);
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
    final categories = ref.watch(categoryManagementProvider).expenseCategories;
    final rules = _rules.cast<CategorizationRule>();
    final suggestions = CategorizationService.suggest(transactions, rules);

    return Scaffold(
      appBar: AppBar(title: const Text('Smart Expense Categorization')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Create keyword rules. Suggestions require review and never change ledger data automatically.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _keywordController,
            decoration: const InputDecoration(
              labelText: 'Merchant or description keyword',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: _categoryId,
            decoration: const InputDecoration(
              labelText: 'Assign category',
              border: OutlineInputBorder(),
            ),
            items: categories
                .where((category) => category.type == 'expense')
                .map(
                  (category) => DropdownMenuItem(
                    value: category.id,
                    child: Text(category.name),
                  ),
                )
                .toList(),
            onChanged: (value) => setState(() => _categoryId = value),
          ),
          const SizedBox(height: 8),
          ElevatedButton(
            onPressed:
                _keywordController.text.trim().isEmpty || _categoryId == null
                ? null
                : () async {
                    final user = ref.read(authProvider).user;
                    if (user == null) return;
                    await CategorizationRepository(
                      ref.read(appDatabaseProvider),
                    ).createRule(
                      ownerId: user.id,
                      keyword: _keywordController.text,
                      categoryId: _categoryId!,
                    );
                    _keywordController.clear();
                    await _load();
                  },
            child: const Text('Add rule'),
          ),
          const Divider(height: 32),
          const Text(
            'Pending suggestions',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          if (_loading)
            const CircularProgressIndicator()
          else if (suggestions.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('No reviewable uncategorized expenses matched.'),
            )
          else
            ...suggestions.map((suggestion) {
              final matches = categories.where(
                (item) => item.id == suggestion.categoryId,
              );
              final category = matches.isEmpty ? null : matches.first;
              return ListTile(
                title: Text(
                  suggestion.transaction.description ??
                      suggestion.transaction.payeePayer ??
                      'Expense',
                ),
                subtitle: Text(
                  '${suggestion.reason} - ${category?.name ?? suggestion.categoryId}',
                ),
                trailing: const Text('Review'),
              );
            }),
        ],
      ),
    );
  }
}
