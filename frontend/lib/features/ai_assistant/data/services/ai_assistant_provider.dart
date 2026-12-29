class AiProviderBlockedException implements Exception {
  final String code;
  final String message;

  const AiProviderBlockedException({required this.code, required this.message});

  @override
  String toString() => message;
}

class AiProviderOutput {
  final String providerName;
  final String contentText;
  final int promptTokens;
  final int completionTokens;

  const AiProviderOutput({
    required this.providerName,
    required this.contentText,
    this.promptTokens = 0,
    this.completionTokens = 0,
  });
}

abstract class AiAssistantProvider {
  String get providerName;
  bool get isConfigured;

  Future<AiProviderOutput> synthesize({
    required String systemGuidance,
    required String sanitizedQuestion,
    required String minimizedFactsJson,
  });
}

/// Fail-closed AI provider when no external LLM provider or API key is configured.
/// Never simulates AI prose or fabricates financial values.
class UnconfiguredLocalAiProvider implements AiAssistantProvider {
  const UnconfiguredLocalAiProvider();

  @override
  String get providerName => 'unconfigured';

  @override
  bool get isConfigured => false;

  @override
  Future<AiProviderOutput> synthesize({
    required String systemGuidance,
    required String sanitizedQuestion,
    required String minimizedFactsJson,
  }) async {
    throw const AiProviderBlockedException(
      code: 'AI_PROVIDER_NOT_CONFIGURED',
      message:
          'Live AI generation is BLOCKED: no external AI provider or API key is configured. '
          'Showing deterministic facts computed directly from your local SQLite records.',
    );
  }
}
