import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../../shared/providers/database_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../data/models/household_models.dart';
import '../../data/repositories/household_repository.dart';

class HouseholdState {
  final bool isLoading;
  final List<Household> households;
  final String? selectedHouseholdId;
  final HouseholdDetail? selectedDetail;
  final List<HouseholdTransactionItem> sharedTransactions;
  final String? error;

  const HouseholdState({
    this.isLoading = false,
    this.households = const [],
    this.selectedHouseholdId,
    this.selectedDetail,
    this.sharedTransactions = const [],
    this.error,
  });

  HouseholdState copyWith({
    bool? isLoading,
    List<Household>? households,
    String? selectedHouseholdId,
    HouseholdDetail? selectedDetail,
    List<HouseholdTransactionItem>? sharedTransactions,
    String? error,
    bool clearError = false,
    bool clearSelection = false,
  }) {
    return HouseholdState(
      isLoading: isLoading ?? this.isLoading,
      households: households ?? this.households,
      selectedHouseholdId:
          clearSelection ? null : (selectedHouseholdId ?? this.selectedHouseholdId),
      selectedDetail:
          clearSelection ? null : (selectedDetail ?? this.selectedDetail),
      sharedTransactions: clearSelection
          ? const []
          : (sharedTransactions ?? this.sharedTransactions),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class HouseholdNotifier extends StateNotifier<HouseholdState> {
  final HouseholdRepository _repository;
  final String? _userId;

  HouseholdNotifier(this._repository, this._userId)
    : super(const HouseholdState()) {
    refresh();
  }

  Future<void> refresh() async {
    final userId = _userId;
    if (userId == null) {
      state = const HouseholdState();
      return;
    }
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final list = await _repository.listMyHouseholds(userId);
      final targetId =
          list.any((h) => h.id == state.selectedHouseholdId)
              ? state.selectedHouseholdId
              : (list.isNotEmpty ? list.first.id : null);
      if (targetId == null) {
        state = state.copyWith(
          isLoading: false,
          households: list,
          clearSelection: true,
        );
        return;
      }
      final detail = await _repository.getHouseholdDetail(
        actingUserId: userId,
        householdId: targetId,
      );
      final txs = await _repository.getSharedTransactions(
        actingUserId: userId,
        householdId: targetId,
      );
      state = state.copyWith(
        isLoading: false,
        households: list,
        selectedHouseholdId: targetId,
        selectedDetail: detail,
        sharedTransactions: txs,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> selectHousehold(String householdId) async {
    final userId = _userId;
    if (userId == null) return;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final detail = await _repository.getHouseholdDetail(
        actingUserId: userId,
        householdId: householdId,
      );
      final txs = await _repository.getSharedTransactions(
        actingUserId: userId,
        householdId: householdId,
      );
      state = state.copyWith(
        isLoading: false,
        selectedHouseholdId: householdId,
        selectedDetail: detail,
        sharedTransactions: txs,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> createHousehold(String name) async {
    final userId = _userId;
    if (userId == null) return;
    try {
      final created = await _repository.createHousehold(
        actingUserId: userId,
        name: name,
      );
      state = state.copyWith(selectedHouseholdId: created.household.id);
      await refresh();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> addMember(String email, String role) async {
    final userId = _userId;
    final householdId = state.selectedHouseholdId;
    if (userId == null || householdId == null) return;
    try {
      await _repository.addMemberByEmail(
        actingUserId: userId,
        householdId: householdId,
        email: email,
        role: role,
      );
      await refresh();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> revokeMember(String memberId) async {
    final userId = _userId;
    final householdId = state.selectedHouseholdId;
    if (userId == null || householdId == null) return;
    try {
      await _repository.revokeMember(
        actingUserId: userId,
        householdId: householdId,
        memberId: memberId,
      );
      await refresh();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> shareAccount(String accountId, String permission) async {
    final userId = _userId;
    final householdId = state.selectedHouseholdId;
    if (userId == null || householdId == null) return;
    try {
      await _repository.shareAccount(
        actingUserId: userId,
        householdId: householdId,
        accountId: accountId,
        permission: permission,
      );
      await refresh();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> revokeShare(String shareId) async {
    final userId = _userId;
    final householdId = state.selectedHouseholdId;
    if (userId == null || householdId == null) return;
    try {
      await _repository.revokeShare(
        actingUserId: userId,
        householdId: householdId,
        shareId: shareId,
      );
      await refresh();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }
}

final householdProvider =
    StateNotifierProvider<HouseholdNotifier, HouseholdState>((ref) {
      final repo = ref.watch(householdRepositoryProvider);
      final userId = ref.watch(authProvider.select((s) => s.user?.id));
      return HouseholdNotifier(repo, userId);
    });
