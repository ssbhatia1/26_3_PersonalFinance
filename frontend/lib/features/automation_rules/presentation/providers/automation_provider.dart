import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../../shared/providers/database_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../data/models/automation_rule.dart';
import '../../data/repositories/automation_rule_repository.dart';
import '../../data/services/automation_engine_service.dart';

class AutomationRulesState {
  final bool isLoading;
  final List<AutomationRule> rules;
  final List<AutomationRuleExecution> executions;
  final List<LocalNotificationItem> notifications;
  final AutomationRunResult? lastRun;
  final String? error;

  const AutomationRulesState({
    this.isLoading = false,
    this.rules = const [],
    this.executions = const [],
    this.notifications = const [],
    this.lastRun,
    this.error,
  });

  AutomationRulesState copyWith({
    bool? isLoading,
    List<AutomationRule>? rules,
    List<AutomationRuleExecution>? executions,
    List<LocalNotificationItem>? notifications,
    AutomationRunResult? lastRun,
    String? error,
    bool clearError = false,
  }) {
    return AutomationRulesState(
      isLoading: isLoading ?? this.isLoading,
      rules: rules ?? this.rules,
      executions: executions ?? this.executions,
      notifications: notifications ?? this.notifications,
      lastRun: lastRun ?? this.lastRun,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class AutomationRulesNotifier extends StateNotifier<AutomationRulesState> {
  final AutomationRuleRepository _repository;
  final AutomationEngineService _engine;
  final String? _userId;

  AutomationRulesNotifier(this._repository, this._engine, this._userId)
    : super(const AutomationRulesState()) {
    refresh();
  }

  Future<void> refresh() async {
    final userId = _userId;
    if (userId == null) {
      state = const AutomationRulesState();
      return;
    }
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final rules = await _repository.listRules(userId);
      final executions = await _repository.listExecutions(userId);
      final notifications = await _repository.listLocalNotifications(userId);
      state = state.copyWith(
        isLoading: false,
        rules: rules,
        executions: executions,
        notifications: notifications,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> createRule({
    required String name,
    required String triggerType,
    required Map<String, dynamic> condition,
    required String actionType,
    required Map<String, dynamic> action,
    int priority = 100,
  }) async {
    final userId = _userId;
    if (userId == null) return;
    try {
      await _repository.createRule(
        ownerId: userId,
        name: name,
        triggerType: triggerType,
        condition: condition,
        actionType: actionType,
        action: action,
        priority: priority,
      );
      await refresh();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> toggleRule(String ruleId, bool enabled) async {
    final userId = _userId;
    if (userId == null) return;
    await _repository.setRuleEnabled(
      ownerId: userId,
      ruleId: ruleId,
      enabled: enabled,
    );
    await refresh();
  }

  Future<void> deleteRule(String ruleId) async {
    final userId = _userId;
    if (userId == null) return;
    await _repository.deleteRule(ownerId: userId, ruleId: ruleId);
    await refresh();
  }

  Future<void> runRulesNow() async {
    final userId = _userId;
    if (userId == null) return;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final result = await _engine.runAllRules(ownerId: userId);
      final executions = await _repository.listExecutions(userId);
      final notifications = await _repository.listLocalNotifications(userId);
      state = state.copyWith(
        isLoading: false,
        lastRun: result,
        executions: executions,
        notifications: notifications,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> markNotificationRead(String notificationId) async {
    final userId = _userId;
    if (userId == null) return;
    await _repository.markNotificationRead(
      ownerId: userId,
      notificationId: notificationId,
    );
    await refresh();
  }
}

final automationEngineServiceProvider = Provider<AutomationEngineService>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final repo = ref.watch(automationRuleRepositoryProvider);
  return AutomationEngineService(db, repo);
});

final automationRulesProvider =
    StateNotifierProvider<AutomationRulesNotifier, AutomationRulesState>((ref) {
      final repo = ref.watch(automationRuleRepositoryProvider);
      final engine = ref.watch(automationEngineServiceProvider);
      final userId = ref.watch(authProvider.select((s) => s.user?.id));
      return AutomationRulesNotifier(repo, engine, userId);
    });
