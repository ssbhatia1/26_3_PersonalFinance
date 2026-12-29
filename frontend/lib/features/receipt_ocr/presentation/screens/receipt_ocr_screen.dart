import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/providers/database_provider.dart';
import '../../../accounts/presentation/providers/account_provider.dart';
import '../../../attachments/presentation/widgets/attachment_preview_dialog.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../categories/presentation/providers/category_provider.dart';
import '../../data/models/receipt_ocr_record.dart';
import '../providers/receipt_ocr_provider.dart';

class ReceiptOcrScreen extends ConsumerWidget {
  const ReceiptOcrScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(receiptOcrProvider);
    final notifier = ref.read(receiptOcrProvider.notifier);
    final accounts = ref.watch(accountProvider).accounts;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Receipt OCR & Extraction'),
        actions: [
          IconButton(
            tooltip: 'Upload Receipt',
            icon: const Icon(Icons.upload_file_rounded),
            onPressed: accounts.isEmpty
                ? null
                : () => _pickAndUploadReceipt(
                      context,
                      notifier,
                      accounts.map((a) => (id: a.id, name: a.name, currency: a.currency)).toList(),
                    ),
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: notifier.refresh,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: notifier.refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              color: state.isProviderConfigured
                  ? Theme.of(context).colorScheme.primaryContainer
                  : Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(
                      state.isProviderConfigured
                          ? Icons.document_scanner_outlined
                          : Icons.block_outlined,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        state.isProviderConfigured
                            ? 'OCR provider active: ${state.providerName}. Extracted fields require your confirmation before posting.'
                            : 'Live OCR extraction is BLOCKED (provider: ${state.providerName}). '
                              'Attach receipts locally, review/edit fields manually, and confirm to create a transaction.',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (state.error != null) ...[
              const SizedBox(height: 12),
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    state.error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (state.isLoading && state.records.isEmpty)
              const Center(child: CircularProgressIndicator())
            else if (state.records.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      const Icon(Icons.receipt_long_outlined, size: 48),
                      const SizedBox(height: 8),
                      const Text(
                        'No receipts queued for extraction',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Attach a receipt image (JPG, PNG, WEBP) or document (PDF, TXT) to extract, review, and confirm an expense transaction.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        icon: const Icon(Icons.add_photo_alternate_outlined),
                        label: const Text('Attach Receipt'),
                        onPressed: accounts.isEmpty
                            ? null
                            : () => _pickAndUploadReceipt(
                                  context,
                                  notifier,
                                  accounts.map((a) => (id: a.id, name: a.name, currency: a.currency)).toList(),
                                ),
                      ),
                    ],
                  ),
                ),
              )
            else
              for (final record in state.records)
                Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                record.merchantName ?? 'Receipt #${record.id.substring(0, 8)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            Chip(
                              label: Text(
                                '${record.ocrStatus.toUpperCase()} • ${record.reviewStatus.toUpperCase()}',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Total: ${record.totalAmount != null ? '${record.currencyCode ?? ''} ${record.totalAmount!.toStringAsFixed(2)}' : 'Needs manual entry'}'
                          '${record.receiptDateTime != null ? ' • Date: ${record.receiptDateTime}' : ''}',
                        ),
                        if (record.errorMessage != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            record.errorMessage!,
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                        if (record.warnings.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          for (final w in record.warnings)
                            Text(
                              '⚠ $w',
                              style: const TextStyle(fontSize: 12),
                            ),
                        ],
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              icon: const Icon(Icons.visibility_outlined, size: 18),
                              label: const Text('Preview Receipt'),
                              onPressed: () => _previewAttachment(context, ref, record.attachmentId),
                            ),
                            if (!record.isConfirmed) ...[
                              OutlinedButton.icon(
                                icon: const Icon(Icons.refresh_rounded, size: 18),
                                label: Text('Retry OCR (${record.retryCount})'),
                                onPressed: () => notifier.retry(record.id),
                              ),
                              FilledButton.icon(
                                icon: const Icon(Icons.edit_note_rounded, size: 18),
                                label: const Text('Review & Confirm'),
                                onPressed: () => _openReviewDialog(context, ref, record),
                              ),
                            ] else
                              Chip(
                                avatar: const Icon(Icons.check_circle_outline, size: 16),
                                label: Text('Posted Tx: ${record.confirmedTransactionId!.substring(0, 8)}'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Future<void> _previewAttachment(
    BuildContext context,
    WidgetRef ref,
    String attachmentId,
  ) async {
    final ownerId = ref.read(authProvider).user?.id;
    if (ownerId == null) return;
    final att = await ref
        .read(attachmentRepositoryProvider)
        .getAttachmentById(attachmentId, ownerId: ownerId);
    if (att != null && context.mounted) {
      await AttachmentPreviewDialog.show(context: context, attachments: [att]);
    }
  }

  Future<void> _pickAndUploadReceipt(
    BuildContext context,
    ReceiptOcrNotifier notifier,
    List<({String id, String name, String currency})> accounts,
  ) async {
    String selectedAccountId = accounts.first.id;
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'pdf', 'txt'],
    );
    if (result.isEmpty) return;
    final picked = result.first;
    final pickedBytes = await picked.readAsBytes();
    if (!context.mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Attach Receipt for OCR'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('File: ${picked.name}'),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: selectedAccountId,
                decoration: const InputDecoration(labelText: 'Target Account'),
                items: accounts
                    .map(
                      (a) => DropdownMenuItem(
                        value: a.id,
                        child: Text('${a.name} (${a.currency})'),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setLocal(() => selectedAccountId = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Attach & Extract'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      await notifier.uploadReceipt(
        accountId: selectedAccountId,
        sourcePath: picked.path,
        fileBytes: pickedBytes,
        fileName: picked.name,
      );
    }
  }

  Future<void> _openReviewDialog(
    BuildContext context,
    WidgetRef ref,
    ReceiptOcrRecord record,
  ) async {
    final accounts = ref.read(accountProvider).accounts;
    if (accounts.isEmpty) return;
    final categories = ref.read(categoryManagementProvider).expenseCategories;
    final notifier = ref.read(receiptOcrProvider.notifier);

    String accountId = accounts.any((a) => a.id == record.accountId)
        ? record.accountId!
        : accounts.first.id;
    String? categoryId;
    final merchantCtrl = TextEditingController(text: record.merchantName ?? '');
    final dateCtrl = TextEditingController(
      text: record.receiptDateTime ??
          DateTime.now().toIso8601String().substring(0, 10),
    );
    final totalCtrl = TextEditingController(
      text: record.totalAmount?.toStringAsFixed(2) ?? '',
    );
    final methodCtrl = TextEditingController(text: record.paymentMethod ?? '');
    final notesCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Review & Confirm Receipt'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (record.rawOcrText != null && record.rawOcrText!.isNotEmpty) ...[
                  const Text(
                    'Raw OCR Text:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade400),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      record.rawOcrText!,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                DropdownButtonFormField<String>(
                  value: accountId,
                  decoration: const InputDecoration(labelText: 'Account'),
                  items: accounts
                      .map(
                        (a) => DropdownMenuItem(
                          value: a.id,
                          child: Text('${a.name} (${a.currency})'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setLocal(() => accountId = v);
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: merchantCtrl,
                  decoration: InputDecoration(
                    labelText: 'Merchant',
                    helperText: record.fieldConfidence['merchantName'] != null
                        ? 'Confidence: ${(record.fieldConfidence['merchantName']! * 100).round()}%'
                        : null,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: totalCtrl,
                  decoration: InputDecoration(
                    labelText: 'Total Amount',
                    helperText: record.fieldConfidence['totalAmount'] != null
                        ? 'Confidence: ${(record.fieldConfidence['totalAmount']! * 100).round()}%'
                        : null,
                  ),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: dateCtrl,
                  decoration: const InputDecoration(labelText: 'Date (YYYY-MM-DD)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: methodCtrl,
                  decoration: const InputDecoration(labelText: 'Payment Method'),
                ),
                if (categories.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String?>(
                    value: categoryId,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Uncategorized'),
                      ),
                      ...categories
                          .where((c) => c.type == 'expense')
                          .map(
                            (c) => DropdownMenuItem<String?>(
                              value: c.id,
                              child: Text(c.name),
                            ),
                          ),
                    ],
                    onChanged: (v) => setLocal(() => categoryId = v),
                  ),
                ],
                const SizedBox(height: 8),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'Notes'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await notifier.saveReview(recordId: record.id, reject: true);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Reject'),
            ),
            TextButton(
              onPressed: () async {
                await notifier.saveReview(
                  recordId: record.id,
                  accountId: accountId,
                  merchantName: merchantCtrl.text.trim(),
                  receiptDateTime: dateCtrl.text.trim(),
                  totalAmount: double.tryParse(totalCtrl.text.trim()),
                  paymentMethod: methodCtrl.text.trim(),
                );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Save Draft'),
            ),
            FilledButton(
              onPressed: () async {
                final amount = double.tryParse(totalCtrl.text.trim());
                if (amount == null || amount <= 0) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('Enter a positive total amount.')),
                  );
                  return;
                }
                final parsedDate =
                    DateTime.tryParse(dateCtrl.text.trim()) ?? DateTime.now();
                await notifier.confirmAndCreateTransaction(
                  recordId: record.id,
                  accountId: accountId,
                  categoryId: categoryId,
                  amount: amount,
                  transactionDate: parsedDate,
                  merchantName: merchantCtrl.text.trim(),
                  paymentMethod: methodCtrl.text.trim(),
                  notes: notesCtrl.text.trim(),
                );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Confirm & Create Transaction'),
            ),
          ],
        ),
      ),
    );
  }
}
