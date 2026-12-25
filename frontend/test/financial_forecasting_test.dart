import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/features/financial_forecasting/data/forecast_calculator.dart';
import 'package:personal_finance/features/transactions/data/models/transaction.dart';

void main() {
  test('forecast averages completed income and expenses', () {
    final now = DateTime.now();
    final transactions = [
      TransactionModel(
        id: 'income',
        sourceAccountId: 'account',
        type: 'income',
        amount: 6000,
        date: now,
        createdAt: now,
        updatedAt: now,
      ),
      TransactionModel(
        id: 'expense',
        sourceAccountId: 'account',
        type: 'expense',
        amount: 2400,
        date: now,
        createdAt: now,
        updatedAt: now,
      ),
      TransactionModel(
        id: 'pending',
        sourceAccountId: 'account',
        type: 'income',
        amount: 10000,
        date: now,
        status: 'pending',
        createdAt: now,
        updatedAt: now,
      ),
    ];

    final forecast = ForecastCalculator.calculate(transactions, 6);

    expect(forecast.income, 1000);
    expect(forecast.expense, 400);
    expect(forecast.savings, 600);
  });
}
