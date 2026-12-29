import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_migrations.dart';
import 'package:personal_finance/core/database/database_tables.dart';
import 'package:personal_finance/features/backup_restore/data/repositories/cloud_backup_repository.dart';
import 'package:personal_finance/features/backup_restore/data/services/encrypted_backup_service.dart';
import 'package:personal_finance/features/backup_restore/presentation/screens/backup_restore_screen.dart';
import 'package:personal_finance/shared/providers/database_provider.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('v19 migration creates cloud_backup_records cleanly with valid FKs', () async {
    final appDb = AppDatabase.inMemory();
    try {
      final db = await appDb.database;
      expect(await db.getVersion(), DatabaseMigrations.currentVersion);
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='cloud_backup_records'",
      );
      expect(tables, hasLength(1));
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      await appDb.close();
    }
  });

  test('EncryptedBackupService v2 envelope encrypts with wrapped DEK, detects tampering, and rotates passphrases', () async {
    const service = EncryptedBackupService.testing(iterations: 1000);
    const plaintext = '{"accounts":[{"id":"a1","name":"Vault"}],"transactions":[]}';
    const pass1 = 'strong-passphrase-one!';
    const pass2 = 'strong-passphrase-two!';

    final envelope = await service.encrypt(plaintext, pass1);
    final decoded = jsonDecode(envelope) as Map<String, dynamic>;
    expect(decoded['version'], 2);
    expect(decoded['wrappedDek'], isNotEmpty);
    expect(decoded['dekNonce'], isNotEmpty);
    expect(decoded['dekTag'], isNotEmpty);
    expect(envelope, isNot(contains('Vault')));

    expect(await service.decrypt(envelope, pass1), plaintext);

    // Wrong passphrase fails
    await expectLater(
      service.decrypt(envelope, 'wrong-passphrase-here'),
      throwsFormatException,
    );

    // Tampered wrappedDek fails authentication
    final tampered = Map<String, dynamic>.from(decoded);
    final oldDek = base64Decode(tampered['wrappedDek'] as String);
    oldDek[0] ^= 0xFF;
    tampered['wrappedDek'] = base64Encode(oldDek);
    await expectLater(
      service.decrypt(jsonEncode(tampered), pass1),
      throwsFormatException,
    );

    // Rotate passphrase produces fresh v2 envelope
    final rotated = await service.rotatePassphrase(
      envelope,
      oldPassphrase: pass1,
      newPassphrase: pass2,
    );
    expect(await service.decrypt(rotated, pass2), plaintext);
    await expectLater(service.decrypt(rotated, pass1), throwsFormatException);
  });

  test('CloudBackupRepository marks unconfigured cloud blocked and preserves data on failed restore', () async {
    final appDb = AppDatabase.inMemory();
    try {
      final db = await appDb.database;
      const now = '2026-12-28T00:00:00.000Z';
      await db.insert(DatabaseTables.users, {
        'id': 'u1',
        'username': 'cb_u1',
        'full_name': 'Cloud Owner',
        'email': 'u1@cloud.test',
        'password_hash': 'h1',
        'salt': 's1',
        'created_at': now,
        'updated_at': now,
      });
      await db.insert(DatabaseTables.accounts, {
        'id': 'acc_keep',
        'user_id': 'u1',
        'account_token': 'tok_keep',
        'name': 'Existing Account',
        'type': 'bank',
        'currency': 'INR',
        'opening_balance': 2500.0,
        'current_balance': 2500.0,
        'status': 'active',
        'is_deleted': 0,
      });

      final repo = CloudBackupRepository(
        dbManager: appDb,
        encryptionService: const EncryptedBackupService.testing(iterations: 1000),
      );

      final result = await repo.createAndUploadEncryptedBackup(
        ownerId: 'u1',
        passphrase: 'backup-passphrase-1234',
        idempotencyKey: 'idem-1',
      );
      expect(result.record.uploadStatus, 'blocked');
      expect(result.record.formatVersion, 2);

      // Failed restore (wrong passphrase) must leave existing account intact
      await expectLater(
        repo.safeRestoreEncryptedEnvelope(
          ownerId: 'u1',
          encryptedEnvelope: result.encryptedEnvelope,
          passphrase: 'wrong-passphrase-9999',
        ),
        throwsFormatException,
      );
      final accounts = await db.query(
        DatabaseTables.accounts,
        where: 'id = ?',
        whereArgs: ['acc_keep'],
      );
      expect(accounts, hasLength(1));
      expect(accounts.single['name'], 'Existing Account');
    } finally {
      await appDb.close();
    }
  });

  testWidgets('BackupRestoreScreen renders honest blocked cloud upload banner', (tester) async {
    final appDb = AppDatabase.inMemory();
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(appDb)],
          child: const MaterialApp(home: BackupRestoreScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Backup & Restore'), findsOneWidget);
      expect(find.textContaining('BLOCKED'), findsOneWidget);
    } finally {
      await appDb.close();
    }
  });
}
