import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../../shared/providers/database_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../data/models/ai_assistant_models.dart';
import '../../data/repositories/ai_assistant_repository.dart';

class AiAssistantState {
  final bool isLoading;
  final bool isSending;
  final bool isProviderConfigured;
  final bool isOffline;
  final String providerName;
  final String providerNotice;
  final AiFinancialInsights? insights;
  final List<AiConversation> conversations;
  final String? selectedConversationId;
  final List<AiMessage> messages;
  final String? error;
  final String? lastFailedQuestion;

  const AiAssistantState({
    this.isLoading = false,
    this.isSending = false,
    this.isProviderConfigured = false,
    this.isOffline = false,
    this.providerName = 'unconfigured',
    this.providerNotice = '',
    this.insights,
    this.conversations = const [],
    this.selectedConversationId,
    this.messages = const [],
    this.error,
    this.lastFailedQuestion,
  });

  AiAssistantState copyWith({
    bool? isLoading,
    bool? isSending,
    bool? isProviderConfigured,
    bool? isOffline,
    String? providerName,
    String? providerNotice,
    AiFinancialInsights? insights,
    bool clearInsights = false,
    List<AiConversation>? conversations,
    String? selectedConversationId,
    List<AiMessage>? messages,
    String? error,
    String? lastFailedQuestion,
    bool clearError = false,
    bool clearSelection = false,
  }) {
    return AiAssistantState(
      isLoading: isLoading ?? this.isLoading,
      isSending: isSending ?? this.isSending,
      isProviderConfigured: isProviderConfigured ?? this.isProviderConfigured,
      isOffline: isOffline ?? this.isOffline,
      providerName: providerName ?? this.providerName,
      providerNotice: providerNotice ?? this.providerNotice,
      insights: clearInsights ? null : (insights ?? this.insights),
      conversations: conversations ?? this.conversations,
      selectedConversationId: clearSelection
          ? null
          : (selectedConversationId ?? this.selectedConversationId),
      messages: clearSelection ? const [] : (messages ?? this.messages),
      error: clearError ? null : (error ?? this.error),
      lastFailedQuestion: clearError
          ? null
          : (lastFailedQuestion ?? this.lastFailedQuestion),
    );
  }
}

class AiAssistantNotifier extends StateNotifier<AiAssistantState> {
  final AiAssistantRepository _repository;
  final String? _ownerId;

  AiAssistantNotifier(
    this._repository,
    this._ownerId, {
    bool autoLoad = true,
  }) : super(
         AiAssistantState(
           isProviderConfigured: _repository.isProviderConfigured,
           providerName: _repository.providerName,
         ),
       ) {
    if (autoLoad) {
      refresh();
    }
  }

  Future<void> refresh() async {
    final ownerId = _ownerId;
    if (ownerId == null || ownerId.isEmpty) {
      state = AiAssistantState(
        isProviderConfigured: _repository.isProviderConfigured,
        providerName: _repository.providerName,
      );
      return;
    }
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final status = await _repository.fetchProviderStatus(ownerId);
      AiFinancialInsights? insights = state.insights;
      if (status.isLinked && !status.isOffline) {
        try {
          insights = await _repository.fetchRemoteInsights(ownerId);
        } catch (_) {
          // Keep any cached insights; do not fail conversation loading.
        }
      }

      final list = await _repository.listConversations(ownerId);
      final targetId =
          list.any((c) => c.id == state.selectedConversationId)
              ? state.selectedConversationId
              : (list.isNotEmpty ? list.first.id : null);
      final messages = targetId == null
          ? const <AiMessage>[]
          : await _repository.listMessages(
              ownerId: ownerId,
              conversationId: targetId,
            );
      state = state.copyWith(
        isLoading: false,
        isProviderConfigured: status.configured,
        isOffline: status.isOffline,
        providerName: status.providerName,
        providerNotice: status.notice,
        insights: insights,
        conversations: list,
        selectedConversationId: targetId,
        messages: messages,
        clearSelection: targetId == null,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> selectConversation(String conversationId) async {
    final ownerId = _ownerId;
    if (ownerId == null || ownerId.isEmpty) return;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final msgs = await _repository.listMessages(
        ownerId: ownerId,
        conversationId: conversationId,
      );
      state = state.copyWith(
        isLoading: false,
        selectedConversationId: conversationId,
        messages: msgs,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> startNewConversation() async {
    final ownerId = _ownerId;
    if (ownerId == null || ownerId.isEmpty) return;
    final conv = await _repository.createConversation(ownerId);
    state = state.copyWith(selectedConversationId: conv.id, messages: const []);
    await refresh();
  }

  Future<void> deleteConversation(String conversationId) async {
    final ownerId = _ownerId;
    if (ownerId == null || ownerId.isEmpty) return;
    await _repository.deleteConversation(
      ownerId: ownerId,
      conversationId: conversationId,
    );
    if (state.selectedConversationId == conversationId) {
      state = state.copyWith(clearSelection: true);
    }
    await refresh();
  }

  Future<void> sendMessage(
    String question, {
    DateTime? periodStart,
    DateTime? periodEnd,
    String? currencyCode,
  }) async {
    final ownerId = _ownerId;
    if (ownerId == null || ownerId.isEmpty) return;
    state = state.copyWith(isSending: true, clearError: true);
    try {
      final result = await _repository.askSmart(
        ownerId: ownerId,
        conversationId: state.selectedConversationId,
        question: question,
        periodStart: periodStart,
        periodEnd: periodEnd,
        currencyCode: currencyCode,
      );
      state = state.copyWith(
        isSending: false,
        isOffline: false,
        selectedConversationId: result.conversation.id,
      );
      await refresh();
    } on AiAssistantNetworkException catch (netErr) {
      state = state.copyWith(
        isSending: false,
        isOffline: true,
        error: netErr.message,
        lastFailedQuestion: question,
      );
    } catch (e) {
      state = state.copyWith(
        isSending: false,
        error: e.toString(),
        lastFailedQuestion: question,
      );
    }
  }

  Future<void> retryLastQuestion() async {
    final failed = state.lastFailedQuestion;
    if (failed == null || failed.trim().isEmpty) return;
    await sendMessage(failed);
  }

  Future<void> askOfflineLocalFallback() async {
    final ownerId = _ownerId;
    final failed = state.lastFailedQuestion;
    if (ownerId == null || ownerId.isEmpty || failed == null) return;
    state = state.copyWith(isSending: true, clearError: true);
    try {
      final result = await _repository.ask(
        ownerId: ownerId,
        conversationId: state.selectedConversationId,
        question: failed,
      );
      state = state.copyWith(
        isSending: false,
        selectedConversationId: result.conversation.id,
      );
      await refresh();
    } catch (e) {
      state = state.copyWith(isSending: false, error: e.toString());
    }
  }
}

final aiAssistantProvider =
    StateNotifierProvider<AiAssistantNotifier, AiAssistantState>((ref) {
      final repo = ref.watch(aiAssistantRepositoryProvider);
      final ownerId = ref.watch(authProvider.select((s) => s.user?.id));
      return AiAssistantNotifier(repo, ownerId);
    });
