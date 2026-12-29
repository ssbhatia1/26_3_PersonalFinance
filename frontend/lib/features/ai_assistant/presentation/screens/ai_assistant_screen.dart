import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/ai_assistant_provider.dart';

class AiAssistantScreen extends ConsumerStatefulWidget {
  const AiAssistantScreen({super.key});

  @override
  ConsumerState<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends ConsumerState<AiAssistantScreen> {
  final _controller = TextEditingController();

  static const List<String> _suggestedQuestions = [
    'How much did I spend this month?',
    'What are my largest expense categories?',
    'How much income did I receive this month?',
    'What is my current budget utilization?',
    'What is my current account balance?',
    'How am I progressing toward my savings goals?',
    'How much outstanding loan balance do I have?',
    'Summarize my financial position.',
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(aiAssistantProvider);
    final notifier = ref.read(aiAssistantProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Financial Assistant'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: state.isLoading ? null : notifier.refresh,
          ),
          IconButton(
            tooltip: 'New Conversation',
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: notifier.startNewConversation,
          ),
          if (state.selectedConversationId != null)
            IconButton(
              tooltip: 'Delete Conversation',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () =>
                  notifier.deleteConversation(state.selectedConversationId!),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Card(
              color: state.isProviderConfigured
                  ? Theme.of(context).colorScheme.primaryContainer
                  : Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    Icon(
                      state.isProviderConfigured
                          ? Icons.smart_toy_outlined
                          : Icons.info_outline_rounded,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        state.providerNotice.isNotEmpty
                            ? state.providerNotice
                            : (state.isProviderConfigured
                                ? 'AI provider "${state.providerName}" active. Read-only grounded answers.'
                                : 'Live external AI prose is BLOCKED (provider: ${state.providerName}). '
                                  'Answers use deterministic calculations from your verified local SQLite records.'),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (state.conversations.length > 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: DropdownButtonFormField<String>(
                value: state.selectedConversationId,
                decoration: const InputDecoration(
                  labelText: 'Conversation History',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: state.conversations
                    .map(
                      (c) => DropdownMenuItem(
                        value: c.id,
                        child: Text(
                          c.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (id) {
                  if (id != null) notifier.selectConversation(id);
                },
              ),
            ),
          if (state.insights != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                title: Text(
                  'Financial Insights (${state.insights!.periodStart} to ${state.insights!.periodEnd})',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Text(
                      state.insights!.summaryText,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          if (state.error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        state.error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ),
                      if (state.lastFailedQuestion != null) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton.icon(
                              icon: const Icon(Icons.refresh, size: 16),
                              label: const Text('Retry'),
                              onPressed: state.isSending
                                  ? null
                                  : notifier.retryLastQuestion,
                            ),
                            if (state.isOffline)
                              TextButton(
                                onPressed: state.isSending
                                    ? null
                                    : notifier.askOfflineLocalFallback,
                                child: const Text('Use Local Offline Summary'),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          Expanded(
            child: state.messages.isEmpty
                ? ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text(
                        'Suggested Financial Questions',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _suggestedQuestions
                            .map(
                              (q) => ActionChip(
                                label: Text(q),
                                onPressed: state.isSending
                                    ? null
                                    : () => notifier.sendMessage(q),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: state.messages.length,
                    itemBuilder: (ctx, i) {
                      final msg = state.messages[i];
                      final isUser = msg.role == 'user';
                      return Align(
                        alignment: isUser
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Card(
                          color: isUser
                              ? Theme.of(context).colorScheme.primaryContainer
                              : Theme.of(context).colorScheme.surfaceContainerHighest,
                          margin: const EdgeInsets.only(bottom: 10),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  msg.contentText,
                                  style: const TextStyle(fontSize: 13),
                                ),
                                if (!isUser && msg.periodStart != null) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    'Source period: ${msg.periodStart} to ${msg.periodEnd}'
                                    '${msg.currencyFilter != null ? ' • Currency: ${msg.currencyFilter}' : ''}'
                                    ' • Status: ${msg.providerStatus}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      decoration: const InputDecoration(
                        hintText: 'Ask about spending, balances, categories...',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onSubmitted: (_) => _submit(notifier),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    icon: state.isSending
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded),
                    label: const Text('Ask'),
                    onPressed: state.isSending ? null : () => _submit(notifier),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _submit(AiAssistantNotifier notifier) async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _controller.clear();
    await notifier.sendMessage(text);
  }
}
