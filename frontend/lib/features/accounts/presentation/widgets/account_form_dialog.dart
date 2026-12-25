import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../core/services/crypto_utils.dart';
import '../../../../core/utils/currency_metrics.dart';
import '../../data/models/account.dart';
import '../../data/models/account_validation.dart';
import '../providers/account_provider.dart';

class AccountFormDialog extends ConsumerStatefulWidget {
  final Account? accountToEdit;

  const AccountFormDialog({super.key, this.accountToEdit});

  @override
  ConsumerState<AccountFormDialog> createState() => _AccountFormDialogState();
}

class _AccountFormDialogState extends ConsumerState<AccountFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _uuid = const Uuid();

  late TextEditingController _nameController;
  late TextEditingController _institutionController;
  late TextEditingController _referenceController;
  late TextEditingController _currentBalanceController;
  late TextEditingController _openingBalanceController;
  late TextEditingController _limitController;
  late TextEditingController _interestController;
  late TextEditingController _notesController;

  String _selectedType = 'Bank Account';
  String _selectedStatus = 'active';
  String _selectedCurrency = 'INR';
  DateTime _openedDate = DateTime.now();
  bool _isSaving = false;

  late final List<String> _accountTypes;
  late final List<String> _currencies;

  @override
  void initState() {
    super.initState();
    _accountTypes = AccountValidation.displayAccountTypes;
    final acc = widget.accountToEdit;

    final baseCurrencies = List<String>.from(AccountValidation.commonCurrencies);
    if (acc != null &&
        acc.currency.trim().isNotEmpty &&
        !baseCurrencies.contains(acc.currency.trim().toUpperCase())) {
      baseCurrencies.add(acc.currency.trim().toUpperCase());
    }
    _currencies = baseCurrencies;

    if (acc != null && acc.currency.trim().isNotEmpty) {
      _selectedCurrency = acc.currency.trim().toUpperCase();
    }
    final digits = AccountValidation.decimalDigitsForCurrency(_selectedCurrency);

    _nameController = TextEditingController(text: acc?.name ?? '');
    _institutionController = TextEditingController(text: acc?.institution ?? '');
    _referenceController = TextEditingController(text: acc?.maskedReference ?? '');
    _currentBalanceController = TextEditingController(
      text: acc != null ? acc.currentBalance.toStringAsFixed(digits) : (digits == 0 ? '0' : '0.00'),
    );
    _openingBalanceController = TextEditingController(
      text: acc != null ? acc.openingBalance.toStringAsFixed(digits) : (digits == 0 ? '0' : '0.00'),
    );
    _limitController = TextEditingController(
      text: acc != null ? acc.creditLimit.toStringAsFixed(digits) : (digits == 0 ? '0' : '0.00'),
    );
    _interestController = TextEditingController(
      text: acc != null ? acc.interestRate.toStringAsFixed(2) : '0.00',
    );
    _notesController = TextEditingController(text: acc?.notes ?? '');

    if (acc != null) {
      try {
        _selectedType = AccountValidation.canonicalizeType(acc.type);
      } catch (_) {
        _selectedType = _accountTypes.first;
      }
      try {
        _selectedStatus = AccountValidation.normalizeStatus(acc.status);
      } catch (_) {
        _selectedStatus = 'active';
      }
    }
    if (acc?.openedAt != null) {
      _openedDate = acc!.openedAt!;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _institutionController.dispose();
    _referenceController.dispose();
    _currentBalanceController.dispose();
    _openingBalanceController.dispose();
    _limitController.dispose();
    _interestController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickOpenedDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _openedDate,
      firstDate: DateTime(1990),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null && mounted) {
      setState(() => _openedDate = picked);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      final name = AccountValidation.validateName(_nameController.text);
      final institution = AccountValidation.validateOptionalText(
        _institutionController.text,
        AccountValidation.maxInstitutionLength,
        'Institution',
      );
      final reference = AccountValidation.validateOptionalText(
        _referenceController.text,
        AccountValidation.maxReferenceLength,
        'Account / card reference',
      );
      final currency = AccountValidation.validateCurrencyCode(_selectedCurrency);
      final openingBal = AccountValidation.parseFinancialAmount(
        _openingBalanceController.text,
        currency,
      );
      if (openingBal == null) {
        throw const AccountValidationException(
          'Opening balance must be a valid financial amount.',
        );
      }

      final currentBal = widget.accountToEdit != null
          ? AccountValidation.parseFinancialAmount(
              _currentBalanceController.text,
              currency,
            )
          : openingBal;
      if (currentBal == null) {
        throw const AccountValidationException(
          'Current balance must be a valid financial amount.',
        );
      }

      final isCredit = _selectedType == 'Credit Card';
      final limit = isCredit
          ? AccountValidation.parseFinancialAmount(_limitController.text, currency)
          : 0.0;
      if (limit == null || limit < 0) {
        throw const AccountValidationException(
          'Credit limit must be a non-negative amount.',
        );
      }

      final interestRaw = double.tryParse(_interestController.text.trim());
      if (interestRaw == null) {
        throw const AccountValidationException(
          'Interest rate must be a valid number.',
        );
      }
      final interest = AccountValidation.validateInterestRate(interestRaw);
      final notes = _notesController.text.trim();

      final tokenRes = reference != null
          ? CryptoUtils.tokenizeSensitiveReference(reference)
          : null;
      final effectiveMaskedRef = tokenRes?['maskedDisplay'] ?? reference;

      if (widget.accountToEdit != null) {
        final oldAcc = widget.accountToEdit!;
        final minorBefore = AccountValidation.toMinorUnits(
          oldAcc.currentBalance,
          oldAcc.currency,
        );
        final minorAfter = AccountValidation.toMinorUnits(
          currentBal,
          oldAcc.currency,
        );
        final balanceChanged = minorAfter != minorBefore;
        final assignedToken =
            oldAcc.accountToken ?? tokenRes?['surrogateToken'] ?? oldAcc.token;

        final updated = oldAcc.copyWith(
          name: name,
          type: _selectedType,
          accountToken: assignedToken,
          institution: institution,
          maskedReference: effectiveMaskedRef,
          openingBalance: oldAcc.openingBalance,
          currentBalance: oldAcc.currentBalance,
          currency: oldAcc.currency,
          status: _selectedStatus,
          creditLimit: limit,
          interestRate: interest,
          openedAt: _openedDate,
          notes: notes.isNotEmpty ? notes : null,
        );

        await ref.read(accountProvider.notifier).updateAccount(updated);

        if (balanceChanged) {
          if (_selectedStatus != 'active') {
            throw const AccountValidationException(
              'Balance adjustments require an active account.',
            );
          }
          await ref.read(accountProvider.notifier).adjustAccountBalance(
            accountId: oldAcc.id,
            newBalance: currentBal,
            reason: 'Balance corrected via Edit Account',
          );
        }
      } else {
        final assignedToken =
            tokenRes?['surrogateToken'] ?? CryptoUtils.generateAccountToken();

        final newAcc = Account(
          id: _uuid.v4(),
          accountToken: assignedToken,
          name: name,
          type: _selectedType,
          institution: institution,
          maskedReference: effectiveMaskedRef,
          openingBalance: openingBal,
          currentBalance: openingBal,
          currency: currency,
          status: _selectedStatus,
          creditLimit: limit,
          interestRate: interest,
          openedAt: _openedDate,
          notes: notes.isNotEmpty ? notes : null,
        );
        await ref.read(accountProvider.notifier).addAccount(newAcc);
      }

      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save account: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCredit = _selectedType == 'Credit Card';
    final isEditing = widget.accountToEdit != null;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final symbol = CurrencyMetricsCalculator.symbolForCode(_selectedCurrency, '₹');
    final maxDecimals = AccountValidation.decimalDigitsForCurrency(_selectedCurrency);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 740),
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withAlpha(25),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        isEditing
                            ? Icons.manage_accounts_rounded
                            : Icons.account_balance_wallet_rounded,
                        color: AppColors.primary,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isEditing ? 'Edit Account Data' : 'Add New Account',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            isEditing
                                ? 'Update account metadata, lifecycle status, or reconcile balance'
                                : 'Configure a new local-first account or financial wallet',
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark ? Colors.grey[400] : Colors.grey[600],
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 16),

                // Form body
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Account Name
                        TextFormField(
                          controller: _nameController,
                          maxLength: AccountValidation.maxNameLength,
                          decoration: const InputDecoration(
                            labelText: 'Account Name *',
                            hintText:
                                'e.g., Primary Salary, Personal Cash, Axis Credit',
                            prefixIcon: Icon(Icons.badge_outlined),
                            counterText: '',
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return 'Please enter account name';
                            }
                            if (v.trim().length > AccountValidation.maxNameLength) {
                              return 'Name cannot exceed ${AccountValidation.maxNameLength} characters';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),

                        // Account Type & Status row
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: DropdownButtonFormField<String>(
                                value: _accountTypes.contains(_selectedType)
                                    ? _selectedType
                                    : _accountTypes.first,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Account Type',
                                  prefixIcon: Icon(Icons.category_outlined),
                                ),
                                items: _accountTypes
                                    .map(
                                      (t) => DropdownMenuItem(
                                        value: t,
                                        child: Text(
                                          t,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() => _selectedType = v);
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: DropdownButtonFormField<String>(
                                value: _selectedStatus,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Status',
                                  prefixIcon: Icon(Icons.toggle_on_outlined),
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'active',
                                    child: Text(
                                      'Active',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: 'frozen',
                                    child: Text(
                                      'Frozen',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: 'closed',
                                    child: Text(
                                      'Closed / Archived',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() => _selectedStatus = v);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Institution & Masked Reference
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _institutionController,
                                maxLength: AccountValidation.maxInstitutionLength,
                                decoration: const InputDecoration(
                                  labelText: 'Institution / Bank',
                                  hintText: 'e.g. HDFC, SBI, Chase',
                                  prefixIcon: Icon(Icons.account_balance_outlined),
                                  counterText: '',
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _referenceController,
                                maxLength: AccountValidation.maxReferenceLength,
                                decoration: const InputDecoration(
                                  labelText: 'Acct / Card # (Ref)',
                                  hintText: 'e.g. •••• 4242',
                                  prefixIcon: Icon(Icons.pin_outlined),
                                  counterText: '',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Balances Section
                        if (isEditing) ...[
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(
                                  children: [
                                    Icon(
                                      Icons.account_balance_wallet_outlined,
                                      size: 18,
                                      color: AppColors.primary,
                                    ),
                                    SizedBox(width: 8),
                                    Text(
                                      'Account Balance Management',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                TextFormField(
                                  controller: _currentBalanceController,
                                  enabled: _selectedStatus == 'active',
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                        signed: true,
                                      ),
                                  decoration: InputDecoration(
                                    labelText: isCredit
                                        ? 'Current Outstanding (Negative if debt)'
                                        : 'Current Ledger Balance',
                                    prefixText: '$symbol ',
                                    helperText: _selectedStatus == 'active'
                                        ? 'Modifying this records a tracked balance adjustment'
                                        : 'Reactivate account before adjusting balance',
                                    helperStyle: TextStyle(
                                      fontSize: 11,
                                      color: isDark
                                          ? Colors.grey[400]
                                          : Colors.grey[600],
                                    ),
                                  ),
                                  validator: (v) {
                                    if (v == null || v.trim().isEmpty) {
                                      return 'Enter current balance';
                                    }
                                    if (AccountValidation.parseFinancialAmount(
                                          v,
                                          _selectedCurrency,
                                        ) ==
                                        null) {
                                      return 'Enter valid amount (max $maxDecimals decimals)';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 10),
                                TextFormField(
                                  controller: _openingBalanceController,
                                  readOnly: true,
                                  enabled: false,
                                  decoration: const InputDecoration(
                                    labelText: 'Opening Balance (Immutable)',
                                    prefixIcon: Icon(
                                      Icons.history_toggle_off_rounded,
                                    ),
                                    helperText:
                                        'Fixed after creation to keep ledger reconciliation accurate',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ] else ...[
                          TextFormField(
                            controller: _openingBalanceController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: true,
                            ),
                            decoration: InputDecoration(
                              labelText: isCredit
                                  ? 'Initial Outstanding (Negative if debt) *'
                                  : 'Opening Balance *',
                              prefixText: '$symbol ',
                              hintText: maxDecimals == 0 ? '0' : '0.00',
                              prefixIcon: const Icon(
                                Icons.account_balance_wallet_outlined,
                              ),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return 'Please enter opening balance';
                              }
                              if (AccountValidation.parseFinancialAmount(
                                    v,
                                    _selectedCurrency,
                                  ) ==
                                  null) {
                                return 'Enter valid amount (max $maxDecimals decimals for $_selectedCurrency)';
                              }
                              return null;
                            },
                          ),
                        ],
                        const SizedBox(height: 14),

                        // Credit Limit (if Credit Card)
                        if (isCredit) ...[
                          TextFormField(
                            controller: _limitController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Credit Limit',
                              prefixText: '$symbol ',
                              hintText: 'e.g. 100000',
                              prefixIcon: const Icon(Icons.credit_score_outlined),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return 'Enter credit limit (0 if none)';
                              }
                              final parsed =
                                  AccountValidation.parseFinancialAmount(
                                    v,
                                    _selectedCurrency,
                                  );
                              if (parsed == null || parsed < 0) {
                                return 'Credit limit must be a non-negative amount';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                        ],

                        // Currency & Interest Rate
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                value: _currencies.contains(_selectedCurrency)
                                    ? _selectedCurrency
                                    : _currencies.first,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  labelText: isEditing
                                      ? 'Currency (Immutable)'
                                      : 'Currency *',
                                  prefixIcon: const Icon(
                                    Icons.currency_exchange_rounded,
                                  ),
                                ),
                                items: _currencies
                                    .map(
                                      (c) => DropdownMenuItem(
                                        value: c,
                                        child: Text(c),
                                      ),
                                    )
                                    .toList(),
                                onChanged: isEditing
                                    ? null
                                    : (v) {
                                        if (v != null) {
                                          setState(() => _selectedCurrency = v);
                                        }
                                      },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _interestController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: const InputDecoration(
                                  labelText: 'Interest Rate (%)',
                                  hintText: 'e.g. 3.5',
                                  prefixIcon: Icon(Icons.percent_rounded),
                                ),
                                validator: (v) {
                                  final parsed = double.tryParse(
                                    (v ?? '').trim(),
                                  );
                                  if (parsed == null ||
                                      !parsed.isFinite ||
                                      parsed < 0 ||
                                      parsed > 999.999999) {
                                    return '0% – 999.999999%';
                                  }
                                  return null;
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Opening Date Tile
                        InkWell(
                          onTap: _pickOpenedDate,
                          borderRadius: BorderRadius.circular(10),
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Opening Date',
                              prefixIcon: Icon(Icons.calendar_today_rounded),
                              suffixIcon: Icon(
                                Icons.edit_calendar_rounded,
                                size: 20,
                              ),
                            ),
                            child: Text(
                              DateFormat('dd MMMM yyyy').format(_openedDate),
                              style: const TextStyle(fontSize: 14),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Notes
                        TextFormField(
                          controller: _notesController,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Notes & Remarks',
                            hintText: 'Billing date, branch details, or notes',
                            prefixIcon: Icon(Icons.notes_rounded),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 16),

                // Dialog Actions
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _isSaving ? null : () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton(
                      onPressed: _isSaving ? null : _save,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: _isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(isEditing ? 'Save Changes' : 'Create Account'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
