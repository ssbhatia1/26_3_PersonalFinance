import '../../transactions/data/models/transaction.dart';

class MonthlyForecast {
  final double income;
  final double expense;
  double get savings => income - expense;

  const MonthlyForecast({required this.income, required this.expense});
}

class ForecastCalculator {
  static MonthlyForecast calculate(
    List<TransactionModel> transactions,
    int historyMonths,
  ) {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month - historyMonths + 1, 1);
    final included = transactions.where((transaction) {
      return !transaction.isDeleted &&
          transaction.status == 'completed' &&
          !transaction.date.isBefore(start) &&
          !transaction.date.isAfter(now);
    }).toList();

    var income = 0.0;
    var expense = 0.0;
    for (final transaction in included) {
      if (transaction.isIncome) {
        income += transaction.amount;
      } else if (transaction.isExpense) {
        expense += transaction.amount;
      }
    }
    final divisor = historyMonths > 0 ? historyMonths.toDouble() : 1.0;
    return MonthlyForecast(
      income: income / divisor,
      expense: expense / divisor,
    );
  }
}
