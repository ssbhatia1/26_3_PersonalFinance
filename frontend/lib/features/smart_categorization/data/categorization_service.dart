import '../../transactions/data/models/transaction.dart';
import 'categorization_rule.dart';

class CategorizationSuggestion {
  final TransactionModel transaction;
  final String categoryId;
  final double confidence;
  final String reason;

  const CategorizationSuggestion({
    required this.transaction,
    required this.categoryId,
    required this.confidence,
    required this.reason,
  });
}

class CategorizationService {
  static List<CategorizationSuggestion> suggest(
    List<TransactionModel> transactions,
    List<CategorizationRule> rules,
  ) {
    final active = rules.where((rule) => rule.isActive).toList()
      ..sort((a, b) => b.priority.compareTo(a.priority));
    final suggestions = <CategorizationSuggestion>[];
    for (final transaction in transactions) {
      if (!transaction.isExpense || transaction.categoryId != null) continue;
      final text =
          '${transaction.description ?? ''} ${transaction.payeePayer ?? ''}'
              .toLowerCase();
      for (final rule in active) {
        if (text.contains(rule.keyword.trim().toLowerCase())) {
          suggestions.add(
            CategorizationSuggestion(
              transaction: transaction,
              categoryId: rule.categoryId,
              confidence: 0.85,
              reason: 'Matched rule keyword "${rule.keyword}"',
            ),
          );
          break;
        }
      }
    }
    return suggestions;
  }
}
