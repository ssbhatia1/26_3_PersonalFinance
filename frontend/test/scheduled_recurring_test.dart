import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/features/accounts/data/models/account.dart';
import 'package:personal_finance/features/recurring_transactions/data/models/payment_record.dart';
import 'package:personal_finance/features/recurring_transactions/data/models/recurring_transaction.dart';
import 'package:personal_finance/features/accounts/data/repositories/account_repository.dart';
import 'package:personal_finance/features/recurring_transactions/data/repositories/recurring_repository.dart';
import 'package:personal_finance/features/transactions/data/repositories/transaction_repository.dart';

const testUserId = 'usr_demo_primary';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RecurringTransaction & PaymentRecord Models', () {
    test(
      'RecurringTransaction format and custom intervals calculate correctly',
      () {
        final baseDate = DateTime(2026, 3, 10);

        final daily = RecurringTransaction(
          id: 'r_daily',
          title: 'Daily Allowance',
          sourceAccountId: 'acc_1',
          type: 'expense',
          amount: 100.0,
          frequency: 'daily',
          startDate: baseDate,
          nextExecutionDate: baseDate,
        );
        expect(daily.frequencyDisplayLabel, 'Daily');
        expect(daily.calculateNextDate(baseDate), DateTime(2026, 3, 11));

        final weekly = daily.copyWith(frequency: 'weekly');
        expect(weekly.frequencyDisplayLabel, 'Weekly');
        expect(weekly.calculateNextDate(baseDate), DateTime(2026, 3, 17));

        final monthly = daily.copyWith(frequency: 'monthly');
        expect(monthly.frequencyDisplayLabel, 'Monthly');
        expect(monthly.calculateNextDate(baseDate), DateTime(2026, 4, 10));

        final oneTime = daily.copyWith(frequency: 'once');
        expect(oneTime.isOneTime, isTrue);
        expect(oneTime.frequencyDisplayLabel, 'One-Time');
        expect(oneTime.calculateNextDate(baseDate), baseDate);

        final customWeeks = daily.copyWith(
          frequency: 'custom',
          intervalCount: 2,
          intervalUnit: 'weeks',
        );
        expect(customWeeks.isCustom, isTrue);
        expect(customWeeks.frequencyDisplayLabel, 'Every 2 weeks');
        expect(customWeeks.calculateNextDate(baseDate), DateTime(2026, 3, 24));

        final customDays = daily.copyWith(
          frequency: 'custom',
          intervalCount: 15,
          intervalUnit: 'days',
        );
        expect(customDays.frequencyDisplayLabel, 'Every 15 days');
        expect(customDays.calculateNextDate(baseDate), DateTime(2026, 3, 25));
      },
    );

    test('RecurringTransaction flexible amount serialization works', () {
      final rec = RecurringTransaction(
        id: 'r_flex',
        title: 'Electricity Bill',
        sourceAccountId: 'acc_1',
        type: 'expense',
        amount: 2500.0,
        frequency: 'monthly',
        isFlexibleAmount: true,
        startDate: DateTime(2026, 3, 1),
        nextExecutionDate: DateTime(2026, 4, 1),
      );

      final map = rec.toMap();
      expect(map['is_flexible_amount'], 1);

      final reconstituted = RecurringTransaction.fromMap(map);
      expect(reconstituted.isFlexibleAmount, isTrue);
      expect(reconstituted.title, 'Electricity Bill');
      expect(reconstituted.amount, 2500.0);
    });

    test('PaymentRecordModel status helpers and serialization work', () {
      final now = DateTime.now();
      final record = PaymentRecordModel(
        id: 'pr_1',
        scheduleId: 's_1',
        title: 'Netflix Subscription',
        sourceAccountId: 'acc_1',
        type: 'expense',
        amount: 649.0,
        isFlexible: false,
        dueDate: now.add(const Duration(days: 5)),
        status: 'scheduled',
        createdAt: now,
        updatedAt: now,
      );

      expect(record.isScheduled, isTrue);
      expect(record.isCompleted, isFalse);
      expect(record.isPending, isFalse);
      final today = DateTime(now.year, now.month, now.day);
      expect(
        record.copyWith(status: 'scheduled', dueDate: today).isOverdue,
        isFalse,
      );
      expect(
        record
            .copyWith(
              status: 'pending',
              dueDate: today.subtract(const Duration(days: 1)),
            )
            .isOverdue,
        isTrue,
      );
      expect(
        record
            .copyWith(
              status: 'completed',
              dueDate: today.subtract(const Duration(days: 1)),
            )
            .isOverdue,
        isFalse,
      );

      final map = record.toMap();
      expect(map['status'], 'scheduled');
      expect(map['amount'], 649.0);

      final reconstituted = PaymentRecordModel.fromMap(map);
      expect(reconstituted.id, 'pr_1');
      expect(reconstituted.isScheduled, isTrue);
    });
  });

  group('RecurringRepository Lifecycle & Payment Tracking', () {
    late AppDatabase testDb;
    late AccountRepository accountRepo;
    late TransactionRepository txRepo;
    late RecurringRepository recurringRepo;

    setUp(() async {
      testDb = AppDatabase.inMemory();
      accountRepo = AccountRepository(testDb);
      txRepo = TransactionRepository(testDb);
      recurringRepo = RecurringRepository(testDb, txRepo);

      await accountRepo.createAccount(
        const Account(
          id: 'acc_main',
          name: 'Main Checking Account',
          type: 'Bank Account',
          openingBalance: 20000.0,
          currentBalance: 20000.0,
        ),
      );
    });

    tearDown(() async {
      await testDb.close();
    });

    test(
      'Schedule a one-time payment for a specific date and creates scheduled payment record',
      () async {
        final specificDate = DateTime(2026, 3, 25, 10, 0);

        final oneTime = RecurringTransaction(
          id: 'sched_onetime_1',
          title: 'Annual Property Tax',
          sourceAccountId: 'acc_main',
          type: 'expense',
          amount: 8000.0,
          frequency: 'once',
          startDate: DateTime.now(),
          nextExecutionDate: specificDate,
        );

        await recurringRepo.createRecurring(oneTime, userId: testUserId);

        final allSchedules = await recurringRepo.getAllRecurring(
          userId: testUserId,
        );
        expect(allSchedules.any((s) => s.id == 'sched_onetime_1'), isTrue);

        final records = await recurringRepo.getPaymentRecords(
          userId: testUserId,
          scheduleId: 'sched_onetime_1',
        );
        expect(records.length, 1);
        final initialRecord = records.first;
        expect(initialRecord.title, 'Annual Property Tax');
        expect(initialRecord.amount, 8000.0);
        expect(initialRecord.status, 'scheduled');
        expect(initialRecord.dueDate, specificDate);
      },
    );

    test(
      'Create recurring schedule with flexible amounts and custom intervals',
      () async {
        final schedule = RecurringTransaction(
          id: 'sched_water_flex',
          title: 'Water & Utility Bill',
          sourceAccountId: 'acc_main',
          type: 'expense',
          amount: 1500.0, // estimated
          frequency: 'custom',
          intervalCount: 2,
          intervalUnit: 'months',
          isFlexibleAmount: true,
          startDate: DateTime.now(),
          nextExecutionDate: DateTime.now().add(const Duration(days: 14)),
        );

        await recurringRepo.createRecurring(schedule, userId: testUserId);

        final fetched = await recurringRepo.getRecurringById(
          'sched_water_flex',
          userId: testUserId,
        );
        expect(fetched, isNotNull);
        expect(fetched!.isFlexibleAmount, isTrue);
        expect(fetched.intervalCount, 2);
        expect(fetched.intervalUnit, 'months');
        expect(fetched.frequencyDisplayLabel, 'Every 2 months');

        final records = await recurringRepo.getPaymentRecords(
          userId: testUserId,
          scheduleId: 'sched_water_flex',
        );
        expect(records.length, 1);
        expect(records.first.isFlexible, isTrue);
        expect(records.first.status, 'scheduled');
      },
    );

    test(
      'Execute payment with flexible amount override deducts balance and logs completed payment',
      () async {
        final initialAcc = await accountRepo.getAccountById('acc_main');
        expect(initialAcc!.currentBalance, 20000.0);

        final schedule = RecurringTransaction(
          id: 'sched_elec',
          title: 'Electricity Bill',
          sourceAccountId: 'acc_main',
          type: 'expense',
          amount: 3000.0, // Estimated ₹3000
          frequency: 'monthly',
          isFlexibleAmount: true,
          startDate: DateTime(2026, 3, 1),
          nextExecutionDate: DateTime(2026, 3, 15),
        );

        await recurringRepo.createRecurring(schedule, userId: testUserId);
        final records = await recurringRepo.getPaymentRecords(
          userId: testUserId,
          scheduleId: 'sched_elec',
        );
        final recordId = records.first.id;

        // Actual bill arrived at ₹3,420.50 (different from estimated ₹3,000)
        final executedTx = await recurringRepo.executePayment(
          recordId,
          userId: testUserId,
          overrideAmount: 3420.50,
        );

        expect(executedTx.amount, 3420.50);

        // Verify Account Balance deducted by actual ₹3420.50
        final updatedAcc = await accountRepo.getAccountById('acc_main');
        expect(updatedAcc!.currentBalance, 20000.0 - 3420.50);

        // Verify Payment Record is marked completed with final amount and transaction ID
        final updatedRecords = await recurringRepo.getPaymentRecords(
          userId: testUserId,
          scheduleId: 'sched_elec',
        );
        final completedRecord = updatedRecords.firstWhere(
          (r) => r.id == recordId,
        );
        expect(completedRecord.status, 'completed');
        expect(completedRecord.amount, 3420.50);
        expect(completedRecord.transactionId, executedTx.id);
        expect(completedRecord.executionDate, isNotNull);

        // Verify next cycle was scheduled
        final nextRecord = updatedRecords.firstWhere((r) => r.id != recordId);
        expect(nextRecord.status, 'scheduled');
        expect(nextRecord.dueDate, DateTime(2026, 4, 15));
      },
    );

    test(
      'Concurrent payment execution records one ledger transaction',
      () async {
        final schedule = RecurringTransaction(
          id: 'sched_concurrent_execution',
          title: 'Concurrent Bill',
          sourceAccountId: 'acc_main',
          type: 'expense',
          amount: 125,
          frequency: 'monthly',
          startDate: DateTime.now(),
          nextExecutionDate: DateTime.now(),
        );
        await recurringRepo.createRecurring(schedule, userId: testUserId);
        final record = (await recurringRepo.getPaymentRecords(
          userId: testUserId,
          scheduleId: schedule.id,
        )).single;

        final outcomes = await Future.wait([
          recurringRepo
              .executePayment(record.id, userId: testUserId)
              .then((_) => true, onError: (Object _) => false),
          recurringRepo
              .executePayment(record.id, userId: testUserId)
              .then((_) => true, onError: (Object _) => false),
        ]);

        expect(outcomes.where((succeeded) => succeeded), hasLength(1));
        expect(
          (await accountRepo.getAccountById('acc_main'))!.currentBalance,
          19875,
        );
        final records = await recurringRepo.getPaymentRecords(
          userId: testUserId,
          scheduleId: schedule.id,
        );
        expect(records.where((item) => item.isCompleted), hasLength(1));
        expect(
          await (await testDb.database).query(
            'transactions',
            where: 'description = ?',
            whereArgs: ['Concurrent Bill (Scheduled Payment)'],
          ),
          hasLength(1),
        );
      },
    );

    test('Payment analytics groups amounts by account currency', () async {
      await accountRepo.createAccount(
        const Account(
          id: 'acc_eur',
          name: 'Euro Account',
          type: 'Bank Account',
          openingBalance: 100,
          currentBalance: 100,
          currency: 'EUR',
        ),
      );
      final now = DateTime.now();
      await recurringRepo.createRecurring(
        RecurringTransaction(
          id: 'sched_eur',
          title: 'Euro Bill',
          sourceAccountId: 'acc_eur',
          type: 'expense',
          amount: 7.5,
          frequency: 'monthly',
          startDate: now,
          nextExecutionDate: now,
        ),
        userId: testUserId,
      );

      final analytics = await recurringRepo.getPaymentAnalytics(
        userId: testUserId,
        startDate: now.subtract(const Duration(days: 1)),
        endDate: now.add(const Duration(days: 1)),
      );
      final totals = analytics['totalsByCurrency'] as Map<String, dynamic>;
      expect(totals['EUR']['scheduledTotal'], 7.5);
      expect(totals['EUR']['totalCommittedAmount'], 7.5);
    });

    test(
      'Skip payment advances schedule without deducting account balance',
      () async {
        final initialAcc = await accountRepo.getAccountById('acc_main');
        final initialBalance = initialAcc!.currentBalance;

        final schedule = RecurringTransaction(
          id: 'sched_gym',
          title: 'Gym Membership',
          sourceAccountId: 'acc_main',
          type: 'expense',
          amount: 2000.0,
          frequency: 'monthly',
          startDate: DateTime(2026, 3, 1),
          nextExecutionDate: DateTime(2026, 3, 10),
        );

        await recurringRepo.createRecurring(schedule, userId: testUserId);
        final records = await recurringRepo.getPaymentRecords(
          userId: testUserId,
          scheduleId: 'sched_gym',
        );
        final recordId = records.first.id;

        await recurringRepo.skipPayment(
          recordId,
          userId: testUserId,
          reason: 'Traveling this month',
        );

        // Verify balance is unchanged
        final accAfter = await accountRepo.getAccountById('acc_main');
        expect(accAfter!.currentBalance, initialBalance);

        // Verify payment marked skipped
        final history = await recurringRepo.getPaymentRecords(
          userId: testUserId,
          scheduleId: 'sched_gym',
        );
        final skipped = history.firstWhere((r) => r.id == recordId);
        expect(skipped.status, 'skipped');
        expect(skipped.notes, 'Traveling this month');

        // Verify next cycle scheduled
        final next = history.firstWhere((r) => r.id != recordId);
        expect(next.status, 'scheduled');
        expect(next.dueDate, DateTime(2026, 4, 10));
      },
    );

    test('Fail payment marks payment record as failed with reason', () async {
      final schedule = RecurringTransaction(
        id: 'sched_emi',
        title: 'Car Loan EMI',
        sourceAccountId: 'acc_main',
        type: 'expense',
        amount: 15000.0,
        frequency: 'monthly',
        startDate: DateTime.now(),
        nextExecutionDate: DateTime.now(),
      );

      await recurringRepo.createRecurring(schedule, userId: testUserId);
      final records = await recurringRepo.getPaymentRecords(
        userId: testUserId,
        scheduleId: 'sched_emi',
      );
      final recordId = records.first.id;

      await recurringRepo.failPayment(
        recordId,
        userId: testUserId,
        failureReason: 'Account auto-debit rejected: insufficient funds',
      );

      final updated = await recurringRepo.getPaymentRecords(
        userId: testUserId,
        scheduleId: 'sched_emi',
      );
      final failed = updated.firstWhere((r) => r.id == recordId);
      expect(failed.status, 'failed');
      expect(failed.failureReason, contains('insufficient funds'));
    });

    test(
      'processDueRecurringTransactions flags due flexible payments as pending and executes fixed',
      () async {
        final now = DateTime.now();

        // Fixed schedule due now
        final fixedDue = RecurringTransaction(
          id: 'sched_fixed_due',
          title: 'Office Rent',
          sourceAccountId: 'acc_main',
          type: 'expense',
          amount: 5000.0,
          frequency: 'monthly',
          startDate: now.subtract(const Duration(days: 30)),
          nextExecutionDate: now.subtract(const Duration(hours: 1)),
        );

        // Flexible schedule due now
        final flexDue = RecurringTransaction(
          id: 'sched_flex_due',
          title: 'Broadband Fiber Bill',
          sourceAccountId: 'acc_main',
          type: 'expense',
          amount: 1200.0,
          frequency: 'monthly',
          isFlexibleAmount: true,
          startDate: now.subtract(const Duration(days: 30)),
          nextExecutionDate: now.subtract(const Duration(hours: 1)),
        );

        await recurringRepo.createRecurring(fixedDue, userId: testUserId);
        await recurringRepo.createRecurring(flexDue, userId: testUserId);

        final count = await recurringRepo.processDueRecurringTransactions(
          userId: 'usr_demo_primary',
        );
        expect(count, greaterThanOrEqualTo(2));

        // Fixed due payment should be completed
        final fixedRecords = await recurringRepo.getPaymentRecords(
          userId: testUserId,
          scheduleId: 'sched_fixed_due',
        );
        expect(fixedRecords.any((r) => r.status == 'completed'), isTrue);

        // Flexible due payment should be pending (ready for user to confirm actual amount)
        final flexRecords = await recurringRepo.getPaymentRecords(
          userId: testUserId,
          scheduleId: 'sched_flex_due',
        );
        expect(flexRecords.any((r) => r.status == 'pending'), isTrue);
      },
    );

    test(
      'Due-payment processing only changes records for the active owner',
      () async {
        final db = await testDb.database;
        final now = DateTime.now().toIso8601String();
        await db.insert('users', {
          'id': 'other-bill-owner',
          'email': 'other-bill-owner@example.test',
          'username': 'other-bill-owner',
          'full_name': 'Other Owner',
          'password_hash': 'test-hash',
          'salt': 'test-salt',
          'created_at': now,
          'updated_at': now,
        });
        await accountRepo.createAccount(
          const Account(
            id: 'acc_other_owner',
            userId: 'other-bill-owner',
            accountToken: 'other-owner-account-token',
            name: 'Other Owner Account',
            type: 'Bank Account',
            openingBalance: 10000,
            currentBalance: 10000,
          ),
        );

        final foreignSchedule = RecurringTransaction(
          id: 'sched_other_owner_due',
          title: 'Other Owner Bill',
          sourceAccountId: 'acc_other_owner',
          type: 'expense',
          amount: 250,
          frequency: 'monthly',
          startDate: DateTime.now().subtract(const Duration(days: 30)),
          nextExecutionDate: DateTime.now().subtract(const Duration(hours: 1)),
        );
        await recurringRepo.createRecurring(
          foreignSchedule,
          userId: 'other-bill-owner',
        );

        final count = await recurringRepo.processDueRecurringTransactions(
          userId: 'usr_demo_primary',
        );
        final foreignRecords = await recurringRepo.getPaymentRecords(
          userId: 'usr_demo_primary',
          scheduleId: foreignSchedule.id,
        );
        final recordsForOwner = await recurringRepo.getPaymentRecords(
          userId: 'other-bill-owner',
          scheduleId: foreignSchedule.id,
        );

        expect(count, 0);
        expect(foreignRecords, isEmpty);
        expect(recordsForOwner, hasLength(1));
        expect(recordsForOwner.single.status, 'scheduled');
        await expectLater(
          recurringRepo.executePayment(
            recordsForOwner.single.id,
            userId: 'usr_demo_primary',
          ),
          throwsStateError,
        );
        await expectLater(
          recurringRepo.skipPayment(
            recordsForOwner.single.id,
            userId: 'usr_demo_primary',
          ),
          throwsStateError,
        );
        expect(
          (await recurringRepo.getPaymentRecords(
            userId: 'other-bill-owner',
            scheduleId: foreignSchedule.id,
          )).single.status,
          'scheduled',
        );
        expect(
          (await accountRepo.getAccountById('acc_other_owner'))!.currentBalance,
          10000,
        );
      },
    );

    test(
      'getPaymentAnalytics calculates accurate payment history, commitments, and status breakdown',
      () async {
        final analytics = await recurringRepo.getPaymentAnalytics(
          userId: testUserId,
        );

        expect(analytics.containsKey('completedTotal'), isTrue);
        expect(analytics.containsKey('pendingTotal'), isTrue);
        expect(analytics.containsKey('scheduledTotal'), isTrue);
        expect(analytics.containsKey('skippedTotal'), isTrue);
        expect(analytics.containsKey('failedTotal'), isTrue);
        expect(analytics.containsKey('statusBreakdown'), isTrue);
        expect(analytics.containsKey('categoryCommitments'), isTrue);
        expect(analytics.containsKey('upcomingForecast'), isTrue);

        final breakdown = analytics['statusBreakdown'] as Map<String, dynamic>;
        expect(breakdown.containsKey('completed'), isTrue);
        expect(breakdown.containsKey('pending'), isTrue);
        expect(breakdown.containsKey('scheduled'), isTrue);
        expect(breakdown.containsKey('skipped'), isTrue);
        expect(breakdown.containsKey('failed'), isTrue);
      },
    );
  });
}
