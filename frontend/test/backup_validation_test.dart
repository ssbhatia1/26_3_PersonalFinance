import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/features/backup_restore/data/services/backup_validation_service.dart';

void main() {
  const validator = BackupValidationService();

  String v2Backup({int schemaVersion = 11}) {
    final payload = <String, dynamic>{
      'accounts': [
        {'id': 'account-1'},
      ],
      'transactions': [
        {'id': 'transaction-1', 'source_account_id': 'account-1'},
      ],
      'categories': [],
      'budgets': [],
      'recurringTransactions': [],
      'paymentRecords': [],
      'loans': [],
      'loanRepayments': [],
      'investments': [],
      'financialGoals': [],
      'settings': [],
      'accountAdjustments': [],
      'attachments': [],
    };
    final checksum = sha256
        .convert(utf8.encode(jsonEncode(payload)))
        .toString();
    return jsonEncode({
      'metadata': {
        'appName': 'Personal Finance Ledger',
        'version': 2,
        'format': BackupValidationService.formatName,
        'schemaVersion': schemaVersion,
        'counts': {for (final entry in payload.entries) entry.key: (entry.value as List).length},
        'sha256': checksum,
      },
      ...payload,
    });
  }

  test('accepts intact supported backup and legacy version one format', () {
    expect(
      validator.validate(v2Backup(), supportedSchemaVersion: 11)['accounts'],
      isA<List>(),
    );
    expect(
      validator.validate(
        jsonEncode({
          'metadata': {'version': 1},
          'accounts': [],
        }),
        supportedSchemaVersion: 11,
      )['accounts'],
      isEmpty,
    );
  });

  test(
    'rejects modified payload, unsupported schema and invalid relationships',
    () {
      final corrupted = jsonDecode(v2Backup()) as Map<String, dynamic>;
      corrupted['accounts'] = <Map<String, dynamic>>[];
      expect(
        () => validator.validate(
          jsonEncode(corrupted),
          supportedSchemaVersion: 11,
        ),
        throwsFormatException,
      );
      expect(
        () => validator.validate(
          v2Backup(schemaVersion: 12),
          supportedSchemaVersion: 11,
        ),
        throwsFormatException,
      );

      final payload = <String, dynamic>{
        'accounts': [],
        'categories': [],
        'transactions': [
          {'id': 't', 'source_account_id': 'missing'},
        ],
        'budgets': [],
        'recurringTransactions': [],
        'paymentRecords': [],
        'loans': [],
        'loanRepayments': [],
        'investments': [],
        'financialGoals': [],
        'settings': [],
        'users': [],
        'accountAdjustments': [],
        'attachments': [],
      };
      final checksum = sha256
          .convert(utf8.encode(jsonEncode(payload)))
          .toString();
      final invalidRelation = jsonEncode({
        'metadata': {
          'version': 2,
          'format': BackupValidationService.formatName,
          'schemaVersion': 11,
        'counts': {for (final entry in payload.entries) entry.key: (entry.value as List).length},
          'sha256': checksum,
        },
        ...payload,
      });
      expect(
        () => validator.validate(invalidRelation, supportedSchemaVersion: 11),
        throwsFormatException,
      );
    },
  );

  test('rejects malformed JSON and unsupported formats', () {
    expect(
      () => validator.validate('{', supportedSchemaVersion: 11),
      throwsFormatException,
    );
    expect(
      () => validator.validate(
        jsonEncode({
          'metadata': {'version': 9},
        }),
        supportedSchemaVersion: 11,
      ),
      throwsFormatException,
    );
  });
}
