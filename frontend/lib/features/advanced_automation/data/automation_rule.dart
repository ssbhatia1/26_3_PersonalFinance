class AutomationRule {
  final String id;
  final String ownerId;
  final String name;
  final String triggerType;
  final double threshold;
  final String actionType;
  final bool isActive;
  final DateTime createdAt;

  const AutomationRule({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.triggerType,
    required this.threshold,
    required this.actionType,
    required this.isActive,
    required this.createdAt,
  });
}
