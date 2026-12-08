# 04 - API Documentation (OpenAPI & Repository Interfaces)

| Metadata | Details |
|---|---|
| **Document ID** | API-004 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Version** | 1.0 |
| **Document Status** | Complete (Static Inspection) |
| **Review Status** | Pending Stakeholder Review |
| **HTTP / Backend API Status** | `NOT IMPLEMENTED` (No backend or HTTP client exists in repository) |
| **Internal Data Interfaces** | `IMPLEMENTED` (Local SQLite Repositories) |

---

## 1. Verification Statement: No HTTP / REST API Exists

Static inspection of the entire `26_3_PersonalFinance` repository (`pubspec.yaml`, `pubspec.lock`, and all 109 Dart files under `lib/`) confirms:

- **No backend server codebase exists** in this repository.
- **No HTTP client package** (`http`, `dio`, `chopper`, `retrofit`, `grpc`, `graphql`) is declared in `pubspec.yaml`.
- **No network endpoints, Open Banking integrations, bank APIs, or cloud storage SDKs** exist in `lib/`.
- Accordingly, **no verified OpenAPI / Swagger specification can be generated for existing runtime behavior**, and no live HTTP endpoints are claimed.

---

## 2. Verified Internal Repository Interfaces (Local-First Layer)

All application data operations are performed through 11 Dart repository classes in `lib/data/repositories/` backed by `AppDatabase` (`SQLite`).

| Repository | File | Key Public Methods | Status |
|---|---|---|---|
| `AuthRepository` | `lib/data/repositories/auth_repository.dart` | `restoreSession()`, `login()`, `register()`, `requestPasswordReset()`, `resetPassword()`, `logout()`, `tokenizeSensitiveData()`, `updateProfile()`, `changePassword()` | `IMPLEMENTED` |
| `AccountRepository` | `lib/data/repositories/account_repository.dart` | `getAllAccounts()`, `getAccountById()`, `getAccountByToken()`, `createAccount()`, `updateAccount()`, `rotateAccountToken()`, `getAccountTransactionStats()`, `deleteAccount()`, `getNetWorthSummary()`, `adjustAccountBalance()`, `getAccountAdjustments()` | `IMPLEMENTED` |
| `TransactionRepository` | `lib/data/repositories/transaction_repository.dart` | `createTransaction()`, `updateTransaction()`, `deleteTransaction()`, `getTransactions()`, `getTransactionById()`, `getAccountSpendingSummary()`, `getAccountSpendingTrend()`, `getCashFlowSummary()`, `getCategorySpendingSummary()`, `getCategoryIncomeSummary()`, `getAccountFlowSummary()`, `getIncomeBySourceSummary()`, `getMonthlyTrends()`, `getMultiMonthCategoryTrends()` | `IMPLEMENTED` |
| `CategoryRepository` | `lib/data/repositories/category_repository.dart` | `getAllCategories()`, `createCategory()`, `updateCategory()`, `getCategoryTransactionCount()`, `deleteCategory()` | `IMPLEMENTED` |
| `BudgetRepository` | `lib/data/repositories/budget_repository.dart` | `getBudgetsForMonth()`, `getBudgetsForPeriod()`, `getTransactionsForBudget()`, `getBudgetHistory()`, `getAllBudgetHistory()`, `checkAndRenewRecurringBudgets()`, `createBudget()`, `updateBudget()`, `deleteBudget()`, `batchSetBudgets()` | `IMPLEMENTED` |
| `RecurringRepository` | `lib/data/repositories/recurring_repository.dart` | `getAllRecurring()`, `getRecurringById()`, `createRecurring()`, `updateRecurring()`, `toggleActive()`, `deleteRecurring()`, `getPaymentRecords()`, `getPaymentRecordById()`, `getUpcomingAndPendingPayments()`, `executePayment()`, `undoPayment()`, `updatePaymentRecord()`, `skipPayment()`, `failPayment()`, `processDueRecurringTransactions()`, `getPaymentAnalytics()` | `IMPLEMENTED` |
| `LoanRepository` | `lib/data/repositories/loan_repository.dart` | `getAllLoans()`, `createLoan()`, `updateLoan()`, `recordLoanRepayment()`, `getLoanRepayments()`, `deleteLoan()` | `IMPLEMENTED` |
| `GoalRepository` | `lib/data/repositories/goal_repository.dart` | `getAllGoals()`, `createGoal()`, `updateGoal()`, `contributeToGoal()`, `withdrawFromGoal()`, `deleteGoal()` | `IMPLEMENTED` |
| `InvestmentRepository` | `lib/data/repositories/investment_repository.dart` | `getAllInvestments()`, `getInvestmentById()`, `getInvestmentsByAccount()`, `createInvestment()`, `updateInvestment()`, `deleteInvestment()`, `getInvestmentSummary()` | `IMPLEMENTED` |
| `AttachmentRepository` | `lib/data/repositories/attachment_repository.dart` | `getAttachmentsDirectory()`, `getAttachmentsByTransaction()`, `getAttachmentById()`, `addAttachment()`, `copyAndSaveAttachment()`, `deleteAttachment()`, `deleteAllForTransaction()`, `exportAttachment()`, `getSha256Checksum()` | `IMPLEMENTED` |
| `SettingsRepository` | `lib/data/repositories/settings_repository.dart` | `getSetting()`, `setSetting()`, `exportTransactionsCsv()`, `exportFullBackupJson()`, `saveToFile()`, `readContentFromFile()`, `importTransactionsCsv()`, `importBackupJson()` | `IMPLEMENTED` |

---

## 3. Planned Future HTTP / REST API Proposal — `PLANNED` (`NOT IMPLEMENTED`)

> [!IMPORTANT]
> The endpoints below are **planned design contracts** for optional multi-device synchronization (consistent with reference document [06_API_Documentation.md](06_API_Documentation.md)). None of these endpoints exist in the current repository.

### 3.1 Proposed API Design Principles

- **Transport**: HTTPS only; TLS certificate validation required.
- **Auth**: Short-lived Bearer JWT access tokens + rotating refresh tokens stored in platform secure storage.
- **Ownership**: Derived exclusively from validated server-side token claims (`userId`), never from client-supplied owner fields.
- **Idempotency**: Sync push operations keyed by client-generated UUID `operationId` to prevent duplicate financial mutations.
- **Monetary Representation**: Integer minor units (e.g., `amountMinor` in paise/cents) + ISO-4217 currency code.

### 3.2 Planned Endpoint Inventory

| Domain | Method | Proposed Path | Purpose | Status |
|---|---|---|---|---|
| Auth | `POST` | `/api/v1/auth/register` | Register online sync account | `PLANNED` |
| Auth | `POST` | `/api/v1/auth/login` | Issue access and refresh tokens | `PLANNED` |
| Auth | `POST` | `/api/v1/auth/refresh` | Rotate refresh token and issue new access token | `PLANNED` |
| Auth | `POST` | `/api/v1/auth/logout` | Revoke active device session | `PLANNED` |
| Auth | `GET` | `/api/v1/auth/me` | Retrieve authenticated profile | `PLANNED` |
| Devices | `GET`, `POST`, `DELETE` | `/api/v1/devices`, `/api/v1/devices/{id}` | Register and revoke authorized sync devices | `PLANNED` |
| Financial Entities | CRUD | `/api/v1/accounts`, `/categories`, `/transactions`, `/budgets`, `/recurring-transactions`, `/loans`, `/goals`, `/investments` | Resource-level endpoints (see [06_API_Documentation.md](06_API_Documentation.md)) | `PLANNED` |
| Sync | `POST` | `/api/v1/sync/push` | Upload outbox batch (`operationId`, `entityType`, `entityId`, `operation`, `baseRevision`, `payload`) | `PLANNED` |
| Sync | `GET` | `/api/v1/sync/pull?cursor={cursor}` | Pull incremental server revisions since checkpoint | `PLANNED` |
| Sync | `GET` | `/api/v1/sync/status` | Retrieve sync health and latest server cursor | `PLANNED` |
| Sync | `POST` | `/api/v1/sync/acknowledge` | Confirm applied remote changes | `PLANNED` |
| Attachments | `POST`, `GET`, `DELETE` | `/api/v1/attachments/upload-url`, `/attachments/{id}/download-url`, `/attachments/{id}` | Pre-signed private object storage access | `PLANNED` |

---

## 4. Related Documents

- [01 - System Architecture Document](01_System_Architecture_Document.md)
- [06 - Offline Synchronization Documentation](06_Offline_Synchronization_Documentation.md)
- [07 - Security & RBAC Documentation](07_Security_RBAC_Documentation.md)
- Reference: [06_API_Documentation.md](06_API_Documentation.md)
