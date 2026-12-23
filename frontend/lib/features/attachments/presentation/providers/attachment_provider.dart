import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/models/attachment.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';

/// Provider for loading attachments belonging to a transaction
final transactionAttachmentsProvider =
    FutureProvider.family<List<AttachmentModel>, String>((ref, transactionId) async {
  if (transactionId.isEmpty) return [];
  final repo = ref.watch(attachmentRepositoryProvider);
  return await repo.getAttachmentsByTransaction(transactionId);
});

final allAttachmentsProvider = FutureProvider<List<AttachmentModel>>((ref) async {
  return ref.watch(attachmentRepositoryProvider).getAllAttachments();
});

/// Controller for mutating attachments (adding, deleting, refreshing)
class AttachmentController {
  final Ref _ref;

  AttachmentController(this._ref);

  Future<void> deleteAttachment(String attachmentId, String transactionId) async {
    final repo = _ref.read(attachmentRepositoryProvider);
    await repo.deleteAttachment(attachmentId);
    _ref.invalidate(transactionAttachmentsProvider(transactionId));
    _ref.invalidate(allAttachmentsProvider);
    // Also reload transaction list to update attachment count
    await _ref.read(transactionProvider.notifier).loadTransactions();
  }

  Future<AttachmentModel> addAttachment({
    required String transactionId,
    String? sourcePath,
    Uint8List? fileBytes,
    required String fileName,
    int? fileSize,
    String? fileType,
  }) async {
    final repo = _ref.read(attachmentRepositoryProvider);
    final att = await repo.copyAndSaveAttachment(
      transactionId: transactionId,
      sourcePath: sourcePath,
      fileBytes: fileBytes,
      fileName: fileName,
      fileSize: fileSize,
      fileType: fileType,
    );
    _ref.invalidate(transactionAttachmentsProvider(transactionId));
    _ref.invalidate(allAttachmentsProvider);
    await _ref.read(transactionProvider.notifier).loadTransactions();
    return att;
  }
}

final attachmentControllerProvider = Provider<AttachmentController>((ref) {
  return AttachmentController(ref);
});
