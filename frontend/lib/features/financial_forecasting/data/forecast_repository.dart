import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import 'models/forecast.dart';

class ForecastRepository {
  final AppDatabase _dbManager;
  ForecastRepository([AppDatabase? dbManager])
    : _dbManager = dbManager ?? AppDatabase.instance;

  ForecastRepository.custom(AppDatabase dbManager) : _dbManager = dbManager;

  Future<void> save(FinancialForecast forecast) async {
    final db = await _dbManager.database;
    final map = forecast.toMap();
    map['assumptions_json'] = jsonEncode(map['assumptions_json']);
    await db.insert(
      DatabaseTables.financialForecasts,
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<FinancialForecast>> list(String ownerId) async {
    final db = await _dbManager.database;
    final maps = await db.query(
      DatabaseTables.financialForecasts,
      where: 'owner_id = ?',
      whereArgs: [ownerId],
      orderBy: 'created_at DESC',
      limit: 20,
    );
    return maps.map((map) {
      final assumptions = jsonDecode(map['assumptions_json'] as String);
      return FinancialForecast(
        id: map['id'] as String,
        ownerId: map['owner_id'] as String,
        baseCurrency: map['base_currency'] as String,
        horizonMonths: map['horizon_months'] as int,
        projectedIncome: (map['projected_income'] as num).toDouble(),
        projectedExpense: (map['projected_expense'] as num).toDouble(),
        projectedSavings: (map['projected_savings'] as num).toDouble(),
        assumptions: Map<String, dynamic>.from(assumptions as Map),
        createdAt: DateTime.parse(map['created_at'] as String),
      );
    }).toList();
  }
}
