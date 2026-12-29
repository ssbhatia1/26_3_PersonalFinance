import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/providers/database_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../categories/presentation/providers/category_provider.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../../transactions/presentation/providers/transaction_provider.dart';
import '../../data/models/tax_models.dart';

class TaxPlanningState {
  final int financialYearStartYear;
  final int financialYearStartMonth;
  final double? assumedEffectiveRatePercent;
  final List<TaxCategoryTag> tags;
  final List<CurrencyTaxSummary> summaries;
  final bool isLoading;
  final String? error;

  const TaxPlanningState({
    required this.financialYearStartYear,
    this.financialYearStartMonth = 4,
    this.assumedEffectiveRatePercent,
    this.tags = const [],
    this.summaries = const [],
    this.isLoading = false,
    this.error,
  });

  TaxPlanningState copyWith({
    int? financialYearStartYear,
    int? financialYearStartMonth,
    double? assumedEffectiveRatePercent,
    bool clearRate = false,
    List<TaxCategoryTag>? tags,
    List<CurrencyTaxSummary>? summaries,
    bool? isLoading,
    String? error,
  }) {
    return TaxPlanningState(
      financialYearStartYear:
          financialYearStartYear ?? this.financialYearStartYear,
      financialYearStartMonth:
          financialYearStartMonth ?? this.financialYearStartMonth,
      assumedEffectiveRatePercent: clearRate
          ? null
          : (assumedEffectiveRatePercent ?? this.assumedEffectiveRatePercent),
      tags: tags ?? this.tags,
      summaries: summaries ?? this.summaries,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

class TaxPlanningNotifier extends Notifier<TaxPlanningState> {
  @override
  TaxPlanningState build() {
    final userId = ref.watch(authProvider).user?.id;
    final fyStartMonth = ref.watch(settingsProvider).financialYearStartMonth;
    ref.watch(transactionProvider);
    ref.watch(categoriesProvider('all'));
    final now = DateTime.now();
    final defaultStartYear = now.month >= fyStartMonth ? now.year : now.year - 1;
    Future.microtask(
      () => loadSummary(
        userId: userId,
        startYear: defaultStartYear,
        startMonth: fyStartMonth,
      ),
    );
    return TaxPlanningState(
      financialYearStartYear: defaultStartYear,
      financialYearStartMonth: fyStartMonth,
      isLoading: true,
    );
  }

  String _requireOwnerId() {
    final userId = ref.read(authProvider).user?.id;
    if (userId == null || userId.isEmpty) {
      throw StateError('Sign in to manage tax planning reports.');
    }
    return userId;
  }

  Future<void> loadSummary({
    String? userId,
    int? startYear,
    int? startMonth,
    double? assumedRate,
    bool clearRate = false,
  }) async {
    final activeUserId = userId ?? ref.read(authProvider).user?.id;
    final targetYear = startYear ?? state.financialYearStartYear;
    final targetMonth = startMonth ?? state.financialYearStartMonth;
    final nextRate = clearRate
        ? null
        : (assumedRate ?? state.assumedEffectiveRatePercent);

    if (activeUserId == null || activeUserId.isEmpty) {
      if (ref.mounted) {
        state = state.copyWith(
          financialYearStartYear: targetYear,
          financialYearStartMonth: targetMonth,
          assumedEffectiveRatePercent: nextRate,
          clearRate: clearRate,
          tags: const [],
          summaries: const [],
          isLoading: false,
        );
      }
      return;
    }

    state = state.copyWith(
      financialYearStartYear: targetYear,
      financialYearStartMonth: targetMonth,
      assumedEffectiveRatePercent: nextRate,
      clearRate: clearRate,
      isLoading: true,
      error: null,
    );

    try {
      final repo = ref.read(taxPlanningRepositoryProvider);
      final tags = await repo.getTags(ownerId: activeUserId);
      final summaries = await repo.generateFinancialYearSummary(
        ownerId: activeUserId,
        financialYearStartYear: targetYear,
        financialYearStartMonth: targetMonth,
        assumedEffectiveRatePercent: nextRate,
      );
      if (!ref.mounted) return;
      state = state.copyWith(
        tags: tags,
        summaries: summaries,
        isLoading: false,
      );
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> tagCategory({
    required String categoryId,
    required String taxClassification,
    String? sectionLabel,
    String? notes,
  }) async {
    final ownerId = _requireOwnerId();
    await ref.read(taxPlanningRepositoryProvider).upsertTag(
          ownerId: ownerId,
          categoryId: categoryId,
          taxClassification: taxClassification,
          sectionLabel: sectionLabel,
          notes: notes,
        );
    await loadSummary(userId: ownerId);
  }

  Future<void> untagCategory(String categoryId) async {
    final ownerId = _requireOwnerId();
    await ref.read(taxPlanningRepositoryProvider).deleteTag(
          ownerId: ownerId,
          categoryId: categoryId,
        );
    await loadSummary(userId: ownerId);
  }

  Future<String?> exportCsvToFile() async {
    final content = ref
        .read(taxPlanningRepositoryProvider)
        .exportSummaryCsv(state.summaries);
    return ref.read(settingsRepositoryProvider).saveToFile(
          content: content,
          defaultFileName:
              'tax_summary_fy_${state.financialYearStartYear}.csv',
          fileExtension: 'csv',
          dialogTitle: 'Export Tax Summary CSV',
        );
  }
}

final taxPlanningProvider =
    NotifierProvider<TaxPlanningNotifier, TaxPlanningState>(
  TaxPlanningNotifier.new,
);
