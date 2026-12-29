import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../../shared/providers/database_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../data/models/support_request.dart';
import '../../data/repositories/support_repository.dart';

class SupportState {
  final bool isLoading;
  final List<SupportRequestRecord> requests;
  final SanitizedDiagnosticReport? diagnostics;
  final String? error;

  const SupportState({
    this.isLoading = false,
    this.requests = const [],
    this.diagnostics,
    this.error,
  });

  SupportState copyWith({
    bool? isLoading,
    List<SupportRequestRecord>? requests,
    SanitizedDiagnosticReport? diagnostics,
    String? error,
    bool clearError = false,
  }) {
    return SupportState(
      isLoading: isLoading ?? this.isLoading,
      requests: requests ?? this.requests,
      diagnostics: diagnostics ?? this.diagnostics,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class SupportNotifier extends StateNotifier<SupportState> {
  final SupportRepository _repository;
  final String? _userId;

  SupportNotifier(this._repository, this._userId) : super(const SupportState()) {
    refresh();
  }

  Future<void> refresh() async {
    final userId = _userId;
    if (userId == null) {
      state = const SupportState();
      return;
    }
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final requests = await _repository.listRequests(userId);
      final diagnostics = await _repository.generateDiagnostics(userId);
      state = state.copyWith(
        isLoading: false,
        requests: requests,
        diagnostics: diagnostics,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> createRequest({
    required String subject,
    required String category,
    required String description,
    bool includeSanitizedDiagnostics = true,
  }) async {
    final userId = _userId;
    if (userId == null) return;
    try {
      await _repository.createRequest(
        ownerId: userId,
        subject: subject,
        category: category,
        description: description,
        includeSanitizedDiagnostics: includeSanitizedDiagnostics,
      );
      await refresh();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> updateStatus(String requestId, String status) async {
    final userId = _userId;
    if (userId == null) return;
    await _repository.updateStatus(
      ownerId: userId,
      requestId: requestId,
      status: status,
    );
    await refresh();
  }

  Future<String?> exportPackage(String requestId) async {
    final userId = _userId;
    if (userId == null) return null;
    final json = await _repository.exportRequestPackage(
      ownerId: userId,
      requestId: requestId,
    );
    await refresh();
    return json;
  }

  Future<void> deleteRequest(String requestId) async {
    final userId = _userId;
    if (userId == null) return;
    await _repository.deleteRequest(ownerId: userId, requestId: requestId);
    await refresh();
  }
}

final supportProvider = StateNotifierProvider<SupportNotifier, SupportState>((
  ref,
) {
  final repo = ref.watch(supportRepositoryProvider);
  final userId = ref.watch(authProvider.select((s) => s.user?.id));
  return SupportNotifier(repo, userId);
});
