import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/currency_metrics.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../data/models/account.dart';
import '../../data/models/account_validation.dart';
import '../providers/account_provider.dart';

class DeleteAccountDialog extends ConsumerStatefulWidget {
  final Account account;

  const DeleteAccountDialog({super.key, required this.account});

  @override
  ConsumerState<DeleteAccountDialog> createState() =>
      _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends ConsumerState<DeleteAccountDialog> {
  final TextEditingController _nameConfirmController = TextEditingController();
  bool _understandCheckbox = false;
  bool _isLoading = false;
  int _transactionCount = 0;
  int _totalReferenceCount = 0;
  bool _hasActiveReferences = false;
  bool _isStatsLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  @override
  void dispose() {
    _nameConfirmController.dispose();
    super.dispose();
  }

  Future<void> _loadStats() async {
    final stats = await ref
        .read(accountRepositoryProvider)
        .getAccountTransactionStats(
          widget.account.id,
          userId: ref.read(authProvider).user?.id,
        );
    if (mounted) {
      setState(() {
        _transactionCount = (stats['transactionCount'] as int?) ?? 0;
        _totalReferenceCount =
            (stats['totalReferenceCount'] as int?) ?? _transactionCount;
        _hasActiveReferences =
            (stats['hasActiveReferences'] as bool?) ??
            (_totalReferenceCount > 0);
        _isStatsLoaded = true;
      });
    }
  }

  bool get _canDelete {
    if (!_isStatsLoaded || _hasActiveReferences) return false;
    final typedName = _nameConfirmController.text.trim().toLowerCase();
    final actualName = widget.account.name.trim().toLowerCase();
    return _understandCheckbox && typedName == actualName && !_isLoading;
  }

  Future<void> _executeArchive() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      await ref
          .read(accountProvider.notifier)
          .archiveAccount(widget.account.id);
      if (mounted) {
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Account "${widget.account.name}" archived (closed) with all financial history preserved.',
            ),
            backgroundColor: AppColors.primary,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to archive account: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _executeDelete() async {
    if (!_canDelete) return;

    setState(() => _isLoading = true);
    try {
      await ref.read(accountProvider.notifier).deleteAccount(widget.account.id);

      if (mounted) {
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Account "${widget.account.name}" was deleted.'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } on AccountHasHistoryException catch (e) {
      if (mounted) {
        setState(() {
          _hasActiveReferences = true;
          _isLoading = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message),
            backgroundColor: AppColors.warning,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to delete account: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final curr = CurrencyMetricsCalculator.symbolForCode(
      widget.account.currency,
      settings.currency,
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final digits = AccountValidation.decimalDigitsForCurrency(
      widget.account.currency,
    );

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
      contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      actionsPadding: const EdgeInsets.all(16),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color:
                  (_hasActiveReferences ? AppColors.warning : AppColors.error)
                      .withAlpha(30),
              shape: BoxShape.circle,
            ),
            child: Icon(
              _hasActiveReferences
                  ? Icons.archive_outlined
                  : Icons.warning_amber_rounded,
              color: _hasActiveReferences ? AppColors.warning : AppColors.error,
              size: 28,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _hasActiveReferences
                  ? 'Archive Account With History'
                  : 'Delete Account',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!_isStatsLoaded)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_hasActiveReferences) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.warning.withAlpha(70)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.shield_outlined,
                            color: AppColors.warning,
                            size: 18,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Financial History Protected',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: AppColors.warning,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${widget.account.name} has $_totalReferenceCount linked financial record(s). '
                        'Deletion is disabled so transactions, transfers, loans, goals, and audit trails are never lost. '
                        'Archive this account instead to freeze new postings while keeping history intact.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: isDark
                              ? AppColors.darkTextPrimary
                              : AppColors.lightTextPrimary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.error.withAlpha(60)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.dangerous_outlined,
                            color: AppColors.error,
                            size: 18,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Confirm Account Deletion',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: AppColors.error,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '"${widget.account.name}" has no active financial transactions or linked records and can be safely soft-deleted.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: isDark
                              ? AppColors.darkTextPrimary
                              : AppColors.lightTextPrimary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),

              // Account summary stats
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.darkCardElevated
                      : AppColors.lightCardElevated,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Flexible(
                          child: Text(
                            'Current Balance:',
                            style: TextStyle(fontSize: 13, color: Colors.grey),
                          ),
                        ),
                        Text(
                          '${CurrencyFormatter.format(widget.account.currentBalance, symbol: curr, decimalDigits: digits)} (${widget.account.currency})',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: widget.account.currentBalance < 0
                                ? AppColors.expense
                                : AppColors.income,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Flexible(
                          child: Text(
                            'Associated Transactions:',
                            style: TextStyle(fontSize: 13, color: Colors.grey),
                          ),
                        ),
                        Text(
                          _isStatsLoaded
                              ? '$_transactionCount transactions'
                              : 'Loading...',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Account Type & Status:',
                          style: TextStyle(fontSize: 13, color: Colors.grey),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${widget.account.type} (${widget.account.status.toUpperCase()})',
                            textAlign: TextAlign.end,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              if (_isStatsLoaded && !_hasActiveReferences) ...[
                const SizedBox(height: 16),
                CheckboxListTile(
                  value: _understandCheckbox,
                  onChanged: _isLoading
                      ? null
                      : (val) {
                          setState(() => _understandCheckbox = val ?? false);
                        },
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: AppColors.error,
                  title: const Text(
                    'I confirm that I want to remove this unused account from my active list.',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Type "${widget.account.name}" to confirm deletion:',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _nameConfirmController,
                  enabled: !_isLoading,
                  decoration: InputDecoration(
                    hintText: widget.account.name,
                    hintStyle: const TextStyle(
                      color: Colors.grey,
                      fontSize: 13,
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(
                        color: AppColors.error,
                        width: 1.5,
                      ),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isLoading ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        if (_isStatsLoaded && _hasActiveReferences)
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed:
                _isLoading || widget.account.status.toLowerCase() == 'closed'
                ? null
                : _executeArchive,
            icon: const Icon(Icons.archive_outlined, size: 18),
            label: Text(
              widget.account.status.toLowerCase() == 'closed'
                  ? 'Already Archived'
                  : 'Archive Account (Closed)',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          )
        else
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
              disabledBackgroundColor: AppColors.error.withAlpha(60),
              disabledForegroundColor: Colors.white54,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: _canDelete ? _executeDelete : null,
            child: _isLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text(
                    'Delete Account',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
          ),
      ],
    );
  }
}
