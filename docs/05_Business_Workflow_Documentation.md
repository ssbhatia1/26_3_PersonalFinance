# 05 - Business Workflow Documentation

| Metadata | Details |
|---|---|
| **Document ID** | BWF-005 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Version** | 1.0 |
| **Document Status** | Complete (Static Inspection) |
| **Review Status** | Pending Stakeholder Review |
| **Repository Branch** | `trupti` |

---

## 1. Overview

This document captures the verified end-to-end business workflows implemented in `personal_finance`, tracing each user action from the Flutter UI (`lib/ui/`) through Riverpod state (`lib/providers/`) to SQLite persistence (`lib/data/repositories/`).

---

## 2. User Access, Onboarding & Session Lifecycle

```mermaid
flowchart TD
    Start["App Launch (main.dart)"] --> InitDB["Open SQLite & cleanUntokenizedData()"]
    InitDB --> Splash["SplashScreen (2500ms default)"]
    Splash --> CheckOnboard{"has_seen_onboarding == 'true'?"}
    CheckOnboard -- "No" --> Tutorial["TutorialScreen + Optional Daily Reminder Prompt"]
    Tutorial --> AuthCheck
    CheckOnboard -- "Yes" --> AuthCheck{"authProvider.isAuthenticated?"}
    AuthCheck -- "No (no valid session token)" --> AuthScreen["AuthScreen: Sign In / Create Account / Forgot Password / Load Backup"]
    AuthCheck -- "Yes (valid 30-day session)" --> Home["ResponsiveScaffold (Dashboard)"]
    AuthScreen -->|"Login / Register"| SyncUser["_syncUserFinancialData(user)"]
    SyncUser --> Home
    Home -->|"Logout"| ClearSession["Delete user_sessions row & SharedPreferences token + _resetFinancialData()"]
    ClearSession --> AuthScreen
```

- **Status**: `IMPLEMENTED` (`lib/main.dart`, `lib/providers/auth_provider.dart`, `lib/data/repositories/auth_repository.dart`, `lib/ui/auth/auth_screen.dart`).
- **Gateway Backup Restore**: On the login screen, users can click **Load Backup** to import a `.json` backup prior to signing in; if the backup includes a `users` array, the first user's `username` pre-populates the login field (`auth_screen.dart` L138–L146).
- **Password Recovery**: Offline local-only flow—`requestPasswordReset` generates a 6-digit code valid for 15 minutes and returns it directly in `AuthState.lastResetCode` / `infoMessage` (`auth_provider.dart` L146–L151).

---

## 3. Account Management & Balance Reconciliation

### 3.1 Account Creation & Tokenization (`AccountFormDialog`, `AccountRepository`)

- **Supported Account Types (15)**: `Bank Account`, `Savings Account`, `Current Account`, `Salary Account`, `Cash`, `Credit Card`, `Debit Card`, `UPI / Digital Wallet`, `Fixed Deposit`, `Recurring Deposit`, `Investment Account`, `Loan Account`, `Money Lent`, `Money Borrowed`, `Other`.
- **Surrogate Tokenization**: If a reference/card number is provided, `CryptoUtils.tokenizeSensitiveReference()` creates a masked string (`•••• 1234`) and surrogate token (`tok_<ts>_<hash>`). Otherwise `CryptoUtils.generateAccountToken()` generates `tok_acc_<ts>_<hex>`. Tokens are stored in `accounts.account_token` and `sensitive_tokens`.
- **Token Display Note**: Commit `1205c5f` removed account token badges and rotation buttons from `AccountsScreen` and `AccountDetailScreen`; tokenization now operates internally in repositories.

### 3.2 Balance Adjustment (`AccountAdjustmentDialog`, `AccountRepository.adjustAccountBalance`)

1. User enters target balance, adjustment reason, and timestamp.
2. Within `db.transaction`:
   - `accounts.current_balance` is updated to `newBalance`.
   - If `|newBalance - previousBalance| >= 0.001`:
     - Inserts a `transactions` row with `type = 'adjustment'`, `is_reconciled = 1`, `amount = |diff|`.
     - Inserts an `account_adjustments` row referencing that `transaction_id`.

### 3.3 Account Deletion (`DeleteAccountDialog`, `AccountRepository.deleteAccount`)

1. User must check understanding confirmation and type the exact account name.
2. Inside `db.transaction`:
   - Reverses paired transfer effects on surviving destination/source accounts (`current_balance - amount` or `+ amount`).
   - Soft-deletes linked transactions (`is_deleted = 1`).
   - Deactivates linked `recurring_transactions` (`is_active = 0`), unlinks `financial_goals` (`linked_account_id = NULL`), closes linked `loans` (`status = 'closed'`).
   - Marks account `is_deleted = 1`, `status = 'closed'`, and logs `DELETE` to `audit_logs`.

- **Status**: `IMPLEMENTED`.

---

## 4. Income, Expense, and Transfer Transactions

```mermaid
flowchart LR
    Form["TransactionFormScreen (Expense / Income / Transfer)"] --> Validate{"amount > 0 & valid accounts?"}
    Validate -- "Invalid" --> Err["SnackBar / ArgumentError"]
    Validate -- "Scheduled?" --> Sched["RecurringRepository.createRecurring()"]
    Validate -- "Immediate" --> TxRepo["TransactionRepository.createTransaction()"]
    TxRepo --> DBTx["db.transaction: Update Account Balances + _syncLinkedGoals + Insert Transaction + Insert AuditLog"]
    DBTx --> Att["AttachmentRepository.copyAndSaveAttachment() (if files staged)"]
    Att --> Refresh["Reload accountProvider, transactionProvider, goalProvider, budgetProvider"]
```

- **Accounting Rules (`TransactionRepository._applyBalanceDelta`)**:
  - `income`: Increases `sourceAccountId` balance by `+amount`.
  - `expense`: Decreases `sourceAccountId` balance by `-amount`.
  - `transfer`: Decreases `sourceAccountId` by `-amount` and increases `destinationAccountId` by `+amount`. Transfers are excluded from income/expense totals in `getCashFlowSummary()` and `getMonthlyTrends()`.
- **Editing & Deleting**:
  - `updateTransaction`: Atomically reverses the prior balance delta (`isReversal: true`), applies the new delta (`isReversal: false`), updates the row, and writes `UPDATE` to `audit_logs`.
  - `deleteTransaction`: Atomically reverses the balance delta, sets `is_deleted = 1`, and writes `DELETE` to `audit_logs`.
- **Attachments**: Files are copied into `<dbDir>/attachments/transactions/<transactionId>/` and previewed via `AttachmentPreviewDialog`.
- **Status**: `IMPLEMENTED`.

---

## 5. Categories Management

- Seeded defaults in `SeedData.defaultCategories`: 6 income, 12 expense, 1 transfer (`Account Transfer`).
- Users can create, edit, and delete categories in `CategoriesManagementScreen` (`lib/ui/settings/categories_screen.dart`).
- Prior to deletion, the UI queries `getCategoryTransactionCount` and warns if transactions reference the category (`ON DELETE SET NULL` preserves historical transactions).
- **Status**: `IMPLEMENTED`.

---

## 6. Budget Management & Strategies

- **Scopes**: `category` and `overall` (`database_tables.dart` / `BudgetRepository`). Note: `Budget.scope` lists `'account'` in comments, though `BudgetRepository` SQL handles `'category'` and `'overall'`.
- **Period Types**: `weekly`, `monthly`, `yearly`, `custom`.
- **Auto-Renewal**: `BudgetNotifier.loadBudgets()` calls `BudgetRepository.checkAndRenewRecurringBudgets(selectedMonth)` to clone `is_recurring = 1` budgets into new periods without duplicating existing intervals.
- **Alert Thresholds (`Budget.alertLevel`)**: Normal (`<75%`), Near Limit (`75–89%`), Critical (`90–99%`), Over Budget (`>=100%`).
- **Strategy Allocation (`BudgetStrategyHelper`)**: Supports `50/30/20`, `Zero-Based`, `Pay Yourself First`, `Category Envelopes`, and `Custom Proportional` classification across `Needs`, `Wants`, and `Savings & Debt`, with batch generation via `autoGenerateBudgetsFromStrategy()`.
- **Status**: `PARTIALLY IMPLEMENTED` (Functional per-device, but `budgets` table lacks `user_id` isolation across multiple local user profiles).

---

## 7. Recurring & Scheduled Transactions

1. **Creation**: User creates a schedule (`once`, `daily`, `weekly`, `monthly`, `quarterly`, `yearly`, `custom`) with optional `isFlexibleAmount`. `RecurringRepository.createRecurring()` inserts into `recurring_transactions` and queues an initial `PaymentRecordModel` (`status = 'scheduled'`).
2. **Due Processing**: `DashboardScreen.initState()` calls `recurringProvider.notifier.processDue()` (`RecurringRepository.processDueRecurringTransactions()`):
   - Fixed-amount due records (`due_date <= now`) execute via `executePayment()`, creating a `TransactionModel` (`isRecurringInstanceOf = scheduleId`), marking the payment `'completed'`, advancing `next_execution_date`, and queuing the next `'scheduled'` payment record.
   - Flexible-amount due records transition to `'pending'` for manual user confirmation via `FlexiblePaymentDialog`.
   - Failures during auto-execution transition the record to `'failed'` with `failure_reason`.
3. **Manual Actions**: Pay now, edit amount, skip (`status = 'skipped'`), or undo (`undoPayment()`).
- **Status**: `PARTIALLY IMPLEMENTED` (Core workflow implemented; `getPaymentRecords`, `getUpcomingAndPendingPayments`, and `processDueRecurringTransactions` lack `userId` scoping).

---

## 8. Loans & Repayments

1. **Loan Creation (`LoanFormDialog`, `LoanRepository.createLoan`)**: Records `'borrowed'` (payable) or `'lent'` (receivable) loan linked to an account. If `disburseToAccount` is enabled, records an `income` (borrowed) or `expense` (lent) transaction.
2. **Repayment (`LoanRepaymentDialog`, `LoanRepository.recordLoanRepayment`)**:
   - Splits `paymentAmount` into `principalPortion = paymentAmount - interestAmount` and `interestAmount`.
   - Reduces `outstanding_balance`; closes loan (`status = 'closed'`) when `outstanding_balance <= 0`.
   - Creates ledger `expense` (for borrowed) or `income` (for lent) transaction(s) and inserts a `loan_repayments` record.
- **Status**: `PARTIALLY IMPLEMENTED` (`recordLoanRepayment` splits DB writes across separate transactions; see Finding `AUD-07`).

---

## 9. Financial Goals

- Users create goals with target amount, target date, icon, and optional `linkedAccountId`.
- **Contribute (`GoalRepository.contributeToGoal`)**: Increments `current_amount` (sets `is_completed = 1` when `>= targetAmount`). If `fundingAccountId` is chosen:
  - Different from `linkedAccountId`: creates a `transfer` transaction.
  - Same or no linked account: creates an `expense` transaction.
- **Withdraw (`GoalRepository.withdrawFromGoal`)**: Decrements `current_amount`; creates a `transfer` or `income` transaction if `receivingAccountId` is provided.
- **Auto-Sync**: When any transaction modifies an account linked to a goal, `TransactionRepository._syncLinkedGoals()` updates `current_amount` to match `current_balance`.
- **Status**: `IMPLEMENTED`.

---

## 10. Investments Portfolio

- Supports `Fixed Deposit` (`fd`), `Recurring Deposit` (`rd`), `Mutual Funds` (`mutual_fund`), `Stocks` (`stock`), `Bonds` (`bond`), and `Other Investment` (`other`).
- Tracks `investedAmount`, `currentValue`, `expectedReturnRate`, `startDate`, `maturityDate`, `maturityAmount`, and computes P/L, P/L %, expected returns, holding period, and CAGR (`Investment` model).
- Creating an investment with `deductFromAccount = true` calls `AccountNotifier.adjustAccountBalance()` (`InvestmentNotifier.createInvestment` L66).
- **Status**: `IMPLEMENTED`.

---

## 11. Reports, Analytics & Exports

- **ReportsScreen (5 Tabs)**:
  1. *Visual Graphs (Grid)*: 10-card analytics cockpit + KPI bar.
  2. *Runway & Cash Flow*: `FinancialRunwayCard`, `RunwayEstimationChart`, `CashFlowLineChart`, `FinancialFunnelChart`, averages table.
  3. *Category Breakdowns*: 4-way toggle (`Expenses`, `Income`, `Compare`, `Flows`).
  4. *Historical Trends*: `NetWorthGrowthCard`, `InvestmentPortfolioCard`, `MonthlyStackedBarChart`, 5-column trend table.
  5. *Filtered Records*: Paginated audit table (5/10/20/50/100 rows) + CSV export.
- **Exports (`ExportDataDialog`, `PdfExporter`, `SettingsRepository`)**:
  - **PDF Report**: Multi-page A4 statement (up to 300 transactions) saved via `FilePicker.saveFile` or Documents fallback.
  - **CSV Export/Import**: Dynamic header detection on import; filtered transaction export.
  - **JSON Backup/Restore**: Full snapshot across 14 JSON sections.
- **Status**: `PARTIALLY IMPLEMENTED` (`ReportsScreen` and `exportTransactionsCsv` omit `userId` filtering; JSON restore has schema mapping defects documented in `AUD-08`).

---

## 12. Settings, Reminders & Data Management

- **Currency Symbol**: Global display symbol (`₹`, `$`, `€`, `£`, `¥`).
- **Theme Mode**: `Light` (default), `Dark`, `System`.
- **Daily Reminder**: Persists toggle and `TimeOfDay` in `settings` table; **no OS local notification delivery is implemented**.
- **Clear All Data**: Deletes all financial rows via `AppDatabase.clearAllData()` while preserving `users`, `user_sessions`, `settings`, and re-seeding default `categories`.
- **Status**: `PARTIALLY IMPLEMENTED` (Settings persistence and data wipe are implemented; daily reminder notifications are UI-only preferences).

---

## 13. Related Documents

- [02 - Technical Design Document](02_Technical_Design_Document.md)
- [10 - Backup, Recovery & Rollback Guide](10_Backup_Recovery_Rollback_Guide.md)
- [11 - User & Admin Manual](11_User_Admin_Manual.md)
