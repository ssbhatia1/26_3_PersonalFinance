import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Validates the portable local backup envelope before any database writes occur.
class BackupValidationService {
  const BackupValidationService();
  static const formatName = 'personal-finance-local-backup';
  static const currentFormatVersion = 2;
  static const maxBackupBytes = 512 * 1024 * 1024;

  Map<String, dynamic> validate(
    String content, {
    required int supportedSchemaVersion,
  }) {
    if (utf8.encode(content).length > maxBackupBytes) {
      throw const FormatException('Backup file is too large.');
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(content);
    } on FormatException {
      throw const FormatException('Backup is not valid JSON.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid backup structure.');
    }

    // Accept pre-manifest desktop/mobile JSON backups which predate version metadata.
    if (decoded['metadata'] == null) {
      if (!decoded.keys.any(_knownTableKeys.contains)) {
        throw const FormatException('Invalid backup structure.');
      }
      _validateTables(decoded);
      return decoded;
    }
    if (decoded['metadata'] is! Map) {
      throw const FormatException('Invalid backup structure.');
    }

    final metadata = Map<String, dynamic>.from(decoded['metadata'] as Map);
    final version = metadata['version'];
    if (version == 1) {
      // Existing v1 JSON backups remain importable for compatibility.
      _validateTables(decoded);
      return decoded;
    }
    if (metadata['format'] != formatName || version != currentFormatVersion) {
      throw const FormatException('Unsupported or incompatible backup format.');
    }
    final schemaVersion = metadata['schemaVersion'];
    if (schemaVersion is! int ||
        schemaVersion < 1 ||
        schemaVersion > supportedSchemaVersion) {
      throw const FormatException(
        'Backup database schema is not supported by this application.',
      );
    }
    final checksum = metadata['sha256'];
    if (checksum is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(checksum)) {
      throw const FormatException(
        'Backup integrity metadata is missing or invalid.',
      );
    }

    final payload = Map<String, dynamic>.from(decoded)..remove('metadata');
    _validateTables(payload, strictRelationships: true);
    if (_requiredV2Keys.any((key) => !payload.containsKey(key))) {
      throw const FormatException(
        'Backup is missing one or more required data tables.',
      );
    }
    final counts = metadata['counts'];
    if (counts is! Map) {
      throw const FormatException('Backup row counts are missing.');
    }
    for (final key in _knownTableKeys) {
      final rows = payload[key];
      if (rows != null && counts[key] != (rows as List).length) {
        throw FormatException('Backup row count does not match table "$key".');
      }
    }
    final actual = sha256.convert(utf8.encode(jsonEncode(payload))).toString();
    if (actual != checksum) {
      throw const FormatException('Backup integrity check failed.');
    }
    return decoded;
  }

  static void _validateTables(
    Map<String, dynamic> payload, {
    bool strictRelationships = false,
  }) {
    for (final key in _knownTableKeys) {
      final rows = payload[key];
      if (rows == null) continue;
      if (rows is! List || rows.any((row) => row is! Map)) {
        throw FormatException('Backup table "$key" has invalid data.');
      }
      if (strictRelationships) {
        final primaryKey = key == 'settings' ? 'key' : 'id';
        final ids = <Object?>{};
        for (final row in rows.cast<Map>()) {
          final id = row[primaryKey];
          if (id is! String || id.isEmpty || !ids.add(id)) {
            throw FormatException(
              'Backup table "$key" has a missing or duplicate "$primaryKey".',
            );
          }
        }
      }
    }
    if (payload['attachments'] is List) {
      for (final rawAttachment in (payload['attachments'] as List).cast<Map>()) {
        final encoded = rawAttachment['backupContentBase64'];
        final expectedHash = rawAttachment['backupContentSha256'];
        if (encoded == null && expectedHash == null) continue;
        if (encoded is! String || expectedHash is! String) {
          throw const FormatException(
            'Backup attachment integrity metadata is invalid.',
          );
        }
        final List<int> bytes;
        try {
          bytes = base64Decode(encoded);
        } on FormatException {
          throw const FormatException('Backup attachment data is invalid.');
        }
        if (bytes.length > 10 * 1024 * 1024 ||
            sha256.convert(bytes).toString() != expectedHash) {
          throw const FormatException(
            'Backup attachment failed its integrity check.',
          );
        }
      }
    }
    if (payload['notes'] is List) {
      final userIds = _ids(payload, 'users');
      for (final row in (payload['notes'] as List).cast<Map>()) {
        if (row['owner_id'] is! String ||
            (row['owner_id'] as String).isEmpty ||
            !userIds.contains(row['owner_id']) ||
            row['title'] is! String ||
            row['content'] is! String ||
            (row['title'] as String).trim().isEmpty ||
            (row['title'] as String).length > 160 ||
            (row['content'] as String).length > 100000) {
          throw const FormatException(
            'Backup contains an invalid financial note.',
          );
        }
      }
    }
    if (!strictRelationships) return;
    final accounts = _ids(payload, 'accounts');
    final categories = _ids(payload, 'categories');
    final transactions = _ids(payload, 'transactions');
    final recurring = _ids(payload, 'recurringTransactions');
    final loans = _ids(payload, 'loans');
    final users = _ids(payload, 'users');
    _check(payload, 'accounts', {'user_id': users});
    _check(payload, 'budgets', {'owner_id': users});
    _check(payload, 'transactions', {
      'source_account_id': accounts,
      'destination_account_id': accounts,
      'category_id': categories,
    });
    _check(payload, 'budgets', {
      'account_id': accounts,
      'category_id': categories,
    });
    _check(payload, 'recurringTransactions', {
      'source_account_id': accounts,
      'destination_account_id': accounts,
      'category_id': categories,
    });
    _check(payload, 'paymentRecords', {
      'source_account_id': accounts,
      'destination_account_id': accounts,
      'category_id': categories,
      'schedule_id': recurring,
      'transaction_id': transactions,
    });
    _check(payload, 'loans', {'account_id': accounts});
    _check(payload, 'loanRepayments', {
      'loan_id': loans,
      'account_id': accounts,
      'transaction_id': transactions,
    });
    _check(payload, 'investments', {'account_id': accounts});
    _check(payload, 'financialGoals', {'linked_account_id': accounts});
    _check(payload, 'accountAdjustments', {
      'account_id': accounts,
      'transaction_id': transactions,
    });
    _check(payload, 'attachments', {
      'transaction_id': transactions,
      'account_id': accounts,
    });
  }

  static Set<String> _ids(Map<String, dynamic> payload, String table) =>
      ((payload[table] as List?) ?? const [])
          .map((row) => (row as Map)['id'])
          .whereType<String>()
          .toSet();

  static void _check(
    Map<String, dynamic> payload,
    String table,
    Map<String, Set<String>> references,
  ) {
    for (final row in ((payload[table] as List?) ?? const []).cast<Map>()) {
      for (final entry in references.entries) {
        final id = row[entry.key];
        if (id != null && (id is! String || !entry.value.contains(id))) {
          throw FormatException(
            'Backup $table record references an invalid ${entry.key}.',
          );
        }
      }
    }
  }

  static const _knownTableKeys = <String>{
    'accounts',
    'categories',
    'transactions',
    'budgets',
    'recurringTransactions',
    'paymentRecords',
    'loans',
    'loanRepayments',
    'investments',
    'financialGoals',
    'settings',
    'users',
    'accountAdjustments',
    'attachments',
    'notes',
  };

  static const _requiredV2Keys = <String>{
    'accounts',
    'categories',
    'transactions',
    'budgets',
    'recurringTransactions',
    'paymentRecords',
    'loans',
    'loanRepayments',
    'investments',
    'financialGoals',
    'settings',
    'accountAdjustments',
    'attachments',
  };
}
