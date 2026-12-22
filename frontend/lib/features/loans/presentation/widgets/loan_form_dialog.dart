import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../../app/theme/app_colors.dart';
import '../../data/models/loan.dart';
import '../../../recurring_transactions/data/models/recurring_transaction.dart';
import '../../../accounts/presentation/providers/account_provider.dart';
import '../providers/loan_provider.dart';
import '../../../recurring_transactions/presentation/providers/recurring_provider.dart';

class LoanFormDialog extends ConsumerStatefulWidget {
  final Loan? loanToEdit;

  const LoanFormDialog({super.key, this.loanToEdit});

  @override
  ConsumerState<LoanFormDialog> createState() => _LoanFormDialogState();
}

class _LoanFormDialogState extends ConsumerState<LoanFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _uuid = const Uuid();
  late final String _newLoanId = _uuid.v4();

  late TextEditingController _nameController;
  late TextEditingController _principalController;
  late TextEditingController _interestController;
  late TextEditingController _termController;
  late TextEditingController _emiController;

  String _loanType = 'borrowed';
  String? _accountId;
  bool _isFlexibleInterest = false;
  bool _createRecurringSchedule = false;
  bool _disburseToAccount = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final l = widget.loanToEdit;
    _nameController = TextEditingController(text: l?.borrowerLenderName ?? '');
    _principalController = TextEditingController(text: l != null ? l.principal.toString() : '');
    _interestController = TextEditingController(text: l != null ? l.interestRate.toString() : '0.0');
    _termController = TextEditingController(text: l != null ? l.termMonths.toString() : '12');
    _emiController = TextEditingController(text: l != null ? l.emiAmount.toString() : '0.0');
    _emiController.addListener(() => setState(() {}));

    if (l != null) {
      _loanType = l.loanType;
      _accountId = l.accountId;
      _isFlexibleInterest = l.isFlexibleInterest;
      _disburseToAccount = false;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _principalController.dispose();
    _interestController.dispose();
    _termController.dispose();
    _emiController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_accountId == null) return;

    final name = _nameController.text.trim();
    final principal = double.tryParse(_principalController.text.trim()) ?? 0.0;
    final interest = double.tryParse(_interestController.text.trim()) ?? 0.0;
    final term = int.tryParse(_termController.text.trim()) ?? 12;
    final emi = double.tryParse(_emiController.text.trim()) ?? 0.0;

    if (principal <= 0) return;
    if (_isSaving) return;
    setState(() => _isSaving = true);

    var loanSaved = false;
    try {
      if (widget.loanToEdit != null) {
        final updated = widget.loanToEdit!.copyWith(
          borrowerLenderName: name,
          interestRate: interest,
          isFlexibleInterest: _isFlexibleInterest,
          termMonths: term,
          emiAmount: emi,
        );
        await ref.read(loanProvider.notifier).updateLoan(updated);
      } else {
        final newLoan = Loan(
          id: _newLoanId,
          accountId: _accountId!,
          borrowerLenderName: name,
          loanType: _loanType,
          principal: principal,
          interestRate: interest,
          isFlexibleInterest: _isFlexibleInterest,
          termMonths: term,
          outstandingBalance: principal,
          startDate: DateTime.now(),
          emiAmount: emi,
        );
        await ref.read(loanProvider.notifier).createLoan(newLoan, disburseToAccount: _disburseToAccount);
      }
      loanSaved = true;

      if (_createRecurringSchedule && emi > 0) {
        final now = DateTime.now();
        final recurring = RecurringTransaction(
          id: _uuid.v4(),
          title: 'EMI: $name',
          sourceAccountId: _accountId!,
          type: _loanType == 'borrowed' ? 'expense' : 'income',
          categoryId: _loanType == 'borrowed' ? 'cat_exp_emi' : 'cat_inc_other',
          amount: emi,
          frequency: 'monthly',
          startDate: now,
          nextExecutionDate: _nextMonthlyDate(now),
          isActive: true,
        );
        await ref.read(recurringProvider.notifier).createRecurring(recurring);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(loanSaved
              ? 'Loan saved, but the recurring schedule failed: $error'
              : 'Could not save loan: $error'),
        ));
        setState(() => _isSaving = false);
      }
      return;
    }

    if (mounted) {
      setState(() => _isSaving = false);
      Navigator.pop(context);
    }
  }

  DateTime _nextMonthlyDate(DateTime date) {
    final nextMonth = DateTime(date.year, date.month + 1, 1);
    final day = date.day
        .clamp(1, DateUtils.getDaysInMonth(nextMonth.year, nextMonth.month))
        .toInt();
    return DateTime(
      nextMonth.year,
      nextMonth.month,
      day,
      date.hour,
      date.minute,
      date.second,
    );
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountProvider).accounts;
    final isEditing = widget.loanToEdit != null;

    if (_accountId == null && accounts.isNotEmpty) {
      _accountId = accounts.first.id;
    }

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isEditing ? 'Edit Loan Record' : 'Record Loan or Debt',
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 20),
                  DropdownButtonFormField<String>(
                    value: _loanType,
                    decoration: const InputDecoration(labelText: 'Classification'),
                    items: const [
                      DropdownMenuItem(value: 'borrowed', child: Text('Borrowed Money (Liability / Debt)')),
                      DropdownMenuItem(value: 'lent', child: Text('Lent to Others (Receivable / Asset)')),
                    ],
                    onChanged: isEditing ? null : (v) {
                      if (v != null) setState(() => _loanType = v);
                    },
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _nameController,
                    decoration: InputDecoration(
                      labelText: _loanType == 'borrowed' ? 'Lender / Bank Name *' : 'Borrower / Friend Name *',
                      hintText: _loanType == 'borrowed' ? 'e.g. HDFC Home Loan' : 'e.g. Alex',
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Required'
                        : v.trim().length > 200
                            ? 'Must be 200 characters or fewer'
                            : null,
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    value: accounts.any((a) => a.id == _accountId)
                        ? _accountId
                        : (accounts.isNotEmpty ? accounts.first.id : null),
                    decoration: const InputDecoration(labelText: 'Linked Bank Account *'),
                    items: accounts.map((a) => DropdownMenuItem(value: a.id, child: Text(a.name))).toList(),
                    onChanged: isEditing ? null : (v) => setState(() => _accountId = v),
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Flexible / Floating Interest Rate', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    subtitle: const Text(
                      'Enable for variable loans (repo-rate linked or fluctuating rates)',
                      style: TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                    value: _isFlexibleInterest,
                    activeColor: AppColors.primary,
                    onChanged: (val) => setState(() => _isFlexibleInterest = val),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _principalController,
                          readOnly: isEditing,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Principal Amount *', hintText: '0.00'),
                          validator: (v) {
                            final amount = double.tryParse(v?.trim() ?? '');
                            if (amount == null || !amount.isFinite || amount <= 0) {
                              return 'Enter a valid amount greater than zero';
                            }
                            return null;
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _interestController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: _isFlexibleInterest ? 'Floating Rate (%)' : 'Interest Rate (%)',
                            hintText: '8.5',
                            helperText: _isFlexibleInterest ? 'Variable benchmark rate' : null,
                          ),
                          validator: (v) {
                            final rate = double.tryParse(v?.trim() ?? '0');
                            if (rate == null || !rate.isFinite || rate < 0 || rate > 999.999999) {
                              return 'Enter a valid non-negative rate';
                            }
                            return null;
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _termController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Tenure (Months)', hintText: '12'),
                          validator: (v) {
                            final months = int.tryParse(v?.trim() ?? '');
                            return months == null || months <= 0 ? 'Enter months greater than zero' : null;
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _emiController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Monthly EMI Amount', hintText: '0.00'),
                          validator: (v) {
                            final amount = double.tryParse(v?.trim() ?? '0');
                            return amount == null || !amount.isFinite || amount < 0
                                ? 'Enter zero or a positive EMI amount'
                                : null;
                          },
                        ),
                      ),
                    ],
                  ),
                  if ((double.tryParse(_emiController.text.trim()) ?? 0.0) > 0) ...[
                    const SizedBox(height: 10),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Auto-Schedule Recurring Monthly EMI', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      subtitle: const Text('Queues this EMI in Scheduled & Recurring payments module', style: TextStyle(fontSize: 11, color: Colors.grey)),
                      value: _createRecurringSchedule,
                      activeColor: AppColors.primary,
                      onChanged: (val) => setState(() => _createRecurringSchedule = val),
                    ),
                  ],
                  if (!isEditing) ...[
                    const SizedBox(height: 10),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        _loanType == 'borrowed'
                            ? 'Disburse Principal to Account (+)'
                            : 'Disburse Principal from Account (-)',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        _loanType == 'borrowed'
                            ? 'Records an income transaction and increases your account balance'
                            : 'Records an expense transaction and decreases your account balance',
                        style: const TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                      value: _disburseToAccount,
                      activeColor: AppColors.income,
                      onChanged: (val) => setState(() => _disburseToAccount = val),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 12),
                      ElevatedButton(
                        onPressed: _isSaving ? null : _save,
                        child: Text(isEditing ? 'Save' : 'Record Loan'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
