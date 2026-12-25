import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_migrations.dart';
import 'package:personal_finance/features/backup_restore/data/services/backup_validation_service.dart';
import 'package:personal_finance/features/backup_restore/data/services/encrypted_backup_service.dart';
import 'package:personal_finance/features/settings/data/repositories/settings_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const encryption = EncryptedBackupService.testing(iterations: 1000);
  const validation = BackupValidationService();
  const passphrase = 'correct horse battery staple 2026';

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Map<String, dynamic> payload({
    List<Map<String, dynamic>> attachments = const [],
  }) => {
    'accounts': <Map<String, dynamic>>[],
    'categories': <Map<String, dynamic>>[],
    'transactions': <Map<String, dynamic>>[],
    'budgets': <Map<String, dynamic>>[],
    'recurringTransactions': <Map<String, dynamic>>[],
    'paymentRecords': <Map<String, dynamic>>[],
    'loans': <Map<String, dynamic>>[],
    'loanRepayments': <Map<String, dynamic>>[],
    'investments': <Map<String, dynamic>>[],
    'financialGoals': <Map<String, dynamic>>[],
    'settings': <Map<String, dynamic>>[],
    'accountAdjustments': <Map<String, dynamic>>[],
    'attachments': attachments,
    'users': <Map<String, dynamic>>[],
  };

  String makeV2(Map<String, dynamic> backupPayload) {
    final counts = {
      for (final entry in backupPayload.entries)
        if (entry.value is List) entry.key: (entry.value as List).length,
    };
    final checksum = sha256
        .convert(utf8.encode(jsonEncode(backupPayload)))
        .toString();
    return jsonEncode({
      'metadata': {
        'appName': 'Personal Finance Ledger',
        'version': BackupValidationService.currentFormatVersion,
        'format': BackupValidationService.formatName,
        'schemaVersion': DatabaseMigrations.currentVersion,
        'counts': counts,
        'sha256': checksum,
      },
      ...backupPayload,
    });
  }

  test(
    'round-trips the existing JSON backup without storing its passphrase',
    () async {
      const original = '{"metadata":{"version":2},"accounts":[]}';
      final envelope = await encryption.encrypt(original, passphrase);
      final decoded = jsonDecode(envelope) as Map<String, dynamic>;

      expect(await encryption.decrypt(envelope, passphrase), original);
      expect(decoded['format'], EncryptedBackupService.formatName);
      expect(decoded['version'], EncryptedBackupService.formatVersion);
      expect(decoded['cipher'], 'AES-256-GCM');
      expect(decoded['kdf']['algorithm'], 'PBKDF2-HMAC-SHA256');
      expect(envelope, isNot(contains(passphrase)));
    },
  );

  test(
    'production backup KDF configuration remains fixed at 600000 rounds',
    () {
      expect(EncryptedBackupService.pbkdf2Iterations, 600000);
    },
  );

  test('rejects wrong password and altered ciphertext', () async {
    final envelope = await encryption.encrypt('backup payload', passphrase);
    await expectLater(
      encryption.decrypt(envelope, 'wrong backup password'),
      throwsA(isA<FormatException>()),
    );

    final tampered = jsonDecode(envelope) as Map<String, dynamic>;
    final ciphertext = base64Decode(tampered['ciphertext'] as String);
    ciphertext[0] ^= 1;
    tampered['ciphertext'] = base64Encode(ciphertext);
    await expectLater(
      encryption.decrypt(jsonEncode(tampered), passphrase),
      throwsA(isA<FormatException>()),
    );
  });

  test(
    'authenticates metadata and rejects invalid nonce and format version',
    () async {
      final envelope = await encryption.encrypt('backup payload', passphrase);
      final alteredMetadata = jsonDecode(envelope) as Map<String, dynamic>;
      final kdf = Map<String, dynamic>.from(alteredMetadata['kdf'] as Map);
      kdf['salt'] = base64Encode(List<int>.filled(16, 0));
      alteredMetadata['kdf'] = kdf;
      await expectLater(
        encryption.decrypt(jsonEncode(alteredMetadata), passphrase),
        throwsA(isA<FormatException>()),
      );

      final badNonce = jsonDecode(envelope) as Map<String, dynamic>;
      badNonce['nonce'] = base64Encode(List<int>.filled(11, 1));
      await expectLater(
        encryption.decrypt(jsonEncode(badNonce), passphrase),
        throwsA(isA<FormatException>()),
      );

      final futureVersion = jsonDecode(envelope) as Map<String, dynamic>;
      futureVersion['version'] = EncryptedBackupService.formatVersion + 1;
      await expectLater(
        encryption.decrypt(jsonEncode(futureVersion), passphrase),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test('generates a different GCM nonce for each encryption', () async {
    final first = jsonDecode(await encryption.encrypt('one', passphrase));
    final second = jsonDecode(await encryption.encrypt('two', passphrase));
    expect(first['nonce'], isNot(second['nonce']));
  });

  test(
    'passphrase rotation re-encrypts without changing backup plaintext',
    () async {
      const plaintext = '{"accounts":[]}';
      final first = await encryption.encrypt(plaintext, passphrase);
      final rotated = await encryption.rotatePassphrase(
        first,
        oldPassphrase: passphrase,
        newPassphrase: 'new secure backup phrase 2026',
      );

      expect(
        await encryption.decrypt(rotated, 'new secure backup phrase 2026'),
        plaintext,
      );
      await expectLater(
        encryption.decrypt(rotated, passphrase),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test(
    'authenticates first, then rejects a decrypted corrupt JSON backup',
    () async {
      final envelope = await encryption.encrypt('{not-json', passphrase);
      final plaintext = await encryption.decrypt(envelope, passphrase);
      expect(
        () => validation.validate(
          plaintext,
          supportedSchemaVersion: DatabaseMigrations.currentVersion,
        ),
        throwsFormatException,
      );
    },
  );

  test('validates attachment checksums before restore', () {
    final backupPayload = payload(
      attachments: [
        {
          'id': 'attachment-1',
          'backupContentBase64': base64Encode([1, 2, 3]),
          'backupContentSha256': sha256.convert([1, 2, 4]).toString(),
        },
      ],
    );
    expect(
      () => validation.validate(
        makeV2(backupPayload),
        supportedSchemaVersion: DatabaseMigrations.currentVersion,
      ),
      throwsFormatException,
    );
  });

  test('rejects account and budget owners absent from the backup user set', () {
    final backupPayload = payload()
      ..['accounts'] = [
        {'id': 'account-1', 'user_id': 'unknown-user'},
      ]
      ..['budgets'] = [
        {
          'id': 'budget-1',
          'owner_id': 'unknown-user',
          'amount_limit': 10,
          'start_date': '2026-01-01',
          'end_date': '2026-01-31',
        },
      ];
    expect(
      () => validation.validate(
        makeV2(backupPayload),
        supportedSchemaVersion: DatabaseMigrations.currentVersion,
      ),
      throwsFormatException,
    );
  });

  test('keeps legacy unversioned and version-one JSON backups importable', () {
    expect(
      validation.validate(
        jsonEncode({'accounts': []}),
        supportedSchemaVersion: DatabaseMigrations.currentVersion,
      )['accounts'],
      isEmpty,
    );
    expect(
      validation.validate(
        jsonEncode({
          'metadata': {'version': 1},
          'accounts': [],
        }),
        supportedSchemaVersion: DatabaseMigrations.currentVersion,
      )['accounts'],
      isEmpty,
    );
  });

  test(
    'failed database restore rolls back earlier settings and category updates',
    () async {
      final manager = AppDatabase.inMemory();
      final db = await manager.database;
      addTearDown(manager.close);
      await db.insert('settings', {'key': 'keep', 'value': 'before'});
      await db.insert('categories', {
        'id': 'category-1',
        'name': 'Original',
        'type': 'expense',
        'icon': 'receipt',
        'color': '#000000',
      });

      final backupPayload = payload()
        ..['settings'] = [
          {'key': 'keep', 'value': 'from-backup'},
        ]
        ..['categories'] = [
          {
            'id': 'category-1',
            'name': 'Overwritten',
            'type': 'expense',
            'icon': 'receipt',
            'color': '#ffffff',
          },
        ]
        ..['accounts'] = [
          {'id': 'invalid-account', 'name': null, 'type': 'bank'},
        ];

      await expectLater(
        SettingsRepository(manager).importBackupJson(makeV2(backupPayload)),
        throwsA(anything),
      );
      expect(
        (await db.query(
          'settings',
          where: 'key = ?',
          whereArgs: ['keep'],
        )).single['value'],
        'before',
      );
      expect(
        (await db.query(
          'categories',
          where: 'id = ?',
          whereArgs: ['category-1'],
        )).single['name'],
        'Original',
      );
    },
  );
}
