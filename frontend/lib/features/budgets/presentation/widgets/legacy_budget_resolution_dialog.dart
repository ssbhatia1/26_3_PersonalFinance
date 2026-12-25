import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/models/budget.dart';
import '../../../accounts/presentation/providers/account_provider.dart';
import '../providers/budget_provider.dart';

class LegacyBudgetResolutionDialog extends ConsumerStatefulWidget {
  final Budget budget;
  const LegacyBudgetResolutionDialog({super.key, required this.budget});

  @override
  ConsumerState<LegacyBudgetResolutionDialog> createState() => _LegacyBudgetResolutionDialogState();
}

class _LegacyBudgetResolutionDialogState extends ConsumerState<LegacyBudgetResolutionDialog> {
  static const currencies = ['USD', 'INR', 'EUR', 'GBP', 'JPY', 'KWD', 'BHD'];
  String? currency;
  String? accountId;
  bool saving = false;
  String? error;

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountProvider).accounts.where((account) => !account.isDeleted && account.status == 'active').toList();
    final needsAccount = widget.budget.scope == 'account';
    return AlertDialog(
      title: const Text('Review legacy budget'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Original amount: ${widget.budget.amountLimit}. It will be kept unchanged; confirm the currency before conversion.'),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: currency,
          decoration: const InputDecoration(labelText: 'Currency'),
          items: currencies.map((code) => DropdownMenuItem(value: code, child: Text(code))).toList(),
          onChanged: saving ? null : (value) => setState(() => currency = value),
        ),
        if (needsAccount) DropdownButtonFormField<String>(
          value: accountId,
          decoration: const InputDecoration(labelText: 'Account'),
          items: accounts.map((account) => DropdownMenuItem(value: account.id, child: Text('${account.name} (${account.currency})'))).toList(),
          onChanged: saving ? null : (value) => setState(() => accountId = value),
        ),
        if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ]),
      actions: [
        TextButton(onPressed: saving ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: saving ? null : () async {
          if (currency == null || (needsAccount && accountId == null)) {
            setState(() => error = 'Choose a currency${needsAccount ? ' and account' : ''}.');
            return;
          }
          setState(() { saving = true; error = null; });
          try {
            await ref.read(budgetProvider.notifier).resolveLegacyBudget(
              budgetId: widget.budget.id,
              currencyCode: currency!,
              accountId: accountId,
            );
            if (mounted) Navigator.pop(context, true);
          } catch (exception) {
            if (mounted) setState(() { saving = false; error = exception.toString(); });
          }
        }, child: Text(saving ? 'Saving…' : 'Confirm resolution')),
      ],
    );
  }
}
