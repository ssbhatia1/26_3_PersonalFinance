class CategorizationRule {
  final String id;
  final String ownerId;
  final String keyword;
  final String categoryId;
  final int priority;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  const CategorizationRule({
    required this.id,
    required this.ownerId,
    required this.keyword,
    required this.categoryId,
    required this.priority,
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
  });
}
