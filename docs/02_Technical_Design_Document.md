# 02 - Technical Design Document

| Metadata | Details |
|---|---|
| **Document ID** | TDD-002 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Version** | 1.0 |
| **Document Status** | Complete (Static Inspection) |
| **Review Status** | Pending Stakeholder Review |
| **Repository Branch** | `trupti` |
| **Target Stack** | Flutter, Dart `^3.12.2`, Riverpod `^3.4.3`, SQLite (`sqflite` / `sqflite_common_ffi`) |

---

## 1. Purpose

This document details the verified source-level technical design of the `personal_finance` Flutter application, covering directory structure, Riverpod state management, repositories, domain models, financial accounting logic, validation, error handling, and technical risks.

---

## 2. Flutter Application Structure (`lib/`)

The codebase contains **109 Dart files** organized into four top-level directories:

| Directory | File Count | Responsibility |
|---|---:|---|
| `lib/main.dart` | 1 | Entry point, DB initialization, `PersonalFinanceApp`, `AppEntryGate` |
| `lib/core/` | 13 | Theme (`app_colors.dart`, `app_theme.dart`), SQLite (`app_database.dart`, `database_tables.dart`, `seed_data.dart`), security (`crypto_utils.dart`), utilities (`currency_formatter.dart`, `date_formatter.dart`, `file_launcher.dart`, `pdf_exporter.dart`), shared widgets (`app_logo.dart`, `responsive_scaffold.dart`, `tracer_chart.dart`) |
| `lib/data/models/` | 17 | Data models for accounts, adjustments, attachments, audit logs, budgets, budget strategies, categories, goals, investments, loans, loan repayments, payment records, recurring rules, reports, transactions, users, user sessions |
| `lib/data/repositories/` | 11 | SQLite persistence and business rules per domain |
| `lib/providers/` | 15 | Riverpod dependency injection, state classes, `Notifier`s, and `FutureProvider`s |
| `lib/ui/` | 52 | Feature screens, modal forms, dialogs, and `fl_chart` dashboard/report widgets |

---

## 3. Riverpod State Management Design

The application uses **Riverpod v3** (`flutter_riverpod: ^3.4.3`) with `NotifierProvider`, `NotifierProvider.family`, `FutureProvider`, `FutureProvider.family`, and `Provider`.

### Dependency Injection (`lib/providers/database_provider.dart`)

| Provider | Type | Provided Instance |
|---|---|---|
| `appDatabaseProvider` | `Provider<AppDatabase>` | `AppDatabase.instance` (overridden in widget tests with `AppDatabase.inMemory()`) |
| `accountRepositoryProvider` | `Provider<AccountRepository>` | `AccountRepository(db)` |
| `transactionRepositoryProvider` | `Provider<TransactionRepository>` | `TransactionRepository(db)` |
| `categoryRepositoryProvider` | `Provider<CategoryRepository>` | `CategoryRepository(db)` |
| `budgetRepositoryProvider` | `Provider<BudgetRepository>` | `BudgetRepository(db)` |
| `recurringRepositoryProvider` | `Provider<RecurringRepository>` | `RecurringRepository(db, txRepo)` |
| `loanRepositoryProvider` | `Provider<LoanRepository>` | `LoanRepository(db, txRepo)` |
| `goalRepositoryProvider` | `Provider<GoalRepository>` | `GoalRepository(db)` |
| `settingsRepositoryProvider` | `Provider<SettingsRepository>` | `SettingsRepository(db, txRepo)` |
| `authRepositoryProvider` | `Provider<AuthRepository>` | `AuthRepository(db)` |
| `attachmentRepositoryProvider` | `Provider<AttachmentRepository>` | `AttachmentRepository(db)` |
| `investmentRepositoryProvider` | `Provider<InvestmentRepository>` | `InvestmentRepository(db)` |

### State Providers Inventory

| Provider | File | State Type | Key Behaviors |
|---|---|---|---|
| `authProvider` | `auth_provider.dart` | `AuthState` | Restores session via `Future.microtask(initAuth)`, handles login/register/reset/profile/password, triggers `_syncUserFinancialData(user)` on auth and `_resetFinancialData()` on logout. |
| `accountProvider` | `account_provider.dart` | `AccountState` | Loads tokenized user-scoped accounts and `netWorthSummary`; supports add, update, soft delete, token rotation, and balance adjustment. |
| `accountDetailProvider` | `account_detail_provider.dart` | `NotifierProvider.family(..., String)` | Per-account transactions, filtering/sorting, credit/debit impact, spending summary, and period trends (`daily`, `weekly`, `monthly`, `yearly`). |
| `transactionProvider` | `transaction_provider.dart` | `TransactionState` | Manages current-month default filter, cash flow summary, category spending, and reloads `accountProvider` & `goalProvider` after mutations. |
| `allTransactionsProvider` | `transaction_provider.dart` | `FutureProvider<List<TransactionModel>>` | Watches `transactionProvider` and `authProvider`; loads full historical transactions for multi-month charts. |
| `categoryManagementProvider` & `categoriesProvider` | `category_provider.dart` | `CategoryManagementState` / `FutureProvider.family` | Manages income, expense, and transfer categories; invalidates `categoriesProvider` on CRUD. |
| `budgetProvider` | `budget_provider.dart` | `BudgetState` | Listens to `transactionProvider` to auto-reload; runs `checkAndRenewRecurringBudgets()`; computes `BudgetStrategyType` bucket allocation (`50/30/20`, `Zero-Based`, `Pay Yourself First`, `Envelope`, `Custom`) and compliance score. |
| `loanProvider` & `loanRepaymentsProvider` | `loan_provider.dart` | `LoanState` / `FutureProvider.family` | Tracks active/closed borrowed and lent loans; coordinates repayments across `LoanRepository`, `AccountNotifier`, and `TransactionNotifier`. |
| `investmentProvider` & `investmentSummaryProvider` | `investment_provider.dart` | `InvestmentState` / `Provider<Map>` | Loads investments; optionally deducts invested amount via `adjustAccountBalance()`; computes P/L and CAGR. |
| `goalProvider` | `goal_provider.dart` | `AsyncValue<List<FinancialGoal>>` | Loads goals, handles contributions/withdrawals with optional inter-account transfers or expense/income entries. |
| `recurringProvider`, `upcomingPaymentsProvider`, `paymentRecordsProvider`, `paymentAnalyticsProvider` | `recurring_provider.dart` | `AsyncValue<List<RecurringTransaction>>` & `FutureProvider`s | Processes due schedules, executes/skips/fails/undoes `PaymentRecordModel` entries, invalidates derived analytics providers. |
| `settingsProvider` | `settings_provider.dart` | `SettingsState` | Persists currency symbol and `ThemeMode` in SQLite `settings`; drives CSV/JSON export & import and `clearAllData()`. |
| `onboardingProvider` | `onboarding_provider.dart` | `OnboardingState` | Persists `has_seen_onboarding` in SQLite `settings`. |
| `reminderProvider` | `reminder_provider.dart` | `ReminderState` | Persists `daily_reminder_enabled`, `daily_reminder_time`, `daily_reminder_prompted` in SQLite `settings` (UI preference only; no OS notification scheduler wired). |
| `attachmentControllerProvider` & `transactionAttachmentsProvider` | `attachment_provider.dart` | `AttachmentController` / `FutureProvider.family` | Copies files to local storage, removes physical files, refreshes transaction attachment counts. |

---

## 4. Repository & Data-Access Design

Repositories encapsulate raw SQL (`sqflite` `Database` / `DatabaseExecutor`) and map rows via `Model.fromMap()` and `model.toMap()`.

### Financial Transaction Processing (`TransactionRepository`)

1. **Validation (`_validateTransaction`)**:
   - Rejects `tx.amount <= 0` with `ArgumentError`.
   - For `transfer`: requires non-empty `destinationAccountId` and `sourceAccountId != destinationAccountId`.
2. **Atomic Creation (`createTransaction`)**:
   - Runs inside `db.transaction((txn) async { ... })`.
   - `_applyBalanceDelta(txn, tx, isReversal: false)`:
     - `income`: `current_balance = current_balance + amount` on `sourceAccountId`.
     - `expense`: `current_balance = current_balance - amount` on `sourceAccountId`.
     - `transfer`: subtracts `amount` from `sourceAccountId` and adds `amount` to `destinationAccountId`.
     - Calls `_syncLinkedGoals(txn, accountId)` to update `financial_goals.current_amount` and `is_completed` for any goal linked to the modified account(s).
   - Inserts transaction row (`ConflictAlgorithm.fail`).
   - Inserts `CREATE` row into `audit_logs`.
3. **Atomic Update (`updateTransaction`)**:
   - Fetches existing row, reverses old balance delta (`isReversal: true`), applies new balance delta (`isReversal: false`), updates row, logs `UPDATE` with before/after JSON in `audit_logs`.
4. **Atomic Soft Delete (`deleteTransaction`)**:
   - Fetches active row (`is_deleted = 0`), reverses balance delta, sets `is_deleted = 1`, logs `DELETE` in `audit_logs`.

### Balance Reconciliation (`AccountRepository.adjustAccountBalance`)

- Computes `diff = newBalance - prevBalance`.
- Updates `accounts.current_balance = newBalance`.
- If `diff.abs() >= 0.001`:
  1. Inserts a transaction of `type = 'adjustment'` (`is_reconciled = 1`) **first** so the foreign key constraint passes.
  2. Inserts an `account_adjustments` audit row referencing `transaction_id`.

### Net Worth & Liability Math (`AccountRepository.getNetWorthSummary`)

- **Credit Cards** (`Account.isCreditCard`): `bal.abs()` added to `totalLiabilities`.
- **Loans** (`Account.isLoan`): `Money Lent` (`type` contains `lent`) added to `totalAssets`; other loans/borrowed added to `totalLiabilities`.
- **Standard Accounts**: Positive balance added to `totalAssets` (and bucketed into `totalCash`, `totalBank`, or `totalInvestments`); negative balance (overdraft) added to `totalLiabilities`.
- **Investments Table**: Active non-deleted `investments.current_value` summed into `totalAssets` and `totalInvestments`.
- **Loans Table**: Active `loans.outstanding_balance` summed into `totalLiabilities` (`borrowed`) or `totalAssets` (`lent`).
- **Net Worth**: `totalAssets - totalLiabilities`.

> [!NOTE]
> Because both loan accounts (`accounts` table) and `loans` records (`loans` table) are summed in `getNetWorthSummary()`, linking a `Loan` to an account that already carries a non-zero loan balance can double-count the liability/asset if both carry balances.

---

## 5. Error Handling and Validation

### Observed Patterns

| Area | Validation & Error Handling Behavior | Evidence |
|---|---|---|
| **Auth Forms** | Validates non-empty name, email containing `@` and `.`, username >= 3 chars, password >= 6 chars, matching password confirmation. Repository throws `Exception(...)` mapped to `AuthState.error`. | `auth_screen.dart`, `auth_repository.dart`, `auth_provider.dart` |
| **Transaction Form & Repo** | UI checks `amount > 0`, valid source account, distinct destination account for transfers. Repo enforces `_validateTransaction` throwing `ArgumentError`. | `transaction_form_screen.dart`, `transaction_repository.dart` |
| **Loan Repayment** | UI checks `totalPayment > 0` and `interest <= totalPayment`. | `loan_repayment_dialog.dart` |
| **Delete Account Dialog** | Requires checkbox confirmation and typing exact account name before calling `deleteAccount()`. | `delete_account_dialog.dart` |
| **Database Schema Upgrades** | Uses `try { await db.execute(...); } catch (_) {}` around ~30+ DDL statements in `_upgradeSchema()`, silently swallowing errors. | `app_database.dart` L104–L372 |
| **Silent Catch Blocks** | Several provider/repository paths (`auth_provider.dart`, `settings_repository.dart`, `recurring_repository.dart` L697, `app_database.dart`) catch exceptions without propagating or logging to a user-visible error channel. | Multiple files |

---

## 6. Known Implementation Limitations (Static Audit Findings)

| Finding ID | Severity | File Reference | Technical Issue & Impact | Status |
|---|---|---|---|---|
| **AUD-07** | High | `lib/data/repositories/loan_repository.dart` L126–L264 | `recordLoanRepayment` updates `loans` in one transaction, then calls `_txRepo.createTransaction` and inserts `loan_repayments` outside that transaction. A failure mid-operation leaves loan balance and ledger inconsistent. | `IMPLEMENTED` (Bug Risk) |
| **AUD-08** | High | `lib/data/repositories/settings_repository.dart` L525–L574 | `importBackupJson` checks `invMap['linked_account_id']` (actual column is `account_id`) and `gMap['account_id']` (actual column is `linked_account_id`), and sets `account_id = null` on `NOT NULL` columns (`loans`, `loan_repayments`, `account_adjustments`). | `IMPLEMENTED` (Bug Risk) |
| **AUD-09** | Medium | `lib/data/repositories/recurring_repository.dart` L365–L435 | `undoPayment` opens `db.transaction` and then calls `_transactionRepository.deleteTransaction()`, which opens another `db.transaction` on `AppDatabase`. Nested `db.transaction` in `sqflite` is unsafe/deadlock-prone on non-reentrant factories. | `NEEDS VERIFICATION` |
| **AUD-10** | Medium | `lib/data/repositories/budget_repository.dart`, `lib/ui/reports/reports_screen.dart` | Multi-user isolation gaps: `budgets` has no `user_id`; `ReportsScreen._loadReportData()` and `SettingsRepository.exportTransactionsCsv()` do not pass `userId`. | `PARTIALLY IMPLEMENTED` |
| **AUD-11** | Medium | `lib/data/models/account.dart`, `lib/core/utils/currency_formatter.dart` | Accounts store per-account `currency` (10 options), but `CurrencyFormatter` formats all numbers with one global `settings.currency` symbol without exchange-rate conversion. | `PARTIALLY IMPLEMENTED` |
| **AUD-12** | Low | `analysis_options.yaml` | Analyzer suppresses `deprecated_member_use`, `unnecessary_underscores`, `use_build_context_synchronously`, and disables `avoid_print`. | `IMPLEMENTED` |

---

## 7. Related Documents

- [01 - System Architecture Document](01_System_Architecture_Document.md)
- [03 - Database Documentation & ER Diagram](03_Database_Documentation_ER_Diagram.md)
- [05 - Business Workflow Documentation](05_Business_Workflow_Documentation.md)
- [08 - Test Execution & Performance Report](08_Test_Execution_Performance_Report.md)
