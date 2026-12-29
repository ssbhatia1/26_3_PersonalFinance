import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../../core/utils/currency_amount.dart';
import '../models/commitment_analysis.dart';

class CommitmentAnalyzerRepository {
  static const String _dismissedPrefsPrefix = 'commitment_dismissed_';
  static const String _confirmedPrefsPrefix = 'commitment_confirmed_';

  final AppDatabase dbManager;
  final DateTime Function() _nowUtc;

  CommitmentAnalyzerRepository({
    required this.dbManager,
    DateTime Function()? nowProvider,
  }) : _nowUtc = nowProvider ?? (() => DateTime.now().toUtc());

  Future<Set<String>> getDismissedKeys({required String ownerId}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_dismissedPrefsPrefix$ownerId');
    if (raw == null || raw.isEmpty) return <String>{};
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded.map((e) => e.toString()).toSet();
  }

  Future<Set<String>> getConfirmedKeys({required String ownerId}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_confirmedPrefsPrefix$ownerId');
    if (raw == null || raw.isEmpty) return <String>{};
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded.map((e) => e.toString()).toSet();
  }

  Future<void> dismissFalsePositive({
    required String ownerId,
    required String itemKey,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final dismissed = await getDismissedKeys(ownerId: ownerId);
    dismissed.add(itemKey);
    await prefs.setString(
      '$_dismissedPrefsPrefix$ownerId',
      jsonEncode(dismissed.toList()..sort()),
    );
  }

  Future<void> confirmCommitment({
    required String ownerId,
    required String itemKey,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final confirmed = await getConfirmedKeys(ownerId: ownerId);
    confirmed.add(itemKey);
    await prefs.setString(
      '$_confirmedPrefsPrefix$ownerId',
      jsonEncode(confirmed.toList()..sort()),
    );
  }

  Future<void> clearReviewOverrides({required String ownerId}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_dismissedPrefsPrefix$ownerId');
    await prefs.remove('$_confirmedPrefsPrefix$ownerId');
  }

  /// Read-only analysis over recurring_transactions and completed expense transactions.
  /// Never creates or deletes ledger entries.
  Future<CommitmentAnalysis> analyze({required String ownerId}) async {
    final db = await dbManager.database;
    final dismissed = await getDismissedKeys(ownerId: ownerId);
    final confirmed = await getConfirmedKeys(ownerId: ownerId);

    final ownerClause = ownerId == 'usr_demo_primary'
        ? '(sa.user_id = ? OR sa.user_id IS NULL)'
        : 'sa.user_id = ?';

    final scheduleRows = await db.rawQuery('''
      SELECT
        r.id,
        r.title,
        r.type,
        r.amount,
        r.frequency,
        r.interval_count,
        r.next_execution_date,
        r.last_executed_at,
        r.is_active,
        r.is_flexible_amount,
        COALESCE(sa.currency, 'INR') AS currency_code
      FROM ${DatabaseTables.recurringTransactions} r
      INNER JOIN ${DatabaseTables.accounts} sa
        ON r.source_account_id = sa.id AND sa.is_deleted = 0
      WHERE $ownerClause
      ORDER BY r.next_execution_date ASC, r.id ASC
    ''', [ownerId]);

    final txRows = await db.rawQuery('''
      SELECT
        t.id,
        t.amount,
        t.date,
        t.description,
        t.payee_payer,
        COALESCE(sa.currency, 'INR') AS currency_code
      FROM ${DatabaseTables.transactions} t
      INNER JOIN ${DatabaseTables.accounts} sa
        ON t.source_account_id = sa.id AND sa.is_deleted = 0
      WHERE t.is_deleted = 0
        AND t.type = 'expense'
        AND COALESCE(t.status, 'completed') = 'completed'
        AND $ownerClause
      ORDER BY t.date ASC, t.id ASC
    ''', [ownerId]);

    final items = <CommitmentItem>[];
    final coveredScheduleKeys = <String>{};
    final scheduleGroups = <String, List<Map<String, Object?>>>{};

    for (final row in scheduleRows) {
      final type = (row['type'] as String? ?? '').trim().toLowerCase();
      if (type != 'expense') continue;
      final title = (row['title'] as String? ?? '').trim();
      final merchantKey = _normalizeKey(title);
      final currency = (row['currency_code'] as String? ?? 'INR')
          .trim()
          .toUpperCase();
      final pairKey = '$currency::$merchantKey';
      coveredScheduleKeys.add(pairKey);
      scheduleGroups.putIfAbsent(pairKey, () => []).add(row);
    }

    final duplicateGroups = <DuplicateScheduleGroup>[];
    for (final entry in scheduleGroups.entries) {
      final group = entry.value;
      final hasDuplicate = group.length > 1;
      if (hasDuplicate) {
        final parts = entry.key.split('::');
        duplicateGroups.add(
          DuplicateScheduleGroup(
            merchantKey: parts[1],
            currencyCode: parts[0],
            scheduleIds: group.map((r) => r['id'] as String).toList(),
            reason:
                'Multiple recurring schedules share the same normalized title and currency',
          ),
        );
      }

      for (final row in group) {
        final id = row['id'] as String;
        final title = (row['title'] as String? ?? '').trim();
        final merchantKey = _normalizeKey(title);
        if (dismissed.contains(id) || dismissed.contains(merchantKey)) {
          continue;
        }
        final currency = (row['currency_code'] as String? ?? 'INR')
            .trim()
            .toUpperCase();
        final amount = (row['amount'] as num?)?.toDouble() ?? 0.0;
        final amountMinor = CurrencyAmount.toMinorUnits(amount, currency);
        final frequency = (row['frequency'] as String? ?? 'monthly')
            .trim()
            .toLowerCase();
        final intervalCount = (row['interval_count'] as int?) ?? 1;
        final isActive = (row['is_active'] as int? ?? 1) == 1;
        final isFlexible = (row['is_flexible_amount'] as int? ?? 0) == 1;
        final nextDueRaw = row['next_execution_date'] as String?;
        final lastExecRaw = row['last_executed_at'] as String?;

        final monthlyMinor = _normalizeMonthlyMinor(
          amountMinor,
          frequency,
          intervalCount,
        );
        final annualMinor = _normalizeAnnualMinor(
          amountMinor,
          frequency,
          intervalCount,
        );

        String status;
        var uncertain = isFlexible || hasDuplicate;
        String? uncertaintyReason;
        if (!isActive) {
          status = 'paused';
        } else if (hasDuplicate) {
          status = 'duplicate_candidate';
          uncertaintyReason = 'Potential duplicate recurring schedule';
        } else if (isFlexible) {
          status = 'review_needed';
          uncertaintyReason =
              'Flexible amount schedule; projected spend uses current amount';
        } else {
          status = 'active';
        }

        if (confirmed.contains(id) && status == 'review_needed') {
          status = 'confirmed';
          uncertain = false;
        }

        items.add(
          CommitmentItem(
            id: id,
            sourceType: 'recurring_schedule',
            title: title,
            merchantKey: merchantKey,
            currencyCode: currency,
            lastAmount: CurrencyAmount.fromMinorUnits(amountMinor, currency),
            normalizedMonthlyAmount: CurrencyAmount.fromMinorUnits(
              monthlyMinor,
              currency,
            ),
            normalizedAnnualAmount: CurrencyAmount.fromMinorUnits(
              annualMinor,
              currency,
            ),
            frequency: frequency,
            status: status,
            confidence: (hasDuplicate || isFlexible) ? 'medium' : 'high',
            uncertain: uncertain,
            uncertaintyReason: uncertaintyReason,
            occurrenceCount: 1,
            lastOccurredAt: lastExecRaw == null
                ? null
                : DateTime.tryParse(lastExecRaw),
            nextDueDate: nextDueRaw == null
                ? null
                : DateTime.tryParse(nextDueRaw),
          ),
        );
      }
    }

    final txGroups = <String, List<Map<String, Object?>>>{};
    for (final row in txRows) {
      final label = _firstNonBlank(
        row['payee_payer'] as String?,
        row['description'] as String?,
      );
      if (label == null) continue;
      final merchantKey = _normalizeKey(label);
      if (merchantKey.isEmpty) continue;
      final currency = (row['currency_code'] as String? ?? 'INR')
          .trim()
          .toUpperCase();
      final pairKey = '$currency::$merchantKey';
      if (coveredScheduleKeys.contains(pairKey)) continue;
      txGroups.putIfAbsent(pairKey, () => []).add(row);
    }

    for (final entry in txGroups.entries) {
      final group = entry.value;
      if (group.length < 2) continue;

      final parts = entry.key.split('::');
      final currency = parts[0];
      final merchantKey = parts[1];
      final itemId = 'inferred:$currency:$merchantKey';
      if (dismissed.contains(itemId) || dismissed.contains(merchantKey)) {
        continue;
      }

      final latest = group.last;
      final title = _firstNonBlank(
            latest['payee_payer'] as String?,
            latest['description'] as String?,
          ) ??
          merchantKey;
      final lastAmount = (latest['amount'] as num?)?.toDouble() ?? 0.0;
      final lastAmountMinor = CurrencyAmount.toMinorUnits(lastAmount, currency);

      final frequency = _estimateCadence(group);
      final amountChanged = _hasAmountVariation(group, currency);
      final isConfirmed = confirmed.contains(itemId);

      String status;
      if (isConfirmed) {
        status = 'confirmed';
      } else if (amountChanged) {
        status = 'amount_changed';
      } else if (frequency == 'irregular') {
        status = 'review_needed';
      } else {
        status = 'active';
      }

      final uncertain = !isConfirmed && (amountChanged || frequency == 'irregular');
      String? reason;
      if (isConfirmed) {
        reason = 'User confirmed inferred subscription';
      } else if (amountChanged && frequency == 'irregular') {
        reason =
            'Inferred from transactions with varying amounts and irregular intervals';
      } else if (amountChanged) {
        reason =
            'Transaction amount changed across occurrences; estimate uses latest amount';
      } else if (frequency == 'irregular') {
        reason =
            'Intervals between charges are irregular; may be ad-hoc spending';
      } else {
        reason =
            'Inferred from repeated expense history; reviewable before adding schedule';
      }

      final monthlyMinor = _normalizeMonthlyMinor(lastAmountMinor, frequency, 1);
      final annualMinor = _normalizeAnnualMinor(lastAmountMinor, frequency, 1);

      items.add(
        CommitmentItem(
          id: itemId,
          sourceType: 'inferred_merchant',
          title: title,
          merchantKey: merchantKey,
          currencyCode: currency,
          lastAmount: CurrencyAmount.fromMinorUnits(lastAmountMinor, currency),
          normalizedMonthlyAmount: CurrencyAmount.fromMinorUnits(
            monthlyMinor,
            currency,
          ),
          normalizedAnnualAmount: CurrencyAmount.fromMinorUnits(
            annualMinor,
            currency,
          ),
          frequency: frequency,
          status: status,
          confidence: uncertain ? 'low' : 'medium',
          uncertain: !isConfirmed,
          uncertaintyReason: reason,
          occurrenceCount: group.length,
          lastOccurredAt: DateTime.tryParse(latest['date'] as String? ?? ''),
        ),
      );
    }

    final summaryAcc = <String, _SummaryAcc>{};
    for (final item in items) {
      final acc = summaryAcc.putIfAbsent(item.currencyCode, () => _SummaryAcc());
      if (item.status == 'paused') {
        acc.pausedCount++;
        continue;
      }
      if (item.status == 'active' || item.status == 'confirmed') {
        acc.activeCount++;
      } else {
        acc.reviewNeededCount++;
      }
      acc.monthlyMinor += CurrencyAmount.toMinorUnits(
        item.normalizedMonthlyAmount,
        item.currencyCode,
      );
      acc.annualMinor += CurrencyAmount.toMinorUnits(
        item.normalizedAnnualAmount,
        item.currencyCode,
      );
    }

    final currencies = summaryAcc.keys.toList()..sort();
    final summaries = currencies.map((currency) {
      final acc = summaryAcc[currency]!;
      return CurrencyCommitmentSummary(
        currencyCode: currency,
        monthlyCommitmentAmount: CurrencyAmount.fromMinorUnits(
          acc.monthlyMinor,
          currency,
        ),
        annualCommitmentAmount: CurrencyAmount.fromMinorUnits(
          acc.annualMinor,
          currency,
        ),
        activeCount: acc.activeCount,
        pausedCount: acc.pausedCount,
        reviewNeededCount: acc.reviewNeededCount,
      );
    }).toList();

    return CommitmentAnalysis(
      generatedAtUtc: _nowUtc().toUtc(),
      currencySummaries: summaries,
      commitments: items,
      duplicateGroups: duplicateGroups,
      disclaimers: const [
        'Analysis is read-only and never creates or deletes ledger entries automatically.',
        'Totals are grouped per currency and paused schedules are excluded from active commitment spend.',
      ],
    );
  }

  static String _estimateCadence(List<Map<String, Object?>> sortedRows) {
    final gaps = <int>[];
    for (var i = 1; i < sortedRows.length; i++) {
      final prev = DateTime.tryParse(sortedRows[i - 1]['date'] as String? ?? '');
      final curr = DateTime.tryParse(sortedRows[i]['date'] as String? ?? '');
      if (prev == null || curr == null) continue;
      gaps.add(curr.difference(prev).inDays.abs());
    }
    if (gaps.isEmpty) return 'irregular';
    final avgGap = gaps.reduce((a, b) => a + b) / gaps.length;
    if (avgGap >= 5 && avgGap <= 9) return 'weekly';
    if (avgGap >= 26 && avgGap <= 35) return 'monthly';
    if (avgGap >= 80 && avgGap <= 100) return 'quarterly';
    if (avgGap >= 350 && avgGap <= 380) return 'yearly';
    return 'irregular';
  }

  static bool _hasAmountVariation(
    List<Map<String, Object?>> group,
    String currency,
  ) {
    final first = CurrencyAmount.toMinorUnits(
      (group.first['amount'] as num?)?.toDouble() ?? 0.0,
      currency,
    );
    for (var i = 1; i < group.length; i++) {
      final curr = CurrencyAmount.toMinorUnits(
        (group[i]['amount'] as num?)?.toDouble() ?? 0.0,
        currency,
      );
      if (curr != first) return true;
    }
    return false;
  }

  static int _normalizeMonthlyMinor(
    int amountMinor,
    String frequency,
    int intervalCount,
  ) {
    final interval = intervalCount < 1 ? 1 : intervalCount;
    final factor = switch (frequency) {
      'daily' => 30.0 / interval,
      'weekly' => 52.0 / (12.0 * interval),
      'biweekly' => 26.0 / (12.0 * interval),
      'monthly' => 1.0 / interval,
      'quarterly' => 1.0 / (3.0 * interval),
      'yearly' || 'annual' => 1.0 / (12.0 * interval),
      _ => 1.0,
    };
    return (amountMinor * factor).round();
  }

  static int _normalizeAnnualMinor(
    int amountMinor,
    String frequency,
    int intervalCount,
  ) {
    final interval = intervalCount < 1 ? 1 : intervalCount;
    final factor = switch (frequency) {
      'daily' => 365.0 / interval,
      'weekly' => 52.0 / interval,
      'biweekly' => 26.0 / interval,
      'monthly' => 12.0 / interval,
      'quarterly' => 4.0 / interval,
      'yearly' || 'annual' => 1.0 / interval,
      _ => 1.0,
    };
    return (amountMinor * factor).round();
  }

  static String _normalizeKey(String raw) {
    return raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();
  }

  static String? _firstNonBlank(String? a, String? b) {
    if (a != null && a.trim().isNotEmpty) return a.trim();
    if (b != null && b.trim().isNotEmpty) return b.trim();
    return null;
  }
}

class _SummaryAcc {
  int monthlyMinor = 0;
  int annualMinor = 0;
  int activeCount = 0;
  int pausedCount = 0;
  int reviewNeededCount = 0;
}
