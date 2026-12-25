import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/features/financial_calendar/data/models/financial_calendar_event.dart';
import 'package:personal_finance/features/financial_calendar/data/services/financial_calendar_service.dart';
import 'package:personal_finance/features/loans/data/models/loan.dart';
import 'package:personal_finance/features/loans/data/models/loan_repayment.dart';
import 'package:personal_finance/features/recurring_transactions/data/models/payment_record.dart';
import 'package:personal_finance/features/transactions/data/models/transaction.dart';

void main() {
  test('calendar orders events across month and year boundaries', () {
    final events = const FinancialCalendarService().buildEvents(
      transactions: [
        _datedTransaction('jan', DateTime(2027, 1, 1)),
        _datedTransaction('dec', DateTime(2026, 12, 31)),
      ],
      paymentRecords: const [],
      loans: const [],
      repayments: const [],
      currencyByAccountId: const {'account': 'USD'},
      today: DateTime(2026, 12, 31),
    );

    expect(events.map((event) => event.id), [
      'transaction:dec',
      'transaction:jan',
    ]);
  });

  test(
    'calendar preserves local dates across a daylight-saving transition',
    () {
      final beforeTransition = DateTime(2026, 3, 8, 1, 30);
      final afterTransition = DateTime(2026, 3, 8, 3, 30);
      final events = const FinancialCalendarService().buildEvents(
        transactions: [
          _datedTransaction('before', beforeTransition),
          _datedTransaction('after', afterTransition),
        ],
        paymentRecords: const [],
        loans: const [],
        repayments: const [],
        currencyByAccountId: const {'account': 'USD'},
        today: DateTime(2026, 3, 8),
      );

      expect(events.map((event) => event.date), [
        beforeTransition,
        afterTransition,
      ]);
      expect(events.every((event) => event.date.day == 8), isTrue);
    },
  );

  test(
    'calendar derives statuses and avoids duplicate linked ledger events',
    () {
      final service = const FinancialCalendarService();
      final payments = [
        _payment(
          id: 'paid_bill',
          dueDate: DateTime(2026, 1, 14),
          status: 'completed',
          transactionId: 'bill_transaction',
          executionDate: DateTime(2026, 1, 15, 9),
        ),
        _payment(
          id: 'past_bill',
          dueDate: DateTime(2026, 1, 13),
          status: 'pending',
        ),
      ];
      final repayment = LoanRepayment(
        id: 'repayment',
        loanId: 'loan',
        paymentAmount: 120.5,
        principalAmount: 100,
        interestAmount: 20.5,
        paymentDate: DateTime(2026, 1, 16),
        accountId: 'account',
        transactionId: 'repayment_transaction',
        createdAt: DateTime(2026, 1, 16),
      );
      final events = service.buildEvents(
        transactions: [
          _transaction('ordinary_transaction'),
          _transaction('bill_transaction'),
          _transaction('repayment_transaction'),
        ],
        paymentRecords: payments,
        loans: [
          Loan(
            id: 'loan',
            accountId: 'account',
            borrowerLenderName: 'Lender',
            loanType: 'borrowed',
            principal: 1000,
            outstandingBalance: 900,
            startDate: DateTime(2025, 1, 1),
          ),
        ],
        repayments: [repayment],
        currencyByAccountId: const {'account': 'INR'},
        today: DateTime(2026, 1, 15),
      );

      expect(events, hasLength(4));
      expect(
        events.where((event) => event.id == 'bill:paid_bill').single.status,
        'Paid',
      );
      expect(
        events.where((event) => event.id == 'bill:past_bill').single.status,
        'Overdue',
      );
      expect(
        events
            .where((event) => event.id == 'loan-repayment:repayment')
            .single
            .currency,
        'INR',
      );
      expect(
        events.where((event) => event.id == 'transaction:bill_transaction'),
        isEmpty,
      );
      expect(
        events.where(
          (event) => event.id == 'transaction:repayment_transaction',
        ),
        isEmpty,
      );
    },
  );

  test('calendar labels due-today bills and suppresses duplicate payments', () {
    final today = DateTime(2026, 1, 15);
    final payments = [
      _payment(
        id: 'due',
        dueDate: today,
        status: 'scheduled',
        transactionId: 'bill-tx',
      ),
      _payment(
        id: 'duplicate',
        dueDate: today,
        status: 'completed',
        transactionId: 'bill-tx',
      ),
    ];
    final events = const FinancialCalendarService().buildEvents(
      transactions: [_transaction('bill-tx')],
      paymentRecords: payments,
      loans: const [],
      repayments: const [],
      currencyByAccountId: const {'account': 'USD'},
      today: today,
    );

    expect(
      events.where((event) => event.type == FinancialCalendarEventType.bill),
      hasLength(1),
    );
    expect(events.single.status, 'Due');
    expect(events.where((event) => event.id == 'transaction:bill-tx'), isEmpty);
  });
}

TransactionModel _datedTransaction(String id, DateTime date) =>
    TransactionModel(
      id: id,
      sourceAccountId: 'account',
      type: 'expense',
      amount: 25.75,
      date: date,
      createdAt: date,
      updatedAt: date,
    );

TransactionModel _transaction(String id) => TransactionModel(
  id: id,
  sourceAccountId: 'account',
  type: 'expense',
  amount: 25.75,
  date: DateTime(2026, 1, 15, 10),
  createdAt: DateTime(2026, 1, 15),
  updatedAt: DateTime(2026, 1, 15),
);

PaymentRecordModel _payment({
  required String id,
  required DateTime dueDate,
  required String status,
  String? transactionId,
  DateTime? executionDate,
}) {
  final now = DateTime(2026, 1, 1);
  return PaymentRecordModel(
    id: id,
    transactionId: transactionId,
    title: id,
    sourceAccountId: 'account',
    type: 'expense',
    amount: 85.25,
    dueDate: dueDate,
    status: status,
    executionDate: executionDate,
    createdAt: now,
    updatedAt: now,
  );
}
