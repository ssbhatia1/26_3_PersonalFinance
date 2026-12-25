import '../../../loans/data/models/loan.dart';
import '../../../loans/data/models/loan_repayment.dart';
import '../../../recurring_transactions/data/models/payment_record.dart';
import '../../../transactions/data/models/transaction.dart';
import '../models/financial_calendar_event.dart';

class FinancialCalendarService {
  const FinancialCalendarService();

  List<FinancialCalendarEvent> buildEvents({
    required List<TransactionModel> transactions,
    required List<PaymentRecordModel> paymentRecords,
    required List<Loan> loans,
    required List<LoanRepayment> repayments,
    required Map<String, String> currencyByAccountId,
    required DateTime today,
  }) {
    final representedTransactions = <String>{
      ...paymentRecords
          .map((record) => record.transactionId)
          .whereType<String>(),
      ...repayments
          .map((repayment) => repayment.transactionId)
          .whereType<String>(),
    };
    final events = <FinancialCalendarEvent>[];
    final representedFinancialTransactions = <String>{};

    for (final transaction in transactions) {
      if (transaction.isDeleted ||
          representedTransactions.contains(transaction.id)) {
        continue;
      }
      events.add(
        FinancialCalendarEvent(
          id: 'transaction:${transaction.id}',
          title: transaction.description?.trim().isNotEmpty == true
              ? transaction.description!.trim()
              : transaction.type,
          date: transaction.date,
          amount: transaction.amount,
          currency: currencyByAccountId[transaction.sourceAccountId] ?? '',
          status: transaction.status,
          type: FinancialCalendarEventType.transaction,
          detail: transaction.payeePayer,
        ),
      );
    }

    final currentDay = DateTime(today.year, today.month, today.day);
    for (final payment in paymentRecords) {
      final transactionId = payment.transactionId;
      if (transactionId != null &&
          !representedFinancialTransactions.add(transactionId)) {
        continue;
      }
      final dueDay = DateTime(
        payment.dueDate.year,
        payment.dueDate.month,
        payment.dueDate.day,
      );
      final status = payment.isCompleted
          ? 'Paid'
          : payment.isSkipped
          ? 'Skipped'
          : payment.isFailed
          ? 'Failed'
          : dueDay.isBefore(currentDay)
          ? 'Overdue'
          : dueDay.isAtSameMomentAs(currentDay)
          ? 'Due'
          : payment.isPending
          ? 'Pending'
          : 'Upcoming';
      events.add(
        FinancialCalendarEvent(
          id: 'bill:${payment.id}',
          title: payment.title,
          date: payment.isCompleted
              ? payment.executionDate ?? payment.dueDate
              : payment.dueDate,
          amount: payment.amount,
          currency: currencyByAccountId[payment.sourceAccountId] ?? '',
          status: status,
          type: FinancialCalendarEventType.bill,
          detail: payment.failureReason ?? payment.notes,
        ),
      );
    }

    final loansById = {for (final loan in loans) loan.id: loan};
    for (final repayment in repayments) {
      final transactionId = repayment.transactionId;
      if (transactionId != null &&
          !representedFinancialTransactions.add(transactionId)) {
        continue;
      }
      final loan = loansById[repayment.loanId];
      events.add(
        FinancialCalendarEvent(
          id: 'loan-repayment:${repayment.id}',
          title: loan == null
              ? 'Loan repayment'
              : 'Repayment: ${loan.borrowerLenderName}',
          date: repayment.paymentDate,
          amount: repayment.paymentAmount,
          currency: currencyByAccountId[repayment.accountId] ?? '',
          status: 'Paid',
          type: FinancialCalendarEventType.loanRepayment,
          detail: repayment.notes,
        ),
      );
    }

    events.sort((left, right) {
      final dateOrder = left.date.compareTo(right.date);
      return dateOrder != 0 ? dateOrder : left.title.compareTo(right.title);
    });
    return events;
  }
}
