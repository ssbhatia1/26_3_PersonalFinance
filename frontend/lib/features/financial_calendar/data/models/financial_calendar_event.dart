enum FinancialCalendarEventType { transaction, bill, loanRepayment }

class FinancialCalendarEvent {
  final String id;
  final String title;
  final DateTime date;
  final double amount;
  final String currency;
  final String status;
  final FinancialCalendarEventType type;
  final String? detail;

  const FinancialCalendarEvent({
    required this.id,
    required this.title,
    required this.date,
    required this.amount,
    required this.currency,
    required this.status,
    required this.type,
    this.detail,
  });
}
