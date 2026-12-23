import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/theme/app_colors.dart';
import '../../data/models/attachment.dart';
import '../providers/attachment_provider.dart';
import '../widgets/attachment_preview_dialog.dart';

class AttachmentsScreen extends ConsumerWidget {
  const AttachmentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final attachments = ref.watch(allAttachmentsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Attachments & Receipts')),
      body: attachments.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) =>
            Center(child: Text('Unable to load attachments: $error')),
        data: (items) => items.isEmpty
            ? const Center(
                child: Text(
                  'No attachments saved yet. Add receipts from a transaction.',
                ),
              )
            : RefreshIndicator(
                onRefresh: () async => ref.invalidate(allAttachmentsProvider),
                child: ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return Card(
                      child: ListTile(
                        leading: Icon(
                          item.isImage
                              ? Icons.image_outlined
                              : Icons.insert_drive_file_outlined,
                          color: AppColors.primary,
                        ),
                        title: Text(
                          item.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${item.formattedSize} • ${item.transactionId ?? 'Account attachment'}',
                        ),
                        trailing: IconButton(
                          tooltip: 'Delete attachment',
                          icon: const Icon(
                            Icons.delete_outline,
                            color: AppColors.error,
                          ),
                          onPressed: () async {
                            final confirmed = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('Delete attachment?'),
                                content: Text(
                                  'Remove ${item.fileName} from local storage?',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('Delete'),
                                  ),
                                ],
                              ),
                            );
                            if (confirmed == true) {
                              try {
                                await ref
                                    .read(attachmentControllerProvider)
                                    .deleteAttachment(
                                      item.id,
                                      item.transactionId ?? '',
                                    );
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Attachment deleted'),
                                    ),
                                  );
                                }
                              } catch (error) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Could not delete attachment: $error',
                                      ),
                                      backgroundColor: AppColors.error,
                                    ),
                                  );
                                }
                              }
                            }
                          },
                        ),
                        onTap: () => _preview(context, ref, items, index),
                      ),
                    );
                  },
                ),
              ),
      ),
    );
  }

  void _preview(
    BuildContext context,
    WidgetRef ref,
    List<AttachmentModel> attachments,
    int index,
  ) {
    AttachmentPreviewDialog.show(
      context: context,
      attachments: attachments,
      initialIndex: index,
      allowDelete: true,
      onDelete: (attachment) => ref
          .read(attachmentControllerProvider)
          .deleteAttachment(attachment.id, attachment.transactionId ?? ''),
    );
  }
}
