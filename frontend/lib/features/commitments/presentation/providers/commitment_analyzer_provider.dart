import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../../shared/providers/database_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../data/models/commitment_analysis.dart';
import '../../data/repositories/commitment_analyzer_repository.dart';

class CommitmentAnalyzerState {
  final CommitmentAnalysis? analysis;
  final bool isLoading;
  final String? error;

  const CommitmentAnalyzerState({
    this.analysis,
    this.isLoading = false,
    this.error,
  });

  CommitmentAnalyzerState copyWith({
    CommitmentAnalysis? analysis,
    bool? isLoading,
    String? error,
    bool clearError = false,
  }) {
    return CommitmentAnalyzerState(
      analysis: analysis ?? this.analysis,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class CommitmentAnalyzerNotifier
    extends StateNotifier<CommitmentAnalyzerState> {
  final CommitmentAnalyzerRepository repository;
  final String ownerId;

  CommitmentAnalyzerNotifier({
    required this.repository,
    required this.ownerId,
    bool autoLoad = true,
  }) : super(const CommitmentAnalyzerState()) {
    if (autoLoad) {
      load();
    }
  }

  Future<void> load() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final result = await repository.analyze(ownerId: ownerId);
      state = state.copyWith(analysis: result, isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> dismissFalsePositive(String itemKey) async {
    await repository.dismissFalsePositive(ownerId: ownerId, itemKey: itemKey);
    await load();
  }

  Future<void> confirmCommitment(String itemKey) async {
    await repository.confirmCommitment(ownerId: ownerId, itemKey: itemKey);
    await load();
  }

  Future<void> resetReviewOverrides() async {
    await repository.clearReviewOverrides(ownerId: ownerId);
    await load();
  }
}

final commitmentAnalyzerProvider = StateNotifierProvider<
    CommitmentAnalyzerNotifier, CommitmentAnalyzerState>((ref) {
  final repository = ref.watch(commitmentAnalyzerRepositoryProvider);
  final userId = ref.watch(authProvider.select((s) => s.user?.id));
  return CommitmentAnalyzerNotifier(
    repository: repository,
    ownerId: userId ?? 'usr_demo_primary',
  );
});
