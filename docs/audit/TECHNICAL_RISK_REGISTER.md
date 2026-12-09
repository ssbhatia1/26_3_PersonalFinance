# Technical Risk Register

## Critical

| ID | Risk | Evidence | Consequence | Required Action |
|---|---|---|---|---|
| R1 | Startup destructive cleanup hard-deletes data | `app_database.dart:374-457` deletes demo, untokenized, orphaned, and missing-token records on every open | Legitimate legacy/imported data can be irreversibly removed | Remove cleanup writes from startup; move to explicit migration/repair with backup and restore |
| R2 | Floating-point monetary storage/calculation | `REAL` columns and Dart `double` fields throughout | Rounding drift, incorrect reconciliation/report totals | Adopt integer minor units and centralized money helpers |
| R3 | Weak password protection | 1000-round custom SHA-256; static demo salt | Rapid offline credential cracking | PBKDF2/scrypt/Argon2, per-user strong salt, remove demo account |
| R4 | Plaintext session/reset secrets | SharedPreferences token, SQLite reset token/code, reset code returned to UI | Account/session takeover on local compromise | Hash session/reset secrets; enforce expiry/rate limits; never expose reset code |
| R5 | Backup leaks credentials | Full JSON export includes `password_hash`, `salt`, and `reset_token` | Exported credentials/secrets disclosed to anyone holding backup | Exclude credential/reset fields; create an encrypted, versioned backup format |

## High

| ID | Risk | Evidence | Consequence | Required Action |
|---|---|---|---|---|
| R6 | Import disables foreign keys | `settings_repository.dart:330-610` disables `PRAGMA foreign_keys` | Orphan or mismatched entities can be inserted | Import in one validated FK-enforced transaction |
| R7 | Import column mismatches | Investments and goals use wrong/nonexistent columns in mapping | Invested goals/imported entities restore incorrectly | Schema-version validation and canonical field mapping |
| R8 | Loan repayment is not single-transaction | Repository updates separate entities outside `db.transaction` | Partial repayment state after interruption | Implement atomic `db.transaction` for loan, transaction, and repayment |
| R9 | Recurring undo nested transaction pattern | Repository calls transaction repository from inside outer transaction | Transaction/lock and rollback behavior is unreliable | Refactor into one transaction or after-commit API |
| R10 | Multi-user isolation incomplete | Budgets, reports, CSV, recurring records, and unlinked goals do not consistently scope `userId` | One local profile can view or export another profile's data | Add ownership keys and enforce repository/query scoping |
| R11 | Attachment loss on restore | JSON stores file metadata/paths, not file bytes | Backup restore leaves broken attachments | Bundle attachment files or restore/import via an archive format |
| R12 | Cumulative migrations are unreliable | `_upgradeSchema()` catches every SQL exception and executes on open | Migration defects fail silently | Discrete migrations with pre/post checks and test matrix |

## Medium

| ID | Risk | Evidence | Consequence | Required Action |
|---|---|---|---|---|
| R13 | In-memory tests lack FK enforcement | `AppDatabase.inMemory()` has no `onConfigure` | Tests do not validate relational integrity | Add same foreign-key configuration to test databases |
| R14 | Missing database CHECK constraints | Amount, dates, enum/status/type fields have weak validation | Invalid rows can enter via direct/import paths | Add constraints and model-level validation |
| R15 | Multi-currency is nominal only | Per-account currency but global symbol/average reporting | Incorrect cross-currency totals | Store currency amount units and conversion policy |
| R16 | UI and report test mismatch | Dashboard/reports/tutorial text and authentication transition tests fail | Implemented screens drift from test contracts | Reconcile tests and UI or correct broken navigation |
| R17 | Riverpod disposed notifier usage | Test run observed `InvestmentNotifier.loadInvestments` using disposed ref | Post-disposal async state updates and test/runtime exceptions | Check mounted state and cancel async work |
| R18 | Daily reminders do not notify | Settings toggle/time only | Feature appears active but sends no OS notification | Integrate notification/background scheduler |
| R19 | No data pagination at reports layer | Reports load result sets into memory | Large ledgers degrade latency | SQL pagination and bounded chart aggregations |
| R20 | Backend has no runtime implementation | Placeholder packages and no entities/controllers | Backend cannot provide synchronization/APIs | Implement after frontend data contract stabilizes |

## Deployment and CI

| ID | Risk | Evidence | Consequence | Required Action |
|---|---|---|---|---|
| R21 | `dart analyze --fatal-warnings` fails | 11 warnings, exit 2 | CI cannot pass quality gate | Resolve warnings and add analysis gate |
| R22 | CI omits Flutter tests | Validate workflow only analyzes frontend | Regressions can merge unnoticed | Run `flutter test --coverage` on PR/push |
| R23 | Android release signing unverified | Release workflow uses unsigned/debug signing | Not ready for Play Store release | Configure secrets/keystore and verify artifact |
| R24 | Platform build verification absent | Workflows exist but no observed build evidence | Cross-platform packaging defects may remain | Execute and archive build evidence for all supported platforms |
