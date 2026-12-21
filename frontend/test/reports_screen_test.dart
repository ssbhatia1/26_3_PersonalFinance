import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_finance/core/database/app_database.dart';
import 'package:personal_finance/features/transactions/data/models/transaction.dart';
import 'package:personal_finance/features/transactions/data/repositories/transaction_repository.dart';
import 'package:personal_finance/shared/providers/database_provider.dart';
import 'package:personal_finance/features/reports/presentation/screens/reports_screen.dart';
import 'package:personal_finance/features/accounts/presentation/providers/account_provider.dart';
import 'package:personal_finance/features/budgets/presentation/providers/budget_provider.dart';
import 'package:personal_finance/features/categories/presentation/providers/category_provider.dart';
import 'package:personal_finance/features/investments/presentation/providers/investment_provider.dart';
import 'package:personal_finance/features/settings/presentation/providers/settings_provider.dart';
import 'package:personal_finance/features/transactions/presentation/providers/transaction_provider.dart';
import 'package:personal_finance/features/authentication/presentation/providers/auth_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'ReportsScreen shows cash-flow empty state without fabricated activity',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final inMemDb = AppDatabase.inMemory();
      final txRepo = _EmptyTransactionRepository(inMemDb);

      await tester.pumpWidget(
        _readyReportScope(
          txRepo,
          child: const MaterialApp(home: ReportsScreen()),
        ),
      );

      await _waitForReportData(tester);

      // 1. Verify AppBar title and actions
      expect(find.text('Reports & Analytics'), findsOneWidget);
      expect(find.byIcon(Icons.file_download_outlined), findsOneWidget);
      expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);

      // 2. Verify clean period selector chips exist
      expect(find.text('This Month'), findsOneWidget);
      expect(find.text('Last Month'), findsOneWidget);
      expect(find.text('Last 3 Months'), findsOneWidget);
      expect(find.text('This Year'), findsOneWidget);

      await tester.tap(find.text('Runway & Cash Flow'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // 3. Verify Period Cash Flow Summary card
      expect(find.text('Period Cash Flow Summary'), findsOneWidget);
      expect(find.text('Total Income'), findsOneWidget);
      expect(find.text('Total Expense'), findsOneWidget);
      expect(find.text('Net Savings'), findsOneWidget);

      // 4. Verify friendly empty state is rendered (preventing the empty black void)
      expect(find.text('No transactions in this period'), findsOneWidget);
      expect(find.text('Add Transaction'), findsOneWidget);

      // 5. Verify NO cluttered tabs exist on the screen
      expect(find.text('Loans & Debt Freedom'), findsNothing);
      expect(find.text('Goals & Savings Velocity'), findsNothing);
      expect(find.text('Recurring Commitments'), findsNothing);
      expect(find.text('Budget & Variance'), findsNothing);
    },
  );

  testWidgets(
    'ReportsScreen shows load failures instead of default-zero reports',
    (tester) async {
      final inMemDb = AppDatabase.inMemory();

      await tester.pumpWidget(
        _readyReportScope(
          _FailingTransactionRepository(inMemDb),
          child: const MaterialApp(home: ReportsScreen()),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Unable to load report data'), findsOneWidget);
      expect(find.text('Period Cash Flow Summary'), findsNothing);
      expect(find.text('Try again'), findsOneWidget);
    },
  );

  testWidgets(
    'ReportsScreen renders without overflow on compact mobile screen (360x640)',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final inMemDb = AppDatabase.inMemory();
      final txRepo = _EmptyTransactionRepository(inMemDb);

      await tester.pumpWidget(
        _readyReportScope(
          txRepo,
          child: const MaterialApp(home: ReportsScreen()),
        ),
      );

      await _waitForReportData(tester);

      expect(find.text('Reports & Analytics'), findsOneWidget);
      expect(find.text('Visual Graphs (Grid)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ReportsScreen renders Period Cash Flow Summary with transaction data',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final txRepo = _SampleTransactionRepository();

      await tester.pumpWidget(
        _readyReportScope(
          txRepo,
          child: const MaterialApp(home: ReportsScreen()),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Runway & Cash Flow'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify Period Cash Flow Summary card
      expect(find.text('Period Cash Flow Summary'), findsOneWidget);
      expect(find.text('Total Income'), findsOneWidget);
      expect(find.text('Total Expense'), findsOneWidget);
      expect(find.text('Net Savings'), findsOneWidget);
      expect(find.textContaining('Exceptional'), findsOneWidget);
      expect(find.textContaining('Inflow Coverage'), findsOneWidget);
    },
  );

  testWidgets(
    'ReportsScreen Breakdown Tab supports Income vs Exp segmented toggle',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final txRepo = _SampleTransactionRepository();

      await tester.pumpWidget(
        _readyReportScope(
          txRepo,
          child: const MaterialApp(home: ReportsScreen()),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Tap Breakdown Tab
      await tester.tap(find.text('Category Breakdowns'));
      await tester.pumpAndSettle();

      // Verify 4-way segmented toggle: Expenses, Income, Income vs Exp, Flows
      expect(find.text('Expenses'), findsOneWidget);
      expect(find.text('Income'), findsOneWidget);
      expect(find.text('Income vs Exp'), findsOneWidget);
      expect(find.text('Flows'), findsOneWidget);

      // Tap "Income vs Exp"
      final incomeVsExpenseButton = find.ancestor(
        of: find.text('Income vs Exp'),
        matching: find.byType(InkWell),
      );
      await tester.ensureVisible(incomeVsExpenseButton);
      await tester.pump();
      await tester.tap(incomeVsExpenseButton);
      await tester.pumpAndSettle();

      // Verify comparative widgets render
      expect(find.text('Category Inflow vs Outflow'), findsOneWidget);
      expect(find.text('Top Income Sources'), findsOneWidget);
      expect(find.text('Top Expense Sectors'), findsOneWidget);
      expect(find.text('All Active Categories by Volume'), findsOneWidget);
    },
  );

  testWidgets(
    'ReportsScreen Historical Trends Tab displays Multi-Month Financial Comparison and Category Trends',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final txRepo = _SampleTransactionRepository();

      await tester.pumpWidget(
        _readyReportScope(
          txRepo,
          child: const MaterialApp(home: ReportsScreen()),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Tap Historical Trends Tab
      await tester.tap(find.text('Historical Trends'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify Multi-Month Comparison Trend
      expect(find.text('Multi-Month Financial Comparison'), findsOneWidget);
      expect(find.text('Past 6 Months'), findsOneWidget);
      expect(find.text('6-Mo Total Inflow'), findsOneWidget);
      expect(find.text('6-Mo Total Outflow'), findsOneWidget);
      expect(find.text('Avg Monthly Net'), findsOneWidget);

      // Verify Multi-Month Category Trends
      expect(find.text('Multi-Month Category Trends'), findsOneWidget);
      expect(find.text('Income & Expense'), findsOneWidget);
      expect(find.text('Top Inflows (6-Mo)'), findsOneWidget);
      expect(find.text('Top Outflows (6-Mo)'), findsOneWidget);
    },
  );
}

Future<void> _waitForReportData(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 500)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

class _FailingTransactionRepository extends TransactionRepository {
  _FailingTransactionRepository(super.db);

  @override
  Future<DateTime?> getFirstTransactionDate({
    String? userId,
    String? accountId,
    String? categoryId,
    String? type,
    String? currencyCode,
  }) async => null;

  @override
  Future<Map<String, double>> getCashFlowSummary(
    DateTime startDate,
    DateTime endDate, {
    String? accountId,
    String? userId,
    String? currencyCode,
  }) async {
    throw StateError('Test repository failure');
  }
}

class _EmptyTransactionRepository extends TransactionRepository {
  _EmptyTransactionRepository(super.db);

  @override
  Future<DateTime?> getFirstTransactionDate({
    String? userId,
    String? accountId,
    String? categoryId,
    String? type,
    String? currencyCode,
  }) async => null;

  @override
  Future<Map<String, double>> getCashFlowSummary(
    DateTime startDate,
    DateTime endDate, {
    String? accountId,
    String? userId,
    String? currencyCode,
  }) async => {
    'income': 0,
    'expense': 0,
    'savings': 0,
    'transfers': 0,
    'transfersIn': 0,
    'transfersOut': 0,
  };

  @override
  Future<List<Map<String, dynamic>>> getCategorySpendingSummary(
    DateTime startDate,
    DateTime endDate, {
    String? accountId,
    String? userId,
    String? currencyCode,
  }) async => [];

  @override
  Future<List<Map<String, dynamic>>> getCategoryIncomeSummary(
    DateTime startDate,
    DateTime endDate, {
    String? accountId,
    String? userId,
    String? currencyCode,
  }) async => [];

  @override
  Future<List<Map<String, dynamic>>> getAccountFlowSummary(
    DateTime startDate,
    DateTime endDate, {
    String? accountId,
    String? userId,
    String? currencyCode,
  }) async => [];

  @override
  Future<List<Map<String, dynamic>>> getMonthlyTrends({
    int monthsCount = 6,
    String? accountId,
    String? userId,
    DateTime? startDate,
    DateTime? endDate,
    String? currencyCode,
  }) async => [];

  @override
  Future<List<Map<String, dynamic>>> getMultiMonthCategoryTrends({
    int monthsCount = 6,
    String? accountId,
    String? userId,
    DateTime? startDate,
    DateTime? endDate,
    String? currencyCode,
  }) async => [];

  @override
  Future<List<TransactionModel>> getTransactions({
    String? accountId,
    String? userId,
    String? currencyCode,
    String? type,
    String? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? searchQuery,
    String sortBy = 'date_desc',
    int? limit,
    int? offset,
  }) async => [];
}

class _SampleTransactionRepository extends TransactionRepository {
  _SampleTransactionRepository() : super(AppDatabase.inMemory());

  @override
  Future<DateTime?> getFirstTransactionDate({
    String? userId,
    String? accountId,
    String? categoryId,
    String? type,
    String? currencyCode,
  }) async => _transactions
      .map((transaction) => transaction.date)
      .reduce((first, next) => first.isBefore(next) ? first : next);

  List<TransactionModel> get _transactions {
    final now = DateTime.now();
    return [
      TransactionModel(
        id: 'tx_income_fixture',
        sourceAccountId: 'acc_main',
        categoryId: 'cat_salary',
        type: 'income',
        amount: 50000,
        date: now,
        createdAt: now,
        updatedAt: now,
      ),
      TransactionModel(
        id: 'tx_expense_fixture',
        sourceAccountId: 'acc_main',
        categoryId: 'cat_food',
        type: 'expense',
        amount: 20000,
        date: now,
        createdAt: now,
        updatedAt: now,
      ),
    ];
  }

  @override
  Future<Map<String, double>> getCashFlowSummary(
    DateTime startDate,
    DateTime endDate, {
    String? accountId,
    String? userId,
    String? currencyCode,
  }) async => {
    'income': 50000,
    'expense': 20000,
    'savings': 30000,
    'transfers': 0,
    'transfersIn': 0,
    'transfersOut': 0,
  };

  @override
  Future<List<Map<String, dynamic>>> getCategorySpendingSummary(
    DateTime startDate,
    DateTime endDate, {
    String? accountId,
    String? userId,
    String? currencyCode,
  }) async => [
    {
      'categoryId': 'cat_food',
      'categoryName': 'Groceries',
      'categoryIcon': 'shopping_cart',
      'categoryColor': '#EF4444',
      'amount': 20000.0,
    },
  ];

  @override
  Future<List<Map<String, dynamic>>> getCategoryIncomeSummary(
    DateTime startDate,
    DateTime endDate, {
    String? accountId,
    String? userId,
    String? currencyCode,
  }) async => [
    {
      'categoryId': 'cat_salary',
      'categoryName': 'Salary',
      'categoryIcon': 'attach_money',
      'categoryColor': '#10B981',
      'amount': 50000.0,
    },
  ];

  @override
  Future<List<Map<String, dynamic>>> getAccountFlowSummary(
    DateTime startDate,
    DateTime endDate, {
    String? accountId,
    String? userId,
    String? currencyCode,
  }) async => [];

  @override
  Future<List<Map<String, dynamic>>> getMonthlyTrends({
    int monthsCount = 6,
    String? accountId,
    String? userId,
    DateTime? startDate,
    DateTime? endDate,
    String? currencyCode,
  }) async {
    final now = DateTime.now();
    return List.generate(monthsCount, (index) {
      final date = DateTime(now.year, now.month - monthsCount + index + 1);
      return {
        'month': '${date.year}-${date.month.toString().padLeft(2, '0')}',
        'monthLabel': '${date.month}/${date.year}',
        'year': date.year,
        'monthNum': date.month,
        'income': 50000.0,
        'expense': 20000.0,
        'transfers': 0.0,
        'savings': 30000.0,
        'savingsRate': 60.0,
        'momGrowth': 0.0,
      };
    });
  }

  @override
  Future<List<Map<String, dynamic>>> getMultiMonthCategoryTrends({
    int monthsCount = 6,
    String? accountId,
    String? userId,
    DateTime? startDate,
    DateTime? endDate,
    String? currencyCode,
  }) async => [
    {
      'type': 'income',
      'categoryName': 'Salary',
      'categoryColor': '#10B981',
      'categoryIcon': 'attach_money',
      'amount': 300000.0,
    },
    {
      'type': 'expense',
      'categoryName': 'Groceries',
      'categoryColor': '#EF4444',
      'categoryIcon': 'shopping_cart',
      'amount': 120000.0,
    },
  ];

  @override
  Future<List<TransactionModel>> getTransactions({
    String? accountId,
    String? userId,
    String? currencyCode,
    String? type,
    String? categoryId,
    DateTime? startDate,
    DateTime? endDate,
    String? searchQuery,
    String sortBy = 'date_desc',
    int? limit,
    int? offset,
  }) async => _transactions.where((transaction) {
    return (type == null || type == 'all' || transaction.type == type) &&
        (categoryId == null || transaction.categoryId == categoryId) &&
        (startDate == null || !transaction.date.isBefore(startDate)) &&
        (endDate == null || !transaction.date.isAfter(endDate));
  }).toList();
}

Widget _readyReportScope(
  TransactionRepository repository, {
  required Widget child,
}) {
  return ProviderScope(
    overrides: [
      accountProvider.overrideWith(_ReadyAccountNotifier.new),
      budgetProvider.overrideWith(_ReadyBudgetNotifier.new),
      categoryManagementProvider.overrideWith(_ReadyCategoryNotifier.new),
      investmentProvider.overrideWith(_ReadyInvestmentNotifier.new),
      settingsProvider.overrideWith(_ReadySettingsNotifier.new),
      transactionProvider.overrideWith(_ReadyTransactionNotifier.new),
      authProvider.overrideWith(_ReadyAuthNotifier.new),
      transactionRepositoryProvider.overrideWithValue(repository),
    ],
    child: child,
  );
}

class _ReadyAccountNotifier extends AccountNotifier {
  @override
  AccountState build() => const AccountState();
}

class _ReadyBudgetNotifier extends BudgetNotifier {
  @override
  BudgetState build() => BudgetState(selectedMonth: DateTime.now());
}

class _ReadyCategoryNotifier extends CategoryManagementNotifier {
  @override
  CategoryManagementState build() => const CategoryManagementState();
}

class _ReadyInvestmentNotifier extends InvestmentNotifier {
  @override
  InvestmentState build() => const InvestmentState();
}

class _ReadySettingsNotifier extends SettingsNotifier {
  @override
  SettingsState build() => const SettingsState();
}

class _ReadyTransactionNotifier extends TransactionNotifier {
  @override
  TransactionState build() => const TransactionState();
}

class _ReadyAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(isInitializing: false);
}
