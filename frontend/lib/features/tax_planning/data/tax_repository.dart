import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';

class TaxRepository {
  final AppDatabase _dbManager;
  TaxRepository([AppDatabase? dbManager])
    : _dbManager = dbManager ?? AppDatabase.instance;

  Future<void> save({
    required String ownerId,
    required String jurisdiction,
    required String taxYear,
    required double taxableIncome,
    required double deductions,
    required double effectiveRate,
    required double estimatedTax,
  }) async {
    final db = await _dbManager.database;
    final now = DateTime.now().toIso8601String();
    await db.insert(DatabaseTables.taxProfiles, {
      'id': const Uuid().v4(),
      'owner_id': ownerId,
      'jurisdiction': jurisdiction,
      'tax_year': taxYear,
      'taxable_income': taxableIncome,
      'deductions': deductions,
      'effective_rate': effectiveRate,
      'estimated_tax': estimatedTax,
      'created_at': now,
      'updated_at': now,
    }, conflictAlgorithm: ConflictAlgorithm.fail);
  }
}
