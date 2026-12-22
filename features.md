# Personal Finance Management System — Features & Implementation Status Directory

| Metadata | Details |
|---|---|
| **Package** | `personal_finance` (`1.0.0+1` in `pubspec.yaml`) |
| **Architecture** | Offline-First, Local SQLite Database (`AppDatabase` v9), Riverpod (`flutter_riverpod` v3) |
| **Platform Targets** | Mobile & Desktop (`android/`, `ios/`, `windows/`, `linux/`, `macos/`); Web (`web/`) is **not supported** by current `dart:io` SQLite setup |
| **Runtime / Test Status** | `NEEDS VERIFICATION` (Flutter/Dart CLI not installed in audit environment; see [docs/08_Test_Execution_Performance_Report.md](docs/08_Test_Execution_Performance_Report.md)) |
| **Repository Branch** | `trupti` |

---

## 1. Feature Architecture Overview

```mermaid
graph TD
    App["Personal Finance App (Flutter + Riverpod)"] --> Dash["Dashboard & KPIs"]
    App --> Ledger["Transaction Engine & Ledger"]
    App --> Acc["Account Management & Reconciliation"]
    App --> Reports["Reports & Analytics"]
    App --> Budgets["Budget Management & Strategies"]
    App --> Loans["Loans & Debt Tracking"]
    App --> Inv["Investment Portfolio"]
    App --> Recurring["Recurring & Scheduled Payments"]
    App --> Goals["Financial Goals"]
    App --> DataMgr["CSV / PDF / JSON Export & Backup"]
    App --> Auth["Local Auth & Profile Settings"]
    App --> Theme["Design System & Onboarding"]
    App -.->|"PLANNED"| Sync["Optional Multi-Device Sync & Backend API"]
```

---

## 2. Implementation Status Summary by Classification

### 2.1 `IMPLEMENTED` (Source Code & Wiring Verified)

- **Dashboard & Financial Overview** ([dashboard_screen.dart](frontend/lib/features/dashboard/presentation/screens/dashboard_screen.dart)): Multi-period filter (`Last 6 Months`, `This Month`, `Last 30 Days`, `This Year`), 3 KPI summary cards (`Total Assets`, `Total Liabilities`, `Net Worth`), and 6 visual overview cards (`NetWorthGrowthCard`, `IncomeVsExpenseDonutCard`, `BudgetProgressCard`, `InvestmentPortfolioCard`, `FinancialRunwayCard`, `SavingsGoalCard`) rendered via `fl_chart`.
- **Transaction Engine & Ledger** ([transactions_screen.dart](frontend/lib/features/transactions/presentation/screens/transactions_screen.dart), [transaction_form_screen.dart](frontend/lib/features/transactions/presentation/screens/transaction_form_screen.dart), [transaction_repository.dart](frontend/lib/features/transactions/data/repositories/transaction_repository.dart)):
  - Atomic `Expense`, `Income`, `Transfer`, and `Adjustment` persistence inside `db.transaction` with automatic balance updates, reversal on edit/delete, `audit_logs` entries, and linked goal synchronization (`_syncLinkedGoals`).
  - Transfers isolated from income/expense summaries.
  - Real-time search, type chips, date-range picker, and local file attachments ([attachment_repository.dart](frontend/lib/features/attachments/data/repositories/attachment_repository.dart), [attachment_preview_dialog.dart](frontend/lib/features/attachments/presentation/widgets/attachment_preview_dialog.dart)) with zoom/rotate preview and SHA-256 checksums.
- **Account & Portfolio Management** ([accounts_screen.dart](frontend/lib/features/accounts/presentation/screens/accounts_screen.dart), [account_detail_screen.dart](frontend/lib/features/accounts/presentation/screens/account_detail_screen.dart), [account_repository.dart](frontend/lib/features/accounts/data/repositories/account_repository.dart)):
  - 15 account types (`Bank Account`, `Savings Account`, `Current Account`, `Salary Account`, `Cash`, `Credit Card`, `Debit Card`, `UPI / Digital Wallet`, `Fixed Deposit`, `Recurring Deposit`, `Investment Account`, `Loan Account`, `Money Lent`, `Money Borrowed`, `Other`).
  - 4-tab `AccountDetailScreen` (Transactions, Spending Details, Adjustments History, Settings & Danger Zone).
  - Manual balance reconciliation (`AccountAdjustmentDialog`), soft-deletion with paired transfer reversal (`DeleteAccountDialog`), and internal cryptographic surrogate tokenization (`account_token` + `sensitive_tokens`). *(Note: UI token pills and Rotate Token buttons were removed in commit `1205c5f`.)*
- **Categories Management** ([categories_screen.dart](frontend/lib/features/categories/presentation/screens/categories_screen.dart), [category_repository.dart](frontend/lib/features/categories/data/repositories/category_repository.dart)): Seeded default categories (6 income, 12 expense, 1 transfer) plus custom category CRUD with transaction reference count warnings.
- **Investment Portfolio** ([investments_screen.dart](frontend/lib/features/investments/presentation/screens/investments_screen.dart), [investment_repository.dart](frontend/lib/features/investments/data/repositories/investment_repository.dart)): Tracks `FD`, `RD`, `Mutual Funds`, `Stocks`, `Bonds`, and `Other` with invested vs current value, P/L %, expected returns, maturity tracking, CAGR, and optional account deduction.
- **Financial Goals** ([goals_screen.dart](frontend/lib/features/financial_goals/presentation/screens/goals_screen.dart), [goal_repository.dart](frontend/lib/features/financial_goals/data/repositories/goal_repository.dart)): Milestone progress tracking, linked savings account auto-sync, and 1-tap `Contribute` / `Withdraw` generating corresponding transfer or expense/income transactions.
- **PDF Statement Export** ([pdf_exporter.dart](frontend/lib/core/utils/pdf_exporter.dart), [export_data_dialog.dart](frontend/lib/features/backup_restore/presentation/widgets/export_data_dialog.dart)): Multi-page A4 PDF statement (KPIs, accounts, goals, up to 300 transactions) with preview and file save.
- **Design System, Theming & Onboarding** ([app_theme.dart](frontend/lib/app/theme/app_theme.dart), [splash_screen.dart](frontend/lib/features/authentication/presentation/screens/splash_screen.dart), [tutorial_screen.dart](frontend/lib/features/authentication/presentation/screens/tutorial_screen.dart), [responsive_scaffold.dart](frontend/lib/core/widgets/responsive_scaffold.dart)): Light default theme, Dark/System modes, adaptive splash screen, 5-step tutorial, and desktop `NavigationRail` / mobile `NavigationBar` layouts.
- **User Profile & Local Auth Basics** ([auth_screen.dart](frontend/lib/features/authentication/presentation/screens/auth_screen.dart), [profile_settings_screen.dart](frontend/lib/features/profile/presentation/screens/profile_settings_screen.dart), [auth_repository.dart](frontend/lib/features/authentication/data/repositories/auth_repository.dart)): Local registration, login, 30-day session persistence, profile editing, password change, gateway backup restore on login, and empty initial login fields. *(See security caveats in `PARTIALLY IMPLEMENTED` and [docs/07_Security_RBAC_Documentation.md](docs/07_Security_RBAC_Documentation.md).)*

### 2.2 `PARTIALLY IMPLEMENTED` (Implemented with Gaps, Bugs, or Missing Controls)

- **User Data Isolation & Multi-User Support**: `accounts` enforces `user_id` isolation, and `TransactionNotifier` passes `userId`; however, `budgets` has no `user_id` column, and `ReportsScreen`, `SettingsRepository.exportTransactionsCsv()`, unlinked `financial_goals`, and `RecurringRepository` payment-record queries do not filter by `userId` (`AUD-02`, `AUD-10`).
- **Backup & Restore (`.json` / `.csv`)** ([settings_repository.dart](frontend/lib/features/settings/data/repositories/settings_repository.dart)):
  - Full JSON export/import and CSV export/import exist, **but** JSON backup exports raw `users` credentials (`password_hash`, `salt`, `reset_token`) in plaintext (`SEC-P1-04`), does not bundle physical attachment files (`AUD-18`), and `importBackupJson()` contains column-mapping defects for `investments` and `financial_goals` (`AUD-08`).
- **Authentication & Password Recovery Security** ([crypto_utils.dart](frontend/lib/core/services/crypto_utils.dart), [auth_repository.dart](frontend/lib/features/authentication/data/repositories/auth_repository.dart)):
  - New password hashes use PBKDF2-HMAC-SHA256 with 600,000 iterations and constant-time comparison; legacy hashes are upgraded on successful login. Session tokens use platform secure storage and are hashed in SQLite. Remaining gaps include the UI-exposed local reset code (`SEC-P1-03`) and automatic `demouser`/`demo123` seeding (`SEC-P1-05`).
- **Budget Management** ([budgets_screen.dart](frontend/lib/features/budgets/presentation/screens/budgets_screen.dart), [budget_repository.dart](frontend/lib/features/budgets/data/repositories/budget_repository.dart)): Category & overall budgets, recurring auto-renewal, history tab, and strategy helper (`50/30/20`, `Zero-Based`, `Pay Yourself First`, `Envelope`, `Custom`) are implemented, but lack `user_id` isolation and `account`-scoped budget SQL filtering.
- **Loans & Repayments** ([loans_screen.dart](frontend/lib/features/loans/presentation/screens/loans_screen.dart), [loan_repository.dart](frontend/lib/features/loans/data/repositories/loan_repository.dart)): Borrowed/lent tracking and principal/interest repayment splitting are implemented, but `recordLoanRepayment()` executes DB updates across non-atomic separate calls (`AUD-07`).
- **Recurring & Scheduled Payments** ([recurring_screen.dart](frontend/lib/features/recurring_transactions/presentation/screens/recurring_screen.dart), [recurring_repository.dart](frontend/lib/features/recurring_transactions/data/repositories/recurring_repository.dart)): Schedule rules, due processing on dashboard load, flexible payments, skip/fail, and undo exist, but `undoPayment()` uses nested `db.transaction` calls (`AUD-09`) and payment record queries lack `userId` isolation.
- **Reports & Analytics** ([reports_screen.dart](frontend/lib/features/reports/presentation/screens/reports_screen.dart)): 5-tab cockpit with zero dummy fallback data and `All Time` dynamic earliest-date resolution is implemented, but omits `userId` scoping and loads filtered records without SQL pagination (`LIMIT`/`OFFSET`).
- **Multi-Currency Support** ([account_form_dialog.dart](frontend/lib/features/accounts/presentation/widgets/account_form_dialog.dart), [currency_formatter.dart](frontend/lib/core/utils/currency_formatter.dart)): Accounts store per-account currency codes (10 options), but display formatting uses a single global symbol (`₹`, `$`, `€`, `£`, `¥`) with no conversion rates (`AUD-11`).
- **Daily Reminder** ([reminder_provider.dart](frontend/lib/features/settings/presentation/providers/reminder_provider.dart), [settings_screen.dart](frontend/lib/features/settings/presentation/screens/settings_screen.dart)): Saves enabled toggle and time in `settings`, but **no OS notification scheduling package is integrated**.

### 2.3 `PLANNED` (Target Architecture / Future Roadmap)

- **Optional Multi-Device Cloud Synchronization** ([docs/06_Offline_Synchronization_Documentation.md](docs/06_Offline_Synchronization_Documentation.md)): Same-user sync via `sync_outbox`, server revisions, conflict resolution, and attachment object storage.
- **Backend REST API & Cloud Database** ([docs/04_API_Documentation_OpenAPI.md](docs/04_API_Documentation_OpenAPI.md)): Auth/device endpoints, financial entity sync APIs, PostgreSQL store.
- **Canonical Minor-Unit Money Representation**: Migrating `REAL`/`double` amounts to integer minor units for sync accuracy (`AUD-03`, `AUD-16`).
- **Future Enhancements from `prd.md`**: Bank statement auto-sync / Open Banking, receipt OCR, AI categorization, anomaly detection, and shared family finances.

### 2.4 `NOT IMPLEMENTED` (Claimed in PRD or Prior Docs, Absent from Source)

- **Biometric Authentication (`local_auth`)** — absent from `pubspec.yaml` and `lib/`.
- **4-Digit PIN Lock & Inactivity Auto-Timeout** — absent from `pubspec.yaml` and `lib/`.
- **SQLite Database Encryption at Rest (`sqlcipher_flutter_libs`)** — database is unencrypted plaintext SQLite.
- **Encrypted Backup Files** — backups are plaintext `.json`.
- **Local OS Notifications (`flutter_local_notifications`) & Background Scheduler (`workmanager`)** — absent from `pubspec.yaml`; recurring catch-up runs only on `DashboardScreen` init.
- **Flutter Web Support** — incompatible with `dart:io` and `sqflite_common_ffi` in `AppDatabase`.
- **Excel (`.xlsx`) Import/Export** — only CSV, JSON, and PDF are implemented.
- **Soft-Delete Restore ("Trash") UI & Dedicated Statement Reconciliation Workflow** — `is_reconciled` flag exists only on balance adjustments (`AccountRepository.adjustAccountBalance`).

### 2.5 `NEEDS VERIFICATION` (Source Exists, Execution Unverified)

- **All 20 Automated Test Files (124 declared tests)** in `test/` — Flutter/Dart SDK unavailable in inspection environment.
- **Static Analysis (`dart analyze --fatal-warnings`)** — not re-executed during this audit.
- **Platform Release Builds** (`windows/`, `linux/`, `macos/`, `android/`, `ios/`) — CI workflows exist in `.github/workflows/release.yml`, but build outputs and runtime execution are unverified; Android release build uses debug signing.
- **Query Performance Target (`< ~300ms`)** — not benchmarked.

---

## 3. Module-Wise Feature & File Matrix

| # | Module | Status | Primary UI Files | Providers & Repositories |
|---:|---|---|---|---|
| **1** | **Dashboard & KPIs** | `IMPLEMENTED` | [dashboard_screen.dart](frontend/lib/features/dashboard/presentation/screens/dashboard_screen.dart), `rontend/lib/features/dashboard/presentation/widgets/` | `account_provider.dart`, `transaction_provider.dart`, `budget_provider.dart`, `investment_provider.dart`, `goal_provider.dart` |
| **2** | **Transactions & Attachments** | `IMPLEMENTED` | [transactions_screen.dart](frontend/lib/features/transactions/presentation/screens/transactions_screen.dart), [transaction_form_screen.dart](frontend/lib/features/transactions/presentation/screens/transaction_form_screen.dart) | [transaction_repository.dart](frontend/lib/features/transactions/data/repositories/transaction_repository.dart), [attachment_repository.dart](frontend/lib/features/attachments/data/repositories/attachment_repository.dart) |
| **3** | **Accounts & Reconciliation** | `IMPLEMENTED` | [accounts_screen.dart](frontend/lib/features/accounts/presentation/screens/accounts_screen.dart), [account_detail_screen.dart](frontend/lib/features/accounts/presentation/screens/account_detail_screen.dart), [account_adjustment_dialog.dart](frontend/lib/features/accounts/presentation/widgets/account_adjustment_dialog.dart) | [account_repository.dart](frontend/lib/features/accounts/data/repositories/account_repository.dart), `account_provider.dart`, `account_detail_provider.dart` |
| **4** | **Categories** | `IMPLEMENTED` | [categories_screen.dart](frontend/lib/features/categories/presentation/screens/categories_screen.dart) | [category_repository.dart](frontend/lib/features/categories/data/repositories/category_repository.dart), `category_provider.dart` |
| **5** | **Reports & Analytics** | `PARTIALLY IMPLEMENTED` | [reports_screen.dart](frontend/lib/features/reports/presentation/screens/reports_screen.dart), [runway_estimation_chart.dart](frontend/lib/features/reports/presentation/widgets/runway_estimation_chart.dart) | [transaction_repository.dart](frontend/lib/features/transactions/data/repositories/transaction_repository.dart), `report.dart` |
| **6** | **Budgets & Strategies** | `PARTIALLY IMPLEMENTED` | [budgets_screen.dart](frontend/lib/features/budgets/presentation/screens/budgets_screen.dart), [budget_detail_screen.dart](frontend/lib/features/budgets/presentation/screens/budget_detail_screen.dart) | [budget_repository.dart](frontend/lib/features/budgets/data/repositories/budget_repository.dart), `budget_provider.dart`, `budget_strategy.dart` |
| **7** | **Loans & Repayments** | `PARTIALLY IMPLEMENTED` | [loans_screen.dart](frontend/lib/features/loans/presentation/screens/loans_screen.dart), [loan_repayment_dialog.dart](frontend/lib/features/loans/presentation/widgets/loan_repayment_dialog.dart) | [loan_repository.dart](frontend/lib/features/loans/data/repositories/loan_repository.dart), `loan_provider.dart` |
| **8** | **Investments** | `IMPLEMENTED` | [investments_screen.dart](frontend/lib/features/investments/presentation/screens/investments_screen.dart), [investment_form_dialog.dart](frontend/lib/features/investments/presentation/widgets/investment_form_dialog.dart) | [investment_repository.dart](frontend/lib/features/investments/data/repositories/investment_repository.dart), `investment_provider.dart` |
| **9** | **Recurring & Payments** | `PARTIALLY IMPLEMENTED` | [recurring_screen.dart](frontend/lib/features/recurring_transactions/presentation/screens/recurring_screen.dart), [flexible_payment_dialog.dart](frontend/lib/features/recurring_transactions/presentation/widgets/flexible_payment_dialog.dart) | [recurring_repository.dart](frontend/lib/features/recurring_transactions/data/repositories/recurring_repository.dart), `recurring_provider.dart` |
| **10** | **Financial Goals** | `PARTIALLY IMPLEMENTED` | [goals_screen.dart](frontend/lib/features/financial_goals/presentation/screens/goals_screen.dart), [goal_form_dialog.dart](frontend/lib/features/financial_goals/presentation/widgets/goal_form_dialog.dart) | [goal_repository.dart](frontend/lib/features/financial_goals/data/repositories/goal_repository.dart), `goal_provider.dart` |
| **11** | **Export, Import & Backup** | `PARTIALLY IMPLEMENTED` | [export_data_dialog.dart](frontend/lib/features/backup_restore/presentation/widgets/export_data_dialog.dart), [settings_screen.dart](frontend/lib/features/settings/presentation/screens/settings_screen.dart) | [settings_repository.dart](frontend/lib/features/settings/data/repositories/settings_repository.dart), [pdf_exporter.dart](frontend/lib/core/utils/pdf_exporter.dart) |
| **12** | **Auth, Sessions & Profile** | `PARTIALLY IMPLEMENTED` | [auth_screen.dart](frontend/lib/features/authentication/presentation/screens/auth_screen.dart), [profile_settings_screen.dart](frontend/lib/features/profile/presentation/screens/profile_settings_screen.dart) | [auth_repository.dart](frontend/lib/features/authentication/data/repositories/auth_repository.dart), [crypto_utils.dart](frontend/lib/core/services/crypto_utils.dart), `auth_provider.dart` |
| **13** | **Theming & Onboarding** | `IMPLEMENTED` | [splash_screen.dart](frontend/lib/features/authentication/presentation/screens/splash_screen.dart), [tutorial_screen.dart](frontend/lib/features/authentication/presentation/screens/tutorial_screen.dart) | `app_theme.dart`, `onboarding_provider.dart`, `settings_provider.dart` |
| **14** | **PIN / Biometrics / SQLCipher** | `NOT IMPLEMENTED` | None | None |
| **15** | **OS Daily Reminders** | `PARTIALLY IMPLEMENTED` | [settings_screen.dart](frontend/lib/features/settings/presentation/screens/settings_screen.dart) | `reminder_provider.dart` (DB preference only) |
| **16** | **Cloud Sync & REST API** | `PLANNED` | None | None |

---

## 4. Authoritative Project Documentation

For full technical specifications, database ER diagrams, security findings, deployment guides, and audit status, see [docs/README.md](docs/README.md).
