import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';

class DebtPlanRepository {
  final AppDatabase _dbManager;
  DebtPlanRepository([AppDatabase? dbManager])
    : _dbManager = dbManager ?? AppDatabase.instance;

  Future<void> save({
    required String ownerId,
    required String strategy,
    required double extraMonthlyPayment,
    required List<Map<String, dynamic>> plan,
  }) async {
    final db = await _dbManager.database;
    await db.insert(DatabaseTables.debtPlans, {
      'id': const Uuid().v4(),
      'owner_id': ownerId,
      'strategy': strategy,
      'extra_monthly_payment': extraMonthlyPayment,
      'plan_json': jsonEncode(plan),
      'created_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.fail);
  }
}
