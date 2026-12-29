import 'dart:convert';
import 'dart:math' as math;

import 'package:csv/csv.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../accounts/data/models/account_validation.dart';
import '../../../categories/data/models/category.dart';
import '../models/tax_models.dart';

class TaxPlanningRepository {
  final AppDatabase _dbManager;
  final Uuid _uuid;

  TaxPlanningRepository([AppDatabase? dbManager, Uuid? uuid])
    : _dbManager = dbManager ?? AppDatabase.instance,
      _uuid = uuid ?? const Uuid();

  static (DateTime start, DateTime end) financialYearBounds(
    int startYear,
    int startMonth,
  ) {
    if (startMonth < 1 || startMonth > 12) {
      throw ArgumentError('Financial year start month must be 1..12.');
    }
    final start = DateTime(startYear, startMonth, 1);
    final end = DateTime(
      startYear + 1,
      startMonth,
      0,
      23,
      59,
      59,
      999,
    );
    return (start, end);
  }

  Future<List<TaxCategoryTag>> getTags({required String ownerId}) async {
    _validateOwnerId(ownerId);
    final db = await _dbManager.database;
    final rows = await db.query(
      DatabaseTables.taxCategoryTags,
      where: 'owner_id = ?',
      whereArgs: [ownerId],
      orderBy: 'category_id ASC',
    );
    return rows.map(TaxCategoryTag.fromMap).toList();
  }

  Future<TaxCategoryTag> upsertTag({
    required String ownerId,
    required String categoryId,
    required String taxClassification,
    String? sectionLabel,
    String? notes,
  }) async {
    _validateOwnerId(ownerId);
    if (categoryId.trim().isEmpty) {
      throw ArgumentError('Category ID is required.');
    }
    if (!TaxCategoryTag.classifications.contains(taxClassification)) {
      throw ArgumentError('Unsupported tax classification: $taxClassification');
    }
    final trimmedSection = sectionLabel?.trim();
    if (trimmedSection != null && trimmedSection.length > 80) {
      throw ArgumentError('Section label cannot exceed 80 characters.');
    }
    final trimmedNotes = notes?.trim();
    if (trimmedNotes != null && trimmedNotes.length > 500) {
      throw ArgumentError('Notes cannot exceed 500 characters.');
    }

    final db = await _dbManager.database;
    return await db.transaction((txn) async {
      final categoryRows = await txn.query(
        DatabaseTables.categories,
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [categoryId],
        limit: 1,
      );
      if (categoryRows.isEmpty) {
        throw StateError('Category $categoryId does not exist.');
      }

      final existing = await txn.query(
        DatabaseTables.taxCategoryTags,
        columns: ['id'],
        where: 'owner_id = ? AND category_id = ?',
        whereArgs: [ownerId, categoryId],
        limit: 1,
      );
      final now = DateTime.now();
      final tag = TaxCategoryTag(
        id: existing.isNotEmpty
            ? existing.single['id'] as String
            : _uuid.v4(),
        ownerId: ownerId,
        categoryId: categoryId,
        taxClassification: taxClassification,
        sectionLabel: trimmedSection?.isEmpty == true ? null : trimmedSection,
        notes: trimmedNotes?.isEmpty == true ? null : trimmedNotes,
        updatedAt: now,
      );

      if (existing.isEmpty) {
        await txn.insert(
          DatabaseTables.taxCategoryTags,
          tag.toMap(),
          conflictAlgorithm: ConflictAlgorithm.abort,
        );
      } else {
        await txn.update(
          DatabaseTables.taxCategoryTags,
          tag.toMap(),
          where: 'id = ? AND owner_id = ?',
          whereArgs: [tag.id, ownerId],
        );
      }
      return tag;
    });
  }

  Future<void> deleteTag({
    required String ownerId,
    required String categoryId,
  }) async {
    _validateOwnerId(ownerId);
    final db = await _dbManager.database;
    await db.delete(
      DatabaseTables.taxCategoryTags,
      where: 'owner_id = ? AND category_id = ?',
      whereArgs: [ownerId, categoryId],
    );
  }

  Future<List<CurrencyTaxSummary>> generateFinancialYearSummary({
    required String ownerId,
    required int financialYearStartYear,
    required int financialYearStartMonth,
    double? assumedEffectiveRatePercent,
  }) async {
    _validateOwnerId(ownerId);
    if (assumedEffectiveRatePercent != null &&
        (!assumedEffectiveRatePercent.isFinite ||
            assumedEffectiveRatePercent < 0 ||
            assumedEffectiveRatePercent > 100)) {
      throw ArgumentError('Assumed tax rate must be between 0% and 100%.');
    }

    final (start, end) = financialYearBounds(
      financialYearStartYear,
      financialYearStartMonth,
    );
    final db = await _dbManager.database;

    final categoryRows = await db.query(DatabaseTables.categories);
    final categoriesById = {
      for (final row in categoryRows)
        row['id'] as String: Category.fromMap(row),
    };
    final tags = await getTags(ownerId: ownerId);
    final tagsByCategoryId = {for (final tag in tags) tag.categoryId: tag};

    final ownerClause = ownerId == 'usr_demo_primary'
        ? '(a.user_id = ? OR a.user_id IS NULL)'
        : 'a.user_id = ?';

    final txRows = await db.rawQuery(
      '''
      SELECT
        t.*,
        a.currency AS account_currency
      FROM ${DatabaseTables.transactions} t
      INNER JOIN ${DatabaseTables.accounts} a
        ON t.source_account_id = a.id
      WHERE t.is_deleted = 0
        AND a.is_deleted = 0
        AND $ownerClause
        AND t.date >= ?
        AND t.date <= ?
      ORDER BY t.date ASC, t.id ASC
      ''',
      [ownerId, start.toIso8601String(), end.toIso8601String()],
    );

    if (txRows.isEmpty) {
      return const [];
    }

    final byCurrency = <String, List<Map<String, Object?>>>{};
    for (final row in txRows) {
      final currency = ((row['account_currency'] as String?) ?? 'INR')
          .toUpperCase();
      byCurrency.putIfAbsent(currency, () => []).add(row);
    }

    final summaries = <CurrencyTaxSummary>[];
    final sortedCurrencies = byCurrency.keys.toList()..sort();

    for (final currency in sortedCurrencies) {
      var taxableIncomeMinor = 0;
      var exemptIncomeMinor = 0;
      var deductibleExpenseMinor = 0;
      var taxPaidMinor = 0;
      var nonTaxableMinor = 0;
      var unclassifiedIncomeMinor = 0;
      var unclassifiedExpenseMinor = 0;
      var unclassifiedCount = 0;
      var uncategorizedCount = 0;
      var excludedPendingCount = 0;

      final breakdownAccum = <String, _BreakdownAccum>{};

      for (final row in byCurrency[currency]!) {
        final type = (row['type'] as String? ?? '').toLowerCase();
        final status = (row['status'] as String? ?? 'completed').toLowerCase();
        if (type == 'transfer') {
          continue; // Internal transfers are neither income nor deductible expense.
        }
        if (status != 'completed') {
          excludedPendingCount++;
          continue;
        }

        final amount = (row['amount'] as num?)?.toDouble() ?? 0.0;
        if (!amount.isFinite || amount <= 0) continue;
        final minor = AccountValidation.toMinorUnits(amount, currency);

        final categoryId = row['category_id'] as String?;
        final category = categoryId == null ? null : categoriesById[categoryId];
        final tag = categoryId == null ? null : tagsByCategoryId[categoryId];

        if (categoryId == null || category == null) {
          uncategorizedCount++;
        }

        final isCredit = type == 'income' || type == 'refund';
        final classification = tag?.taxClassification;

        if (classification == null) {
          unclassifiedCount++;
          if (isCredit) {
            unclassifiedIncomeMinor += minor;
          } else {
            unclassifiedExpenseMinor += minor;
          }
        } else {
          switch (classification) {
            case 'taxable_income':
              taxableIncomeMinor += minor;
              break;
            case 'exempt_income':
              exemptIncomeMinor += minor;
              break;
            case 'deductible_expense':
              deductibleExpenseMinor += minor;
              break;
            case 'tax_paid':
              taxPaidMinor += minor;
              break;
            case 'non_taxable':
              nonTaxableMinor += minor;
              break;
          }
        }

        final groupKey =
            '${categoryId ?? '__uncategorized__'}:$type:${classification ?? ''}';
        final acc = breakdownAccum.putIfAbsent(
          groupKey,
          () => _BreakdownAccum(
            categoryId: categoryId ?? '__uncategorized__',
            categoryName: category?.name ?? 'Uncategorized',
            transactionType: type,
            classification: classification,
            sectionLabel: tag?.sectionLabel,
          ),
        );
        acc.amountMinor += minor;
        acc.count += 1;
      }

      final taxableBaseMinor = math.max(
        0,
        taxableIncomeMinor - deductibleExpenseMinor,
      );
      double? estGrossTax;
      double? estRemaining;
      if (assumedEffectiveRatePercent != null) {
        final grossMinor =
            (taxableBaseMinor * (assumedEffectiveRatePercent / 100.0)).round();
        estGrossTax = AccountValidation.fromMinorUnits(grossMinor, currency);
        estRemaining = AccountValidation.fromMinorUnits(
          grossMinor - taxPaidMinor,
          currency,
        );
      }

      final warnings = <String>[
        'Tax figures are based strictly on tagged local transactions. No legal/jurisdiction tax slabs are assumed.',
      ];
      if (uncategorizedCount > 0) {
        warnings.add(
          '$uncategorizedCount completed transaction(s) have no category assigned.',
        );
      }
      if (unclassifiedCount > 0) {
        warnings.add(
          '$unclassifiedCount completed transaction(s) lack a tax classification tag and are excluded from taxable/deductible totals.',
        );
      }
      if (excludedPendingCount > 0) {
        warnings.add(
          '$excludedPendingCount non-completed (pending/cancelled/reversed) transaction(s) were excluded from actuals.',
        );
      }

      final breakdowns = breakdownAccum.values
          .map(
            (b) => TaxCategoryBreakdown(
              categoryId: b.categoryId,
              categoryName: b.categoryName,
              transactionType: b.transactionType,
              classification: b.classification,
              sectionLabel: b.sectionLabel,
              actualAmount: AccountValidation.fromMinorUnits(
                b.amountMinor,
                currency,
              ),
              transactionCount: b.count,
            ),
          )
          .toList()
        ..sort((a, b) => b.actualAmount.compareTo(a.actualAmount));

      summaries.add(
        CurrencyTaxSummary(
          currencyCode: currency,
          financialYearStartYear: financialYearStartYear,
          financialYearStartMonth: financialYearStartMonth,
          periodStart: start,
          periodEnd: end,
          taxableIncomeActual: AccountValidation.fromMinorUnits(
            taxableIncomeMinor,
            currency,
          ),
          exemptIncomeActual: AccountValidation.fromMinorUnits(
            exemptIncomeMinor,
            currency,
          ),
          deductibleExpenseActual: AccountValidation.fromMinorUnits(
            deductibleExpenseMinor,
            currency,
          ),
          taxPaidActual: AccountValidation.fromMinorUnits(
            taxPaidMinor,
            currency,
          ),
          nonTaxableActual: AccountValidation.fromMinorUnits(
            nonTaxableMinor,
            currency,
          ),
          unclassifiedIncomeActual: AccountValidation.fromMinorUnits(
            unclassifiedIncomeMinor,
            currency,
          ),
          unclassifiedExpenseActual: AccountValidation.fromMinorUnits(
            unclassifiedExpenseMinor,
            currency,
          ),
          unclassifiedTransactionCount: unclassifiedCount,
          uncategorizedTransactionCount: uncategorizedCount,
          excludedPendingCount: excludedPendingCount,
          estimatedTaxableBase: AccountValidation.fromMinorUnits(
            taxableBaseMinor,
            currency,
          ),
          assumedEffectiveRatePercent: assumedEffectiveRatePercent,
          estimatedGrossTax: estGrossTax,
          estimatedRemainingOrRefund: estRemaining,
          categoryBreakdowns: breakdowns,
          warnings: warnings,
        ),
      );
    }

    return summaries;
  }

  String exportSummaryCsv(List<CurrencyTaxSummary> summaries) {
    final rows = <List<dynamic>>[
      [
        'Currency',
        'FY Start',
        'FY End',
        'Section',
        'Category / Metric',
        'Classification / Basis',
        'Section Label',
        'Amount',
        'Transaction Count',
      ],
    ];
    for (final s in summaries) {
      final startIso = s.periodStart.toIso8601String().substring(0, 10);
      final endIso = s.periodEnd.toIso8601String().substring(0, 10);
      rows.addAll([
        [s.currencyCode, startIso, endIso, 'ACTUAL', 'Taxable Income', 'taxable_income', '', s.taxableIncomeActual, ''],
        [s.currencyCode, startIso, endIso, 'ACTUAL', 'Exempt Income', 'exempt_income', '', s.exemptIncomeActual, ''],
        [s.currencyCode, startIso, endIso, 'ACTUAL', 'Deductible Expense', 'deductible_expense', '', s.deductibleExpenseActual, ''],
        [s.currencyCode, startIso, endIso, 'ACTUAL', 'Tax Already Paid', 'tax_paid', '', s.taxPaidActual, ''],
        [s.currencyCode, startIso, endIso, 'ACTUAL', 'Unclassified Income', 'unclassified', '', s.unclassifiedIncomeActual, s.unclassifiedTransactionCount],
        [s.currencyCode, startIso, endIso, 'ACTUAL', 'Unclassified Expense', 'unclassified', '', s.unclassifiedExpenseActual, s.unclassifiedTransactionCount],
        [s.currencyCode, startIso, endIso, 'ESTIMATE (NOT LEGAL TAX ADVICE)', 'Estimated Taxable Base', 'max(0, taxable - deductible)', '', s.estimatedTaxableBase, ''],
        if (s.estimatedGrossTax != null)
          [s.currencyCode, startIso, endIso, 'ESTIMATE (ASSUMED RATE ${s.assumedEffectiveRatePercent}%)', 'Estimated Gross Tax', 'illustrative_effective_rate', '', s.estimatedGrossTax, ''],
        if (s.estimatedRemainingOrRefund != null)
          [s.currencyCode, startIso, endIso, 'ESTIMATE', 'Estimated Remaining Payable / (-) Refund', 'estimated_gross_minus_paid', '', s.estimatedRemainingOrRefund, ''],
      ]);
      for (final b in s.categoryBreakdowns) {
        rows.add([
          s.currencyCode,
          startIso,
          endIso,
          'CATEGORY_BREAKDOWN',
          b.categoryName,
          b.classification ?? 'unclassified',
          b.sectionLabel ?? '',
          b.actualAmount,
          b.transactionCount,
        ]);
      }
    }
    return csv.encode(rows);
  }

  String exportSummaryJson(List<CurrencyTaxSummary> summaries) {
    return const JsonEncoder.withIndent('  ').convert({
      'disclaimer':
          'Informational summary generated from local records. Estimated values require verified jurisdiction tax rules before filing.',
      'currencies': summaries
          .map(
            (s) => {
              'currencyCode': s.currencyCode,
              'financialYearStart': s.periodStart.toIso8601String().substring(0, 10),
              'financialYearEnd': s.periodEnd.toIso8601String().substring(0, 10),
              'actualRecorded': {
                'taxableIncome': s.taxableIncomeActual,
                'exemptIncome': s.exemptIncomeActual,
                'deductibleExpenses': s.deductibleExpenseActual,
                'taxPaid': s.taxPaidActual,
                'nonTaxable': s.nonTaxableActual,
                'unclassifiedIncome': s.unclassifiedIncomeActual,
                'unclassifiedExpenses': s.unclassifiedExpenseActual,
                'unclassifiedTransactionCount': s.unclassifiedTransactionCount,
                'uncategorizedTransactionCount': s.uncategorizedTransactionCount,
                'excludedPendingCount': s.excludedPendingCount,
              },
              'estimatedIllustrative': {
                'estimatedTaxableBase': s.estimatedTaxableBase,
                'assumedEffectiveRatePercent': s.assumedEffectiveRatePercent,
                'estimatedGrossTax': s.estimatedGrossTax,
                'estimatedRemainingOrRefund': s.estimatedRemainingOrRefund,
              },
              'warnings': s.warnings,
              'categories': s.categoryBreakdowns
                  .map(
                    (c) => {
                      'categoryId': c.categoryId,
                      'categoryName': c.categoryName,
                      'transactionType': c.transactionType,
                      'classification': c.classification ?? 'unclassified',
                      'sectionLabel': c.sectionLabel,
                      'actualAmount': c.actualAmount,
                      'transactionCount': c.transactionCount,
                    },
                  )
                  .toList(),
            },
          )
          .toList(),
    });
  }

  void _validateOwnerId(String ownerId) {
    if (ownerId.trim().isEmpty) {
      throw ArgumentError('A signed-in user is required for tax planning.');
    }
  }
}

class _BreakdownAccum {
  final String categoryId;
  final String categoryName;
  final String transactionType;
  final String? classification;
  final String? sectionLabel;
  int amountMinor = 0;
  int count = 0;

  _BreakdownAccum({
    required this.categoryId,
    required this.categoryName,
    required this.transactionType,
    required this.classification,
    required this.sectionLabel,
  });
}
