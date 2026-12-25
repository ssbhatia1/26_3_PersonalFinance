import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/database/app_database.dart';
import '../../core/sync/backend_session_storage.dart';
import '../../core/sync/sync_outbox_repository.dart';
import '../../features/accounts/data/repositories/account_repository.dart';
import '../../features/attachments/data/repositories/attachment_repository.dart';
import '../../features/authentication/data/repositories/auth_repository.dart';
import '../../features/authentication/data/session_token_storage.dart';
import '../../features/budgets/data/repositories/budget_repository.dart';
import '../../features/categories/data/repositories/category_repository.dart';
import '../../features/financial_goals/data/repositories/goal_repository.dart';
import '../../features/investments/data/repositories/investment_repository.dart';
import '../../features/loans/data/repositories/loan_repository.dart';
import '../../features/recurring_transactions/data/repositories/recurring_repository.dart';
import '../../features/settings/data/repositories/settings_repository.dart';
import '../../features/transactions/data/repositories/transaction_repository.dart';
import '../../features/tax_planning/data/repositories/tax_planning_repository.dart';
import '../../features/household/data/repositories/household_repository.dart';
import '../../features/automation_rules/data/repositories/automation_rule_repository.dart';
import '../../features/support_services/data/repositories/support_repository.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  return AppDatabase.instance;
});

final syncOutboxRepositoryProvider = Provider<SyncOutboxRepository>((ref) {
  return const SyncOutboxRepository();
});

final accountRepositoryProvider = Provider<AccountRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final syncOutbox = ref.watch(syncOutboxRepositoryProvider);
  return AccountRepository(db, syncOutbox);
});

final transactionRepositoryProvider = Provider<TransactionRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final syncOutbox = ref.watch(syncOutboxRepositoryProvider);
  return TransactionRepository(db, syncOutbox);
});

final categoryRepositoryProvider = Provider<CategoryRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final syncOutbox = ref.watch(syncOutboxRepositoryProvider);
  return CategoryRepository(db, syncOutbox);
});

final budgetRepositoryProvider = Provider<BudgetRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return BudgetRepository(db);
});

final recurringRepositoryProvider = Provider<RecurringRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final txRepo = ref.watch(transactionRepositoryProvider);
  return RecurringRepository(db, txRepo);
});

final loanRepositoryProvider = Provider<LoanRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final txRepo = ref.watch(transactionRepositoryProvider);
  return LoanRepository(db, txRepo);
});

final goalRepositoryProvider = Provider<GoalRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final txRepo = ref.watch(transactionRepositoryProvider);
  return GoalRepository(db, txRepo);
});

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final txRepo = ref.watch(transactionRepositoryProvider);
  return SettingsRepository(db, txRepo);
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final sessionTokens = ref.watch(sessionTokenStorageProvider);
  return AuthRepository(db, sessionTokenStorage: sessionTokens);
});

final sessionTokenStorageProvider = Provider<SessionTokenStorage>((ref) {
  return const SecureSessionTokenStorage();
});

final backendSessionStorageProvider = Provider<BackendSessionStorage>((ref) {
  return const SecureBackendSessionStorage();
});

final attachmentRepositoryProvider = Provider<AttachmentRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return AttachmentRepository(db);
});

final investmentRepositoryProvider = Provider<InvestmentRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return InvestmentRepository(db);
});

final taxPlanningRepositoryProvider = Provider<TaxPlanningRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return TaxPlanningRepository(db);
});

final householdRepositoryProvider = Provider<HouseholdRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return HouseholdRepository(db);
});

final automationRuleRepositoryProvider = Provider<AutomationRuleRepository>((
  ref,
) {
  final db = ref.watch(appDatabaseProvider);
  return AutomationRuleRepository(db);
});

final supportRepositoryProvider = Provider<SupportRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return SupportRepository(db);
});
