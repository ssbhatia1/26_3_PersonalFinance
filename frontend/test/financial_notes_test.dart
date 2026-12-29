import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/core/database/database_migrations.dart';
import 'package:personal_finance/features/backup_restore/data/services/backup_validation_service.dart';
import 'package:personal_finance/features/financial_notes/data/models/financial_note.dart';
import 'package:personal_finance/features/financial_notes/data/repositories/financial_note_repository.dart';
import 'package:personal_finance/features/settings/data/repositories/settings_repository.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase dbManager;
  late Database db;
  late FinancialNoteRepository notes;
  late SettingsRepository settings;
  late String ownerId;
  const otherOwnerId = 'notes_other_owner';

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    dbManager = AppDatabase.inMemory();
    db = await dbManager.database;
    ownerId =
        (await db.query('users', columns: ['id'], limit: 1)).single['id']!
            as String;
    await db.insert('users', {
      'id': otherOwnerId,
      'email': 'notes-other@example.test',
      'username': 'notes_other',
      'full_name': 'Notes Other',
      'password_hash': 'hash',
      'salt': 'salt',
      'created_at': DateTime.utc(2026).toIso8601String(),
      'updated_at': DateTime.utc(2026).toIso8601String(),
    });
    notes = FinancialNoteRepository(dbManager);
    settings = SettingsRepository(dbManager);
  });

  tearDown(() async {
    await dbManager.close();
  });

  test('notes support owner-scoped CRUD and literal search', () async {
    final note = notes.newNote(
      ownerId: ownerId,
      title: '  Tax receipts  ',
      content: 'Save the receipt for 2026.',
    );
    final saved = await notes.createNote(note);

    expect(saved.title, 'Tax receipts');
    expect(
      (await notes.getNotes(ownerId, query: 'RECEIPTS')).single.id,
      saved.id,
    );
    expect(await notes.getNotes(otherOwnerId, query: 'receipts'), isEmpty);
    expect(await notes.getNotes(ownerId, query: '%'), isEmpty);

    final updated = await notes.updateNote(
      saved.copyWith(title: 'Tax documents', content: 'Quarterly records.'),
    );
    expect(updated.updatedAt.isAfter(saved.updatedAt), isTrue);
    expect(await notes.getNotes(ownerId, query: 'documents'), hasLength(1));

    await expectLater(
      notes.updateNote(
        FinancialNote(
          id: saved.id,
          ownerId: otherOwnerId,
          title: saved.title,
          content: saved.content,
          createdAt: saved.createdAt,
          updatedAt: saved.updatedAt,
        ),
      ),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      notes.deleteNote(saved.id, otherOwnerId),
      throwsA(isA<StateError>()),
    );
    await notes.deleteNote(saved.id, ownerId);
    expect(await notes.getNotes(ownerId), isEmpty);
  });

  test(
    'full backup validates and restores only the active user notes',
    () async {
      await notes.createNote(
        notes.newNote(
          ownerId: ownerId,
          title: 'Private',
          content: 'Current user note',
        ),
      );
      await notes.createNote(
        notes.newNote(
          ownerId: otherOwnerId,
          title: 'Other private note',
          content: 'Must not be exported',
        ),
      );

      final content = await settings.exportFullBackupJson(
        notesOwnerId: ownerId,
      );
      final payload = const BackupValidationService().validate(
        content,
        supportedSchemaVersion: DatabaseMigrations.currentVersion,
      );
      final exportedUsers = (payload['users'] as List).cast<Map>();
      expect(exportedUsers, isNotEmpty);
      expect(
        exportedUsers.every((user) => user.keys.every((key) => key == 'id')),
        isTrue,
      );
      expect(exportedUsers.map((user) => user['id']), contains(ownerId));
      final exported = (payload['notes'] as List).cast<Map>();
      expect(exported, hasLength(1));
      expect(exported.single['owner_id'], ownerId);
      expect(exported.single['title'], 'Private');

      await settings.importBackupJson(content, currentOwnerId: ownerId);
      expect(await notes.getNotes(ownerId), hasLength(1));
      expect(await notes.getNotes(otherOwnerId), hasLength(1));

      final otherOwnerBackup = await settings.exportFullBackupJson(
        notesOwnerId: otherOwnerId,
      );
      await settings.importBackupJson(
        otherOwnerBackup,
        currentOwnerId: ownerId,
      );
      final restoredToCurrentOwner = await notes.getNotes(ownerId);
      expect(restoredToCurrentOwner, hasLength(2));
      expect(
        restoredToCurrentOwner.map((note) => note.title),
        contains('Other private note'),
      );
      expect(await notes.getNotes(otherOwnerId), hasLength(1));
      await settings.importBackupJson(
        otherOwnerBackup,
        currentOwnerId: ownerId,
      );
      expect(await notes.getNotes(ownerId), hasLength(2));
      expect(await notes.getNotes(otherOwnerId), hasLength(1));
    },
  );

  test('v13 database upgrades add notes without changing user rows', () async {
    final directory = await Directory.systemTemp.createTemp(
      'financial_notes_v13_',
    );
    final path = p.join(directory.path, 'legacy.db');
    var legacyDb = await openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 13,
        onConfigure: (database) async {
          await database.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (database, version) async {
          await database.execute('CREATE TABLE users (id TEXT PRIMARY KEY)');
          await database.insert('users', {'id': 'legacy_owner'});
          await database.execute('''
            CREATE TABLE attachments (
              id TEXT PRIMARY KEY,
              file_name TEXT NOT NULL,
              file_path TEXT NOT NULL,
              file_type TEXT NOT NULL,
              file_size INTEGER NOT NULL DEFAULT 0,
              uploaded_at TEXT NOT NULL
            )
          ''');
          await database.insert('attachments', {
            'id': 'legacy_attachment',
            'file_name': 'receipt.pdf',
            'file_path': 'receipt.pdf',
            'file_type': 'application/pdf',
            'file_size': 24,
            'uploaded_at': DateTime.utc(2026).toIso8601String(),
          });
        },
      ),
    );
    await legacyDb.close();

    legacyDb = await openDatabase(
      path,
      version: DatabaseMigrations.currentVersion,
      onConfigure: (database) async {
        await database.execute('PRAGMA foreign_keys = ON');
      },
      onUpgrade: (database, oldVersion, newVersion) async {
        if (oldVersion < 14 && newVersion >= 14) {
          await DatabaseMigrations.applyV14(database);
        }
        if (oldVersion < 15 && newVersion >= 15) {
          await DatabaseMigrations.applyV15(database);
        }
      },
    );
    try {
      expect((await legacyDb.query('users')).single['id'], 'legacy_owner');
      expect(
        (await legacyDb.rawQuery('PRAGMA user_version')).single['user_version'],
        DatabaseMigrations.currentVersion,
      );
      final attachment = (await legacyDb.query('attachments')).single;
      expect(attachment['id'], 'legacy_attachment');
      expect(attachment['file_data'], isNull);
      expect(await legacyDb.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      await expectLater(
        legacyDb.insert('financial_notes', {
          'id': 'invalid_owner_note',
          'owner_id': 'not_a_user',
          'title': 'Invalid',
          'content': '',
          'created_at': DateTime.utc(2026).toIso8601String(),
          'updated_at': DateTime.utc(2026).toIso8601String(),
        }),
        throwsA(isA<DatabaseException>()),
      );
    } finally {
      await legacyDb.close();
      await directory.delete(recursive: true);
    }
  });

  test('note validation rejects blank titles and oversized content', () async {
    final note = notes.newNote(ownerId: ownerId, title: '   ', content: '');
    expect(notes.createNote(note), throwsArgumentError);
    expect(
      notes.createNote(
        notes.newNote(
          ownerId: ownerId,
          title: 'Large',
          content: List.filled(100001, 'x').join(),
        ),
      ),
      throwsArgumentError,
    );
  });

  test('backup validator rejects notes with missing owner identifiers', () {
    final invalid = {
      'metadata': {
        'version': 2,
        'format': BackupValidationService.formatName,
        'schemaVersion': DatabaseMigrations.currentVersion,
        'counts': {'notes': 1},
        'sha256': List.filled(64, '0').join(),
      },
      'notes': [
        {
          'id': 'note_invalid',
          'owner_id': '',
          'title': 'Note',
          'content': 'Body',
        },
      ],
    };
    expect(
      () => const BackupValidationService().validate(
        jsonEncode(invalid),
        supportedSchemaVersion: DatabaseMigrations.currentVersion,
      ),
      throwsFormatException,
    );
  });

  test('backup validator rejects notes owned by an unknown user', () {
    final invalid = {
      'users': [
        {'id': ownerId},
      ],
      'notes': [
        {
          'id': 'foreign_note',
          'owner_id': otherOwnerId,
          'title': 'Private',
          'content': 'Not owned by a manifested user',
        },
      ],
    };

    expect(
      () => const BackupValidationService().validate(
        jsonEncode(invalid),
        supportedSchemaVersion: DatabaseMigrations.currentVersion,
      ),
      throwsFormatException,
    );
  });

  test('restore never falls back to a different local owner', () async {
    await notes.createNote(
      notes.newNote(
        ownerId: otherOwnerId,
        title: 'Other user',
        content: 'Private',
      ),
    );
    final backup = await settings.exportFullBackupJson(
      notesOwnerId: otherOwnerId,
    );

    await expectLater(
      settings.importBackupJson(backup, currentOwnerId: 'not_a_local_user'),
      throwsFormatException,
    );
    expect(await notes.getNotes(ownerId), isEmpty);
    expect(await notes.getNotes(otherOwnerId), hasLength(1));
  });
}
