class SupportCategories {
  SupportCategories._();

  static const String bugReport = 'bug_report';
  static const String dataRecovery = 'data_recovery';
  static const String billingInquiry = 'billing_inquiry';
  static const String featureFeedback = 'feature_feedback';
  static const String other = 'other';

  static const List<String> all = [
    bugReport,
    dataRecovery,
    billingInquiry,
    featureFeedback,
    other,
  ];

  static String label(String category) => switch (category) {
    bugReport => 'Bug Report',
    dataRecovery => 'Data Recovery',
    billingInquiry => 'Billing Inquiry',
    featureFeedback => 'Feature Feedback',
    other => 'Other',
    _ => category,
  };
}

class SupportStatuses {
  SupportStatuses._();

  static const String localDraft = 'local_draft';
  static const String readyToExport = 'ready_to_export';
  static const String exportedForSupport = 'exported_for_support';

  static const List<String> all = [
    localDraft,
    readyToExport,
    exportedForSupport,
  ];

  static String label(String status) => switch (status) {
    localDraft => 'Local Draft',
    readyToExport => 'Ready to Export',
    exportedForSupport => 'Exported for Support',
    _ => status,
  };
}

class SupportRequestRecord {
  final String id;
  final String ownerId;
  final String subject;
  final String category;
  final String description;
  final String status;
  final bool includeSanitizedDiagnostics;
  final String? diagnosticSnapshotJson;
  final DateTime createdAt;
  final DateTime updatedAt;

  const SupportRequestRecord({
    required this.id,
    required this.ownerId,
    required this.subject,
    required this.category,
    required this.description,
    required this.status,
    required this.includeSanitizedDiagnostics,
    required this.diagnosticSnapshotJson,
    required this.createdAt,
    required this.updatedAt,
  });

  factory SupportRequestRecord.fromMap(Map<String, dynamic> map) {
    return SupportRequestRecord(
      id: map['id'] as String,
      ownerId: map['owner_id'] as String,
      subject: map['subject'] as String,
      category: map['category'] as String,
      description: map['description'] as String,
      status: map['status'] as String,
      includeSanitizedDiagnostics:
          ((map['include_sanitized_diagnostics'] as num?)?.toInt() ?? 1) == 1,
      diagnosticSnapshotJson: map['diagnostic_snapshot_json'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}

class SanitizedDiagnosticReport {
  final DateTime generatedAtUtc;
  final int schemaVersion;
  final String sqliteIntegrityResult;
  final int foreignKeyViolationCount;
  final int activeAccountCount;
  final int activeTransactionCount;
  final int activeLoanCount;
  final int syncOutboxPendingCount;
  final int syncOutboxBlockedCount;
  final int openConflictCount;
  final Map<String, bool> redactionGuarantees;
  final String notice;

  const SanitizedDiagnosticReport({
    required this.generatedAtUtc,
    required this.schemaVersion,
    required this.sqliteIntegrityResult,
    required this.foreignKeyViolationCount,
    required this.activeAccountCount,
    required this.activeTransactionCount,
    required this.activeLoanCount,
    required this.syncOutboxPendingCount,
    required this.syncOutboxBlockedCount,
    required this.openConflictCount,
    required this.redactionGuarantees,
    required this.notice,
  });

  Map<String, dynamic> toJson() => {
    'generatedAtUtc': generatedAtUtc.toIso8601String(),
    'schemaVersion': schemaVersion,
    'sqliteIntegrityResult': sqliteIntegrityResult,
    'foreignKeyViolationCount': foreignKeyViolationCount,
    'activeAccountCount': activeAccountCount,
    'activeTransactionCount': activeTransactionCount,
    'activeLoanCount': activeLoanCount,
    'syncOutboxPendingCount': syncOutboxPendingCount,
    'syncOutboxBlockedCount': syncOutboxBlockedCount,
    'openConflictCount': openConflictCount,
    'redactionGuarantees': redactionGuarantees,
    'notice': notice,
  };
}
