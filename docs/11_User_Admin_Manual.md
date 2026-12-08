# 11 - User & Admin Manual

| Metadata | Details |
|---|---|
| **Document ID** | USR-011 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Version** | 1.0 |
| **Document Status** | Complete (Verified Against UI Source `lib/ui/`) |
| **Review Status** | Pending Product & Stakeholder Review |
| **Repository Branch** | `trupti` |

---

## 1. Installation & First Launch

1. **Install or Extract**:
   - **Windows**: Run the setup installer (`26_3_PersonalFinance-Windows-x64.exe`) or extract the portable ZIP (`26_3_PersonalFinance-Windows-x64.zip`).
   - **Linux**: Install the `.deb` package (`sudo dpkg -i 26_3_PersonalFinance-Linux-x64.deb`) or extract the `.zip`/`.tar.gz` bundle.
   - **macOS / Android / iOS**: Open the `.dmg` / install `.apk` / deploy `.ipa` (note: mobile release signing requires production certificates).
2. **Splash & Onboarding Tutorial**:
   - On first launch, the animated **Splash Screen** initializes the local SQLite database.
   - New installations show the 5-step **App Tutorial & Financial Guide** (`TutorialScreen`). Upon finishing, an optional **Daily Reminder** setup dialog prompts you to choose a preferred reminder time (stored as a local preference).

---

## 2. User Access & Authentication (`AuthScreen`)

- **Create Account**: Enter Full Name, Username (min 3 chars), Email Address, Password (min 6 chars), and Confirm Password.
- **Sign In**: Enter Email or Username and Password. Sessions remain active locally for 30 days.
- **Load Backup (Pre-Login)**: Click **Load Backup** at the top of the Sign In form to restore a `.json` backup file before signing in.
- **Forgot / Reset Password**: Click **Forgot Password?**, enter your registered email, and use the locally generated 6-digit verification code to set a new password.
- **Sign Out**: On desktop, click the logout icon at the bottom of the left navigation rail; on mobile, open **More -> Log Out** or **Settings -> Profile -> Sign Out**.

---

## 3. Navigation Overview (`ResponsiveScaffold`)

- **Desktop (width >= 900px)**: Left `NavigationRail` provides direct access to all 10 screens:
  1. Dashboard
  2. Accounts
  3. Transactions
  4. Budgets
  5. Investments
  6. Recurring
  7. Loans & Debt
  8. Goals
  9. Reports
  10. Settings
- **Mobile / Narrow Viewports**: Bottom `NavigationBar` shows **Home**, **Accounts**, **Transactions**, **Budgets**, and **More** (opening Investments, Recurring, Loans & Debts, Financial Goals, Reports & Analytics, Settings & Backup, and Log Out).

---

## 4. Dashboard (`DashboardScreen`)

- **Period Selector**: Filter period metrics by `Last 6 Months`, `This Month`, `Last 30 Days`, or `This Year`.
- **Top 3 KPI Cards**: **Total Assets**, **Total Liabilities**, and **Net Worth**.
- **6 Visual Overview Cards**:
  1. **Net Worth Growth** (6-month area chart)
  2. **Income vs Expense** (donut chart)
  3. **Budget Progress** (circular utilization gauge)
  4. **Investment Portfolio** (valuation trend chart)
  5. **Financial Runway** (estimated liquidity months based on average outflow)
  6. **Savings Goal** (active goal progress bar)
- **Header Actions**: Open **Financial Reports**, toggle **Light/Dark** theme, or click **Refresh** to reload local providers from SQLite.

---

## 5. Account Creation & Management (`AccountsScreen`, `AccountDetailScreen`)

1. Open **Accounts** and click **`+`** (`Add Account`).
2. Fill in Account Name, Account Type (15 types: Bank, Savings, Current, Salary, Cash, Credit Card, Debit Card, UPI/Digital Wallet, Fixed Deposit, Recurring Deposit, Investment Account, Loan Account, Money Lent, Money Borrowed, Other), Institution, Masked Reference/Card Number, Opening & Current Balance, Currency, Status (`active`, `inactive`, `frozen`, `closed`), Credit Limit, Interest Rate, Opening Date, and Notes.
3. **Account Detail Screen (4 Tabs)**:
   - **Tab 0 (Transactions)**: Search, filter by type/category/date, sort, or add transactions pre-linked to this account.
   - **Tab 1 (Spending Details)**: Category donut chart and period trend bar chart (`Daily`, `Weekly`, `Monthly`, `Yearly`).
   - **Tab 2 (Adjustments History)**: Audit list of manual balance reconciliations.
   - **Tab 3 (Settings)**: Tap any attribute row or **Edit Settings** to update details or adjust balance; use **Danger Zone -> Delete Account** (requires checkbox + typing account name) to soft-delete the account.

---

## 6. Transaction Entry & Transfers (`TransactionsScreen`, `TransactionFormScreen`)

1. Open **Transactions** and click **New Entry** (or the transfer icon in **Accounts**).
2. Choose tab: **Expense**, **Income**, or **Transfer**.
3. Enter **Amount** (> 0), **Source Account** (and **Destination Account** for transfers, which must differ from source), **Category** (for Expense/Income), **Date & Time**, optional **Description**, **Payee/Payer**, and **Notes**.
4. **Attachments**: Attach images, PDFs, or documents; tap any attachment thumbnail to preview, zoom, rotate, export, or delete.
5. **Scheduling**: Toggle scheduled/recurring options to save the entry as a recurring schedule instead of an immediate ledger entry.
6. **Edit / Delete**: Tap a transaction to edit or delete it; deleting mathematically reverses its balance effect on linked accounts.

---

## 7. Budgets (`BudgetsScreen`, `BudgetDetailScreen`)

- **Active Budgets Tab**: Navigate months, filter by period (`All`, `Monthly`, `Weekly`, `Yearly`, `Custom`, `Categorized`, `Long-Term`), view spending progress bars (Normal `<75%`, Near Limit `75–89%`, Critical `90–99%`, Over Budget `>=100%`), and drill into `BudgetDetailScreen` for contributing transactions.
- **Budget Strategy Card**: Choose a budgeting strategy (`50/30/20 Rule`, `Zero-Based`, `Pay Yourself First`, `Category Envelopes`, `Custom Proportional`) and optionally auto-generate category budgets from a monthly pool.
- **Budget History Tab**: View historical budget adherence across past periods.

---

## 8. Recurring & Scheduled Payments (`RecurringScreen`)

- **Tab 0 (Upcoming & Due)**: Pay scheduled bills/transfers immediately (`Pay`), enter actual variable amounts for flexible bills (`FlexiblePaymentDialog`), skip an installment, or undo a just-paid item via the **UNDO** SnackBar.
- **Tab 1 (All Schedules)**: Create, edit, pause/resume, or delete recurring rules (`One-Time`, `Daily`, `Weekly`, `Monthly`, `Quarterly`, `Yearly`, or `Custom`).
- **Tab 2 (Payment History)**: Filter historical executions (`All`, `Completed`, `Pending`, `Scheduled`, `Skipped`, `Failed`) and edit payment records.

---

## 9. Loans & Debt Tracking (`LoansScreen`)

1. Click **`+`** to add a **Borrowed** (payable) or **Lent** (receivable) loan linked to an account, optionally disbursing the principal into/from that account.
2. Click **Record Repayment** (`LoanRepaymentDialog`) to log a payment split into **Principal** and **Interest** components, automatically updating `outstanding_balance` and creating ledger transactions.
3. View **Repayment History** (`LoanHistoryDialog`) or set up a **Recurring EMI** schedule directly from a loan card.

---

## 10. Financial Goals (`GoalsScreen`)

1. Click **`+`** to create a goal with target amount, target date, icon, and optional linked savings account.
2. Use **Contribute** or **Withdraw** on any goal card, selecting the funding/receiving account to automatically create the corresponding transfer or expense/income transaction.

---

## 11. Investments Portfolio (`InvestmentsScreen`)

1. Click **Add Investment** to track `Fixed Deposit`, `Recurring Deposit`, `Mutual Funds`, `Stocks`, `Bonds`, or `Other Investment` with invested amount, current value, expected return %, start/maturity dates, and optional funding account deduction.
2. Filter by asset type or search by name; tap **Update Value** on an investment card to record updated broker/bank valuations and track Profit/Loss % and CAGR.

---

## 12. Reports (`ReportsScreen`)

Switch between 5 tabs using the top period, account, category, and transaction type filters:
1. **Visual Graphs (Grid)**: 10-card visual cockpit + KPI bar.
2. **Runway & Cash Flow**: Liquidity runway estimation, burn-rate trajectory, cash flow line chart, and conversion funnel.
3. **Category Breakdowns**: Toggle `Expenses`, `Income`, `Compare`, or `Flows` (per-account inflow/outflow).
4. **Historical Trends**: Multi-month Net Worth, Investment Portfolio, Monthly Stacked Bar Chart, and comparison table.
5. **Filtered Records**: Paginated audit ledger (5/10/20/50/100 rows per page) with search and export.

---

## 13. Settings, Profile, Export & Backup (`SettingsScreen`, `ProfileSettingsScreen`)

- **Profile & Security**: Update Full Name, Email, Username, or change password (`ProfileSettingsScreen`); copy User UUID; Sign Out.
- **Currency Symbol**: Choose `₹`, `$`, `€`, `£`, or `¥`.
- **Theme Mode**: Choose `Light` (default), `Dark`, or `System`.
- **Manage Accounts & Categories**: Direct shortcuts to `AccountsScreen` and `CategoriesManagementScreen`.
- **Daily Reminder**: Toggle preference and select time (note: OS push notifications are not yet implemented).
- **Backup & Export**:
  - **Create Backup File**: Exports full `.json` ledger backup.
  - **Restore from Backup File**: Restores data from a `.json` backup.
  - **Export CSV Statement / Export Data Dialog**: Preview, copy, or save PDF reports, CSV tables, or JSON backups.
  - **Import CSV / Raw Text**: Import bank CSV statements into a selected account.
- **Clear All Data**: Permanently wipes all financial records (accounts, transactions, budgets, goals, loans, investments, attachments) while retaining user accounts and default categories.

---

## 14. Administrator & Troubleshooting Guide

- **Lost Password (Local)**: Use **Forgot Password?** on `AuthScreen` to generate a local 6-digit reset code.
- **Corrupted / Misplaced Portable Database**: Check `<AppDir>\personal_finance_app.db`, `<AppDir>\data\personal_finance_app.db`, or `<Documents>\personal_finance_app.db`. Always back up the `.db` file before troubleshooting.
- **Missing Accounts After Upgrade**: Inspect whether legacy accounts lacked `account_token`—current startup logic (`cleanUntokenizedData`) removes untokenized accounts on open. Restore from a `.json` backup if needed.
- **Web Browser Usage**: Flutter Web is not supported by the current local SQLite implementation; use desktop or mobile builds.

---

## 15. Related Documents

- [05 - Business Workflow Documentation](05_Business_Workflow_Documentation.md)
- [10 - Backup, Recovery & Rollback Guide](10_Backup_Recovery_Rollback_Guide.md)
- [13 - Technical Handover Document](13_Technical_Handover_Document.md)
