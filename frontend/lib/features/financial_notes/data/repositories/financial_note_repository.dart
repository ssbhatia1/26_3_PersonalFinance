import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../models/financial_note.dart';

class FinancialNoteRepository {
  final AppDatabase _dbManager;
  final Uuid _uuid;

  FinancialNoteRepository([AppDatabase? dbManager, Uuid? uuid])
    : _dbManager = dbManager ?? AppDatabase.instance,
      _uuid = uuid ?? const Uuid();

  Future<List<FinancialNote>> getNotes(
    String ownerId, {
    String query = '',
  }) async {
    _validateOwnerId(ownerId);
    final db = await _dbManager.database;
    final normalizedQuery = query.trim();
    final whereArgs = <Object?>[ownerId];
    var where = 'owner_id = ?';
    if (normalizedQuery.isNotEmpty) {
      final escapedQuery = normalizedQuery
          .replaceAll('!', '!!')
          .replaceAll('%', '!%')
          .replaceAll('_', '!_');
      final pattern = '%$escapedQuery%';
      where +=
          " AND (title LIKE ? ESCAPE '!' COLLATE NOCASE OR content LIKE ? ESCAPE '!' COLLATE NOCASE)";
      whereArgs
        ..add(pattern)
        ..add(pattern);
    }

    final rows = await db.query(
      DatabaseTables.financialNotes,
      where: where,
      whereArgs: whereArgs,
      orderBy: 'updated_at DESC, id',
    );
    return rows.map(FinancialNote.fromMap).toList();
  }

  Future<FinancialNote> createNote(FinancialNote note) async {
    _validateNote(note);
    final normalized = note.copyWith(title: note.title.trim());
    final db = await _dbManager.database;
    await db.insert(
      DatabaseTables.financialNotes,
      normalized.toMap(),
      conflictAlgorithm: ConflictAlgorithm.fail,
    );
    return normalized;
  }

  Future<FinancialNote> updateNote(FinancialNote note) async {
    _validateNote(note);
    final normalized = note.copyWith(
      title: note.title.trim(),
      updatedAt: DateTime.now(),
    );
    final db = await _dbManager.database;
    final updated = await db.update(
      DatabaseTables.financialNotes,
      {
        'title': normalized.title,
        'content': normalized.content,
        'updated_at': normalized.updatedAt.toIso8601String(),
      },
      where: 'id = ? AND owner_id = ?',
      whereArgs: [note.id, note.ownerId],
    );
    if (updated != 1) {
      throw StateError('Financial note not found for this user.');
    }
    return normalized;
  }

  Future<void> deleteNote(String id, String ownerId) async {
    _validateOwnerId(ownerId);
    final db = await _dbManager.database;
    final deleted = await db.delete(
      DatabaseTables.financialNotes,
      where: 'id = ? AND owner_id = ?',
      whereArgs: [id, ownerId],
    );
    if (deleted != 1) {
      throw StateError('Financial note not found for this user.');
    }
  }

  void _validateNote(FinancialNote note) {
    _validateOwnerId(note.ownerId);
    if (note.title.trim().isEmpty || note.title.trim().length > 160) {
      throw ArgumentError('Note title must contain 1 to 160 characters.');
    }
    if (note.content.length > 100000) {
      throw ArgumentError('Note content cannot exceed 100000 characters.');
    }
  }

  void _validateOwnerId(String ownerId) {
    if (ownerId.trim().isEmpty) {
      throw ArgumentError(
        'A signed-in owner is required to access financial notes.',
      );
    }
  }

  FinancialNote newNote({
    required String ownerId,
    required String title,
    required String content,
  }) {
    final now = DateTime.now();
    return FinancialNote(
      id: _uuid.v4(),
      ownerId: ownerId,
      title: title,
      content: content,
      createdAt: now,
      updatedAt: now,
    );
  }
}
