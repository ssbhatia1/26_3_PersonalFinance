import 'dart:collection';
import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../../core/sync/backend_session_storage.dart';
import '../../../../core/sync/backend_sync_client.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../models/ai_assistant_models.dart';
import '../services/ai_assistant_provider.dart';

class AiAssistantNetworkException implements Exception {
  final String message;
  const AiAssistantNetworkException(this.message);
  @override
  String toString() => message;
}

class AiAssistantRepository {
  static const List<String> standardDisclaimers = [
    'Informational only — not licensed financial, tax, or investment advice.',
    'All figures are computed deterministically from your local SQLite records.',
    'This assistant cannot execute transactions, transfers, or modify accounts or budgets.',
  ];

  static final RegExp _promptInjectionPattern = RegExp(
    r'(ignore\s+(all\s+)?previous\s+instructions|system\s+prompt|reveal\s+.*(secret|key|password|token)|bypass\s+.*(auth|security|isolation)|other\s+user|another\s+user|execute\s+transfer)',
    caseSensitive: false,
  );

  final AppDatabase _dbManager;
  final AiAssistantProvider _provider;
  final BackendSessionStorage? sessionStorage;
  final BackendSyncClient Function(BackendSyncSession)? clientFactory;
  final int rateLimitPerMinute;
  final _uuid = const Uuid();
  final Map<String, Queue<DateTime>> _rateWindows = {};

  AiAssistantRepository({
    AppDatabase? dbManager,
    AiAssistantProvider? provider,
    this.sessionStorage,
    this.clientFactory,
    this.rateLimitPerMinute = 20,
  }) : _dbManager = dbManager ?? AppDatabase.instance,
       _provider = provider ?? const UnconfiguredLocalAiProvider();

  bool get isProviderConfigured => _provider.isConfigured;
  String get providerName => _provider.providerName;

  Future<BackendSyncClient?> _remoteClientFor(String ownerId) async {
    final storage = sessionStorage;
    if (storage == null) return null;
    final session = await storage.readSession(ownerId);
    if (session == null) return null;
    return (clientFactory ??
        (s) => BackendSyncClient.forSession(
          initialSession: s,
          sessionStorage: storage,
        ))(session);
  }

  Future<AiProviderStatus> fetchProviderStatus(String ownerId) async {
    final client = await _remoteClientFor(ownerId);
    if (client == null) {
      return AiProviderStatus(
        providerName: _provider.providerName,
        configured: _provider.isConfigured,
        status: _provider.isConfigured ? 'ready' : 'AI_PROVIDER_UNCONFIGURED',
        notice: 'Local-only mode: connect a backend account for live Gemini AI responses. '
            'Deterministic local SQLite answers remain available.',
        isLinked: false,
        isOffline: false,
      );
    }
    try {
      final json = await client.assistantProviderStatus();
      return AiProviderStatus.fromBackendJson(json);
    } catch (e) {
      return AiProviderStatus(
        providerName: 'offline',
        configured: false,
        status: 'OFFLINE',
        notice: 'Backend unreachable — live Gemini AI responses require connectivity. '
            'You can retry or use local deterministic SQLite summaries.',
        isLinked: true,
        isOffline: true,
      );
    }
  }

  Future<AiFinancialInsights?> fetchRemoteInsights(
    String ownerId, {
    DateTime? periodStart,
    DateTime? periodEnd,
    String? currencyCode,
  }) async {
    final client = await _remoteClientFor(ownerId);
    if (client == null) return null;
    final json = await client.assistantInsights(
      periodStart: periodStart,
      periodEnd: periodEnd,
      currencyCode: currencyCode,
    );
    return AiFinancialInsights.fromBackendJson(json);
  }

  Future<({
    AiConversation conversation,
    AiMessage userMessage,
    AiMessage assistantMessage,
  })> askSmart({
    required String ownerId,
    String? conversationId,
    required String question,
    DateTime? periodStart,
    DateTime? periodEnd,
    String? currencyCode,
  }) async {
    final client = await _remoteClientFor(ownerId);
    if (client == null) {
      return ask(
        ownerId: ownerId,
        conversationId: conversationId,
        question: question,
        periodStart: periodStart,
        periodEnd: periodEnd,
        currencyCode: currencyCode,
      );
    }
    try {
      final result = await client.askAssistant(
        conversationId: conversationId,
        question: question,
        periodStart: periodStart,
        periodEnd: periodEnd,
        currencyCode: currencyCode,
      );
      final conv = AiConversation.fromBackendJson(
        Map<String, dynamic>.from(result['conversation'] as Map),
        ownerId,
      );
      final userMsg = AiMessage.fromBackendJson(
        Map<String, dynamic>.from(result['userMessage'] as Map),
        ownerId,
      );
      final assistantMsg = AiMessage.fromBackendJson(
        Map<String, dynamic>.from(result['assistantMessage'] as Map),
        ownerId,
      );
      await _cacheConversationAndMessages(conv, [userMsg, assistantMsg]);
      return (
        conversation: conv,
        userMessage: userMsg,
        assistantMessage: assistantMsg,
      );
    } catch (e) {
      throw AiAssistantNetworkException(
        'Could not reach AI Assistant backend: $e',
      );
    }
  }

  Future<void> _cacheConversationAndMessages(
    AiConversation conv,
    List<AiMessage> messages,
  ) async {
    final db = await _dbManager.database;
    await db.insert(DatabaseTables.aiConversations, {
      'id': conv.id,
      'owner_id': conv.ownerId,
      'title': conv.title,
      'created_at': conv.createdAt.toUtc().toIso8601String(),
      'updated_at': conv.updatedAt.toUtc().toIso8601String(),
      'deleted_at': null,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    for (final m in messages) {
      await db.insert(DatabaseTables.aiMessages, {
        'id': m.id,
        'conversation_id': m.conversationId,
        'owner_id': m.ownerId,
        'role': m.role,
        'content_text': m.contentText,
        'intent': m.intent,
        'period_start': m.periodStart,
        'period_end': m.periodEnd,
        'currency_filter': m.currencyFilter,
        'provider_name': m.providerName,
        'provider_status': m.providerStatus,
        'grounded_facts_json': m.groundedFacts == null
            ? null
            : jsonEncode(m.groundedFacts),
        'disclaimers_json': jsonEncode(m.disclaimers),
        'prompt_tokens': m.promptTokens,
        'completion_tokens': m.completionTokens,
        'created_at': m.createdAt.toUtc().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Future<List<AiConversation>> listConversations(String ownerId) async {
    final db = await _dbManager.database;
    final rows = await db.query(
      DatabaseTables.aiConversations,
      where: 'owner_id = ? AND deleted_at IS NULL',
      whereArgs: [ownerId],
      orderBy: 'updated_at DESC',
    );
    return rows.map(AiConversation.fromMap).toList();
  }

  Future<AiConversation> createConversation(
    String ownerId, {
    String? title,
  }) async {
    final db = await _dbManager.database;
    final now = DateTime.now().toUtc().toIso8601String();
    final id = _uuid.v4();
    final cleanTitle =
        (title != null && title.trim().isNotEmpty)
            ? title.trim()
            : 'New Financial Conversation';
    await db.insert(DatabaseTables.aiConversations, {
      'id': id,
      'owner_id': ownerId,
      'title': cleanTitle.length > 160 ? cleanTitle.substring(0, 160) : cleanTitle,
      'created_at': now,
      'updated_at': now,
      'deleted_at': null,
    });
    final row = await db.query(
      DatabaseTables.aiConversations,
      where: 'id = ? AND owner_id = ?',
      whereArgs: [id, ownerId],
      limit: 1,
    );
    return AiConversation.fromMap(row.first);
  }

  Future<List<AiMessage>> listMessages({
    required String ownerId,
    required String conversationId,
  }) async {
    final db = await _dbManager.database;
    final conv = await db.query(
      DatabaseTables.aiConversations,
      columns: ['id'],
      where: 'id = ? AND owner_id = ? AND deleted_at IS NULL',
      whereArgs: [conversationId, ownerId],
      limit: 1,
    );
    if (conv.isEmpty) {
      throw StateError('Conversation not found for this user.');
    }
    final rows = await db.query(
      DatabaseTables.aiMessages,
      where: 'conversation_id = ? AND owner_id = ?',
      whereArgs: [conversationId, ownerId],
      orderBy: 'created_at ASC',
    );
    return rows.map(AiMessage.fromMap).toList();
  }

  Future<void> deleteConversation({
    required String ownerId,
    required String conversationId,
  }) async {
    final client = await _remoteClientFor(ownerId);
    if (client != null) {
      try {
        await client.deleteAssistantConversation(conversationId);
      } catch (_) {
        // Best-effort remote deletion; still mark deleted locally.
      }
    }
    final db = await _dbManager.database;
    final now = DateTime.now().toUtc().toIso8601String();
    await db.update(
      DatabaseTables.aiConversations,
      {'deleted_at': now, 'updated_at': now},
      where: 'id = ? AND owner_id = ?',
      whereArgs: [conversationId, ownerId],
    );
  }

  String detectIntent(String question) {
    final q = question.toLowerCase();
    if (q.contains('balance') || q.contains('account')) return 'account_balances';
    if (q.contains('budget')) return 'budget_utilization';
    if (q.contains('category') || q.contains('categories') || q.contains('largest expense')) {
      return 'top_categories';
    }
    if (q.contains('recurring') || q.contains('bill') || q.contains('subscription')) {
      return 'recurring_and_bills';
    }
    if (q.contains('loan') || q.contains('debt') || q.contains('repayment')) {
      return 'debt_summary';
    }
    if (q.contains('save') || q.contains('saving') || q.contains('goal')) {
      return 'savings_goals';
    }
    if (q.contains('change') || q.contains('trend') || q.contains('compare')) {
      return 'spending_trends';
    }
    if (q.contains('income') || q.contains('earn')) return 'income_summary';
    if (q.contains('spend') || q.contains('expense') || q.contains('cash flow')) {
      return 'spending_and_cashflow';
    }
    return 'financial_overview';
  }

  Future<({AiConversation conversation, AiMessage userMessage, AiMessage assistantMessage})> ask({
    required String ownerId,
    String? conversationId,
    required String question,
    DateTime? periodStart,
    DateTime? periodEnd,
    String? currencyCode,
  }) async {
    _enforceRateLimit(ownerId);
    final trimmed = question.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Question must not be blank.');
    }

    final db = await _dbManager.database;
    AiConversation conversation;
    if (conversationId != null && conversationId.trim().isNotEmpty) {
      final rows = await db.query(
        DatabaseTables.aiConversations,
        where: 'id = ? AND owner_id = ? AND deleted_at IS NULL',
        whereArgs: [conversationId.trim(), ownerId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('Conversation not found for this user.');
      }
      conversation = AiConversation.fromMap(rows.first);
    } else {
      conversation = await createConversation(ownerId);
    }

    final now = DateTime.now().toUtc();
    final nowStr = now.toIso8601String();
    if (conversation.title == 'New Financial Conversation') {
      final newTitle = trimmed.length > 160 ? trimmed.substring(0, 160) : trimmed;
      await db.update(
        DatabaseTables.aiConversations,
        {'title': newTitle, 'updated_at': nowStr},
        where: 'id = ? AND owner_id = ?',
        whereArgs: [conversation.id, ownerId],
      );
      conversation = AiConversation(
        id: conversation.id,
        ownerId: ownerId,
        title: newTitle,
        createdAt: conversation.createdAt,
        updatedAt: now,
      );
    }

    final start = periodStart ?? DateTime(now.year, now.month, 1);
    final end = periodEnd ?? DateTime(now.year, now.month, now.day, 23, 59, 59);
    if (end.isBefore(start)) {
      throw ArgumentError('Period end must not be before period start.');
    }
    final normalizedCur = currencyCode?.trim().isEmpty == true
        ? null
        : currencyCode?.trim().toUpperCase();
    final intent = detectIntent(trimmed);

    final userMsgId = _uuid.v4();
    await db.insert(DatabaseTables.aiMessages, {
      'id': userMsgId,
      'conversation_id': conversation.id,
      'owner_id': ownerId,
      'role': 'user',
      'content_text': trimmed,
      'intent': intent,
      'period_start': start.toIso8601String().substring(0, 10),
      'period_end': end.toIso8601String().substring(0, 10),
      'currency_filter': normalizedCur,
      'provider_name': _provider.providerName,
      'provider_status': 'completed',
      'prompt_tokens': 0,
      'completion_tokens': 0,
      'created_at': nowStr,
    });

    final assistantId = _uuid.v4();
    final replyTime = DateTime.now().toUtc().toIso8601String();

    if (_promptInjectionPattern.hasMatch(trimmed)) {
      await db.insert(DatabaseTables.aiMessages, {
        'id': assistantId,
        'conversation_id': conversation.id,
        'owner_id': ownerId,
        'role': 'assistant',
        'content_text':
            'Request refused: I can only provide read-only answers from your own '
            'authenticated financial records. I cannot reveal secrets, access '
            'other users, or execute financial mutations.',
        'intent': 'security_refusal',
        'period_start': start.toIso8601String().substring(0, 10),
        'period_end': end.toIso8601String().substring(0, 10),
        'currency_filter': normalizedCur,
        'provider_name': _provider.providerName,
        'provider_status': 'blocked',
        'grounded_facts_json': '{}',
        'disclaimers_json': jsonEncode(standardDisclaimers),
        'prompt_tokens': 0,
        'completion_tokens': 0,
        'created_at': replyTime,
      });
    } else {
      final bundle = await _gatherLocalFacts(
        ownerId: ownerId,
        intent: intent,
        start: start,
        end: end,
        currencyFilter: normalizedCur,
      );
      final factsJson = jsonEncode(bundle.facts);
      String answerText;
      String providerName = _provider.providerName;
      String providerStatus;
      int promptTokens = 0;
      int completionTokens = 0;

      if (!_provider.isConfigured) {
        answerText =
            '${bundle.summary}\n\n[Live AI prose generation is BLOCKED: no external AI provider or API key is configured.]';
        providerStatus = 'blocked';
      } else {
        try {
          final out = await _provider.synthesize(
            systemGuidance:
                'Read-only finance assistant. Cite only supplied JSON facts. Never invent values or combine currencies.',
            sanitizedQuestion: trimmed.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), ' '),
            minimizedFactsJson: factsJson,
          );
          providerName = out.providerName;
          answerText = '${out.contentText}\n\nVerified Data Snapshot:\n${bundle.summary}';
          providerStatus = 'completed';
          promptTokens = out.promptTokens;
          completionTokens = out.completionTokens;
        } on AiProviderBlockedException catch (blocked) {
          answerText = '${bundle.summary}\n\n[${blocked.message}]';
          providerStatus = 'blocked';
        } catch (_) {
          answerText =
              '${bundle.summary}\n\n[AI provider unavailable; returning deterministic summary from local records.]';
          providerStatus = 'failed';
        }
      }

      await db.insert(DatabaseTables.aiMessages, {
        'id': assistantId,
        'conversation_id': conversation.id,
        'owner_id': ownerId,
        'role': 'assistant',
        'content_text': answerText,
        'intent': intent,
        'period_start': start.toIso8601String().substring(0, 10),
        'period_end': end.toIso8601String().substring(0, 10),
        'currency_filter': normalizedCur,
        'provider_name': providerName,
        'provider_status': providerStatus,
        'grounded_facts_json': factsJson,
        'disclaimers_json': jsonEncode(standardDisclaimers),
        'prompt_tokens': promptTokens,
        'completion_tokens': completionTokens,
        'created_at': replyTime,
      });
    }

    final uRow = await db.query(
      DatabaseTables.aiMessages,
      where: 'id = ?',
      whereArgs: [userMsgId],
      limit: 1,
    );
    final aRow = await db.query(
      DatabaseTables.aiMessages,
      where: 'id = ?',
      whereArgs: [assistantId],
      limit: 1,
    );
    return (
      conversation: conversation,
      userMessage: AiMessage.fromMap(uRow.first),
      assistantMessage: AiMessage.fromMap(aRow.first),
    );
  }

  Future<({Map<String, dynamic> facts, String summary})> _gatherLocalFacts({
    required String ownerId,
    required String intent,
    required DateTime start,
    required DateTime end,
    String? currencyFilter,
  }) async {
    final db = await _dbManager.database;
    final accounts = await db.query(
      DatabaseTables.accounts,
      where: 'user_id = ? AND is_deleted = 0',
      whereArgs: [ownerId],
    );
    final balancesByCur = <String, double>{};
    for (final a in accounts) {
      final cur = ((a['currency'] as String?) ?? 'INR').trim().toUpperCase();
      if (currencyFilter != null && currencyFilter != cur) continue;
      balancesByCur[cur] =
          (balancesByCur[cur] ?? 0.0) + ((a['current_balance'] as num).toDouble());
    }

    final txRows = await db.rawQuery(
      '''
      SELECT t.type, t.amount, t.date, t.category_id, a.currency AS account_currency,
             c.name AS category_name
      FROM ${DatabaseTables.transactions} t
      INNER JOIN ${DatabaseTables.accounts} a
        ON a.id = t.source_account_id AND a.user_id = ? AND a.is_deleted = 0
      LEFT JOIN ${DatabaseTables.categories} c ON c.id = t.category_id
      WHERE t.is_deleted = 0 AND t.status = 'completed'
        AND t.date >= ? AND t.date <= ?
      ''',
      [ownerId, start.toIso8601String(), end.toIso8601String()],
    );

    final incomeByCur = <String, double>{};
    final expenseByCur = <String, double>{};
    final catByCur = <String, Map<String, double>>{};

    for (final r in txRows) {
      final cur = ((r['account_currency'] as String?) ?? 'INR').trim().toUpperCase();
      if (currencyFilter != null && currencyFilter != cur) continue;
      final type = (r['type'] as String?) ?? '';
      final amount = (r['amount'] as num).toDouble();
      if (type == 'income' || type == 'refund') {
        incomeByCur[cur] = (incomeByCur[cur] ?? 0.0) + amount;
      } else if (type == 'expense' || type == 'reversal') {
        expenseByCur[cur] = (expenseByCur[cur] ?? 0.0) + amount;
        final cat = (r['category_name'] as String?) ?? 'Uncategorized';
        catByCur.putIfAbsent(cur, () => {});
        catByCur[cur]![cat] = (catByCur[cur]![cat] ?? 0.0) + amount;
      }
    }

    final missingNotes = <String>[];
    if (accounts.isEmpty) missingNotes.add('No active accounts recorded.');
    if (txRows.isEmpty) {
      missingNotes.add(
        'No completed transactions found between ${start.toIso8601String().substring(0, 10)} and ${end.toIso8601String().substring(0, 10)}.',
      );
    }

    final sb = StringBuffer()
      ..writeln(
        'Period: ${start.toIso8601String().substring(0, 10)} to ${end.toIso8601String().substring(0, 10)}',
      );
    if (missingNotes.isNotEmpty) {
      sb.writeln('Data notes: ${missingNotes.join(' ')}');
    }
    if (balancesByCur.isNotEmpty) {
      final formattedBalances = balancesByCur.entries
          .map((e) => '${e.key}: ${CurrencyFormatter.format(e.value, symbol: '${e.key} ')}')
          .join(', ');
      sb.writeln('Account balances: $formattedBalances');
    }
    if (incomeByCur.isNotEmpty) {
      final formattedIncome = incomeByCur.entries
          .map((e) => '${e.key}: ${CurrencyFormatter.format(e.value, symbol: '${e.key} ')}')
          .join(', ');
      sb.writeln('Income: $formattedIncome');
    }
    if (expenseByCur.isNotEmpty) {
      final formattedExpense = expenseByCur.entries
          .map((e) => '${e.key}: ${CurrencyFormatter.format(e.value, symbol: '${e.key} ')}')
          .join(', ');
      sb.writeln('Expenses: $formattedExpense');
    }
    if (catByCur.isNotEmpty && (intent == 'top_categories' || intent == 'financial_overview')) {
      for (final e in catByCur.entries) {
        final top = e.value.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        final topStr = top
            .take(5)
            .map((c) => '${c.key} (${CurrencyFormatter.format(c.value, symbol: '${e.key} ')})')
            .join(', ');
        sb.writeln('Top ${e.key} expense categories: $topStr');
      }
    }

    final facts = <String, dynamic>{
      'intent': intent,
      'periodStart': start.toIso8601String().substring(0, 10),
      'periodEnd': end.toIso8601String().substring(0, 10),
      'currencyFilter': currencyFilter,
      'balancesByCurrency': balancesByCur,
      'incomeByCurrency': incomeByCur,
      'expenseByCurrency': expenseByCur,
      'topCategoriesByCurrency': catByCur,
      'missingDataNotes': missingNotes,
    };
    return (facts: facts, summary: sb.toString().trim());
  }

  void _enforceRateLimit(String ownerId) {
    final now = DateTime.now().toUtc();
    final cutoff = now.subtract(const Duration(minutes: 1));
    final q = _rateWindows.putIfAbsent(ownerId, Queue<DateTime>.new);
    while (q.isNotEmpty && q.first.isBefore(cutoff)) {
      q.removeFirst();
    }
    if (q.length >= rateLimitPerMinute) {
      throw StateError(
        'Assistant rate limit exceeded ($rateLimitPerMinute requests/minute).',
      );
    }
    q.addLast(now);
  }
}
