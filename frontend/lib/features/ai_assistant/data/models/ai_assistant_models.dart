import 'dart:convert';

class AiConversation {
  final String id;
  final String ownerId;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;

  const AiConversation({
    required this.id,
    required this.ownerId,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
  });

  factory AiConversation.fromMap(Map<String, dynamic> map) => AiConversation(
    id: map['id'] as String,
    ownerId: map['owner_id'] as String,
    title: map['title'] as String,
    createdAt: DateTime.parse(map['created_at'] as String),
    updatedAt: DateTime.parse(map['updated_at'] as String),
  );

  factory AiConversation.fromBackendJson(
    Map<String, dynamic> json,
    String ownerId,
  ) => AiConversation(
    id: json['id'] as String,
    ownerId: ownerId,
    title: (json['title'] as String?) ?? 'Conversation',
    createdAt: DateTime.parse(json['createdAt'] as String),
    updatedAt: DateTime.parse(json['updatedAt'] as String),
  );
}

class AiProviderStatus {
  final String providerName;
  final bool configured;
  final String status;
  final String modelName;
  final int rateLimitPerMinute;
  final String notice;
  final bool isLinked;
  final bool isOffline;

  const AiProviderStatus({
    required this.providerName,
    required this.configured,
    required this.status,
    this.modelName = '',
    this.rateLimitPerMinute = 20,
    required this.notice,
    this.isLinked = false,
    this.isOffline = false,
  });

  factory AiProviderStatus.fromBackendJson(Map<String, dynamic> json) =>
      AiProviderStatus(
        providerName: (json['providerName'] as String?) ?? 'unconfigured',
        configured: (json['configured'] as bool?) ?? false,
        status: (json['status'] as String?) ?? 'AI_PROVIDER_UNCONFIGURED',
        modelName: (json['modelName'] as String?) ?? '',
        rateLimitPerMinute: (json['rateLimitPerMinute'] as num?)?.toInt() ?? 20,
        notice: (json['notice'] as String?) ?? '',
        isLinked: true,
        isOffline: false,
      );
}

class AiFinancialInsights {
  final String periodStart;
  final String periodEnd;
  final String? currencyFilter;
  final String providerName;
  final String providerStatus;
  final String summaryText;
  final List<String> disclaimers;
  final DateTime generatedAtUtc;

  const AiFinancialInsights({
    required this.periodStart,
    required this.periodEnd,
    this.currencyFilter,
    required this.providerName,
    required this.providerStatus,
    required this.summaryText,
    this.disclaimers = const [],
    required this.generatedAtUtc,
  });

  factory AiFinancialInsights.fromBackendJson(Map<String, dynamic> json) =>
      AiFinancialInsights(
        periodStart: (json['periodStart'] as String?) ?? '',
        periodEnd: (json['periodEnd'] as String?) ?? '',
        currencyFilter: json['currencyFilter'] as String?,
        providerName: (json['providerName'] as String?) ?? 'unconfigured',
        providerStatus: (json['providerStatus'] as String?) ?? 'blocked',
        summaryText: (json['summaryText'] as String?) ?? '',
        disclaimers: ((json['disclaimers'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        generatedAtUtc: DateTime.parse(json['generatedAtUtc'] as String),
      );
}

class AiMessage {
  final String id;
  final String conversationId;
  final String ownerId;
  final String role; // 'user' | 'assistant' | 'system'
  final String contentText;
  final String? intent;
  final String? periodStart;
  final String? periodEnd;
  final String? currencyFilter;
  final String providerName;
  final String providerStatus; // 'grounded_local_only' | 'completed' | 'blocked' | 'failed'
  final Map<String, dynamic>? groundedFacts;
  final List<String> disclaimers;
  final int promptTokens;
  final int completionTokens;
  final DateTime createdAt;

  const AiMessage({
    required this.id,
    required this.conversationId,
    required this.ownerId,
    required this.role,
    required this.contentText,
    this.intent,
    this.periodStart,
    this.periodEnd,
    this.currencyFilter,
    required this.providerName,
    required this.providerStatus,
    this.groundedFacts,
    this.disclaimers = const [],
    this.promptTokens = 0,
    this.completionTokens = 0,
    required this.createdAt,
  });

  factory AiMessage.fromMap(Map<String, dynamic> map) {
    Map<String, dynamic>? facts;
    final rawFacts = map['grounded_facts_json'] as String?;
    if (rawFacts != null && rawFacts.isNotEmpty) {
      final decoded = jsonDecode(rawFacts);
      if (decoded is Map<String, dynamic>) facts = decoded;
    }
    final disclaimers = <String>[];
    final rawDisc = map['disclaimers_json'] as String?;
    if (rawDisc != null && rawDisc.isNotEmpty) {
      final decoded = jsonDecode(rawDisc);
      if (decoded is List) {
        disclaimers.addAll(decoded.map((e) => e.toString()));
      }
    }

    return AiMessage(
      id: map['id'] as String,
      conversationId: map['conversation_id'] as String,
      ownerId: map['owner_id'] as String,
      role: map['role'] as String,
      contentText: map['content_text'] as String,
      intent: map['intent'] as String?,
      periodStart: map['period_start'] as String?,
      periodEnd: map['period_end'] as String?,
      currencyFilter: map['currency_filter'] as String?,
      providerName: map['provider_name'] as String,
      providerStatus: map['provider_status'] as String,
      groundedFacts: facts,
      disclaimers: disclaimers,
      promptTokens: (map['prompt_tokens'] as num?)?.toInt() ?? 0,
      completionTokens: (map['completion_tokens'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }

  factory AiMessage.fromBackendJson(
    Map<String, dynamic> json,
    String ownerId,
  ) {
    Map<String, dynamic>? facts;
    final rawFacts = json['groundedFactsJson'] as String?;
    if (rawFacts != null && rawFacts.isNotEmpty) {
      final decoded = jsonDecode(rawFacts);
      if (decoded is Map<String, dynamic>) facts = decoded;
    }
    final disclaimers = <String>[];
    final rawDisc = json['disclaimersJson'] as String?;
    if (rawDisc != null && rawDisc.isNotEmpty) {
      final decoded = jsonDecode(rawDisc);
      if (decoded is List) {
        disclaimers.addAll(decoded.map((e) => e.toString()));
      }
    }
    return AiMessage(
      id: json['id'] as String,
      conversationId: json['conversationId'] as String,
      ownerId: ownerId,
      role: json['role'] as String,
      contentText: json['contentText'] as String,
      intent: json['intent'] as String?,
      periodStart: json['periodStart']?.toString(),
      periodEnd: json['periodEnd']?.toString(),
      currencyFilter: json['currencyFilter'] as String?,
      providerName: (json['providerName'] as String?) ?? 'unconfigured',
      providerStatus: (json['providerStatus'] as String?) ?? 'blocked',
      groundedFacts: facts,
      disclaimers: disclaimers,
      promptTokens: (json['promptTokens'] as num?)?.toInt() ?? 0,
      completionTokens: (json['completionTokens'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.parse(json['createdAt'] as String),
    );
  }
}
