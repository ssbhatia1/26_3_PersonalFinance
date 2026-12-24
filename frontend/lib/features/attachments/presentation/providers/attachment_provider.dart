import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/models/attachment.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';

/// Provider for loading attachments belonging to a transaction
final transactionAttachmentsProvider =
    FutureProvider.family<List<AttachmentModel>, String>((
      ref,
      transactionId,
    ) async {
      final ownerId = ref.watch(authProvider).user?.id;
      if (transactionId.isEmpty || ownerId == null || ownerId.isEmpty) {
        return [];
      }
      final repo = ref.watch(attachmentRepositoryProvider);
      return repo.getAttachmentsByTransaction(transactionId, ownerId: ownerId);
    });

final allAttachmentsProvider = FutureProvider<List<AttachmentModel>>((
  ref,
) async {
  final ownerId = ref.watch(authProvider).user?.id;
  if (ownerId == null || ownerId.isEmpty) return [];
  return ref
      .watch(attachmentRepositoryProvider)
      .getAllAttachments(ownerId: ownerId);
});

/// Controller for mutating attachments (adding, deleting, refreshing)
class AttachmentController {
  final Ref _ref;

  AttachmentController(this._ref);

  Future<void> deleteAttachment(
    String attachmentId,
    String transactionId,
  ) async {
    final repo = _ref.read(attachmentRepositoryProvider);
    final ownerId = _ref.read(authProvider).user?.id;
    if (ownerId == null || ownerId.isEmpty) {
      throw StateError('Sign in before managing attachments.');
    }
    await repo.deleteAttachment(attachmentId, ownerId: ownerId);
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
    final ownerId = _ref.read(authProvider).user?.id;
    if (ownerId == null || ownerId.isEmpty) {
      throw StateError('Sign in before managing attachments.');
    }
    final att = await repo.copyAndSaveAttachment(
      transactionId: transactionId,
      ownerId: ownerId,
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
