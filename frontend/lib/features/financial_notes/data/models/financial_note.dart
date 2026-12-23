class FinancialNote {
  final String id;
  final String ownerId;
  final String title;
  final String content;
  final DateTime createdAt;
  final DateTime updatedAt;

  const FinancialNote({
    required this.id,
    required this.ownerId,
    required this.title,
    required this.content,
    required this.createdAt,
    required this.updatedAt,
  });

  FinancialNote copyWith({
    String? title,
    String? content,
    DateTime? updatedAt,
  }) {
    return FinancialNote(
      id: id,
      ownerId: ownerId,
      title: title ?? this.title,
      content: content ?? this.content,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'owner_id': ownerId,
    'title': title,
    'content': content,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory FinancialNote.fromMap(Map<String, Object?> map) => FinancialNote(
    id: map['id'] as String,
    ownerId: map['owner_id'] as String,
    title: map['title'] as String,
    content: map['content'] as String,
    createdAt: DateTime.parse(map['created_at'] as String),
    updatedAt: DateTime.parse(map['updated_at'] as String),
  );
}
