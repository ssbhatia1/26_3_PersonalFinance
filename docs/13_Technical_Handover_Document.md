# 13 - Technical Handover Document

| Metadata | Details |
|---|---|
| **Document ID** | HND-013 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Version** | 1.0 |
| **Document Status** | Complete (Static Inspection) |
| **Review Status** | Pending Engineering & Operations Handover Review |
| **Repository Branch** | `trupti` |

---

## 1. Project Overview

The **Personal Finance Management System** (`personal_finance`, version `1.0.0+1`) is an offline-first, single-client Flutter application that manages personal accounts, transactions, transfers, budgets, recurring payments, loans/repayments, investments, financial goals, reports, and JSON/CSV/PDF exports using a local SQLite database.

No backend server or cloud API exists in the repository; multi-device sync is a planned future capability.

---

## 2. Technology Stack Summary

| Component | Technology | Version / Constraint |
|---|---|---|
| Framework | Flutter | Stable SDK |
| Language | Dart | `^3.12.2` |
| State Management | `flutter_riverpod` | `^3.4.3` |
| Local Database | `sqflite`, `sqflite_common_ffi` | `^2.4.3`, `^2.4.2+1` |
| Charts | `fl_chart` | `^1.2.0` |
| Crypto / IDs | `crypto`, `uuid` | `^3.0.7`, `^4.6.0` |
| Files / Preferences | `file_picker`, `path_provider`, `path`, `shared_preferences` | `^12.2.0`, `^2.1.6`, `^1.9.1`, `^2.5.5` |
| Export / Formatting | `csv`, `pdf`, `intl` | `^8.0.0`, `^3.11.1`, `^0.20.3` |
| Lints / Tests | `flutter_lints`, `flutter_test` | `^6.0.0`, SDK |

---

## 3. Repository Structure

| Path | Contents |
|---|---|
| `lib/main.dart` | Entry point, DB init, `PersonalFinanceApp`, `AppEntryGate` |
| `lib/core/` | Theme, colors, `AppDatabase`, `DatabaseTables`, `SeedData`, `CryptoUtils`, formatters, `PdfExporter`, `FileLauncher`, `ResponsiveScaffold` |
| `lib/data/models/` | 17 model classes (`Account`, `TransactionModel`, `Budget`, `Loan`, `LoanRepayment`, `Investment`, `FinancialGoal`, `RecurringTransaction`, `PaymentRecordModel`, `AttachmentModel`, `AccountAdjustment`, `AuditLog`, `Category`, `User`, `UserSession`, `BudgetStrategy`, `Report` models) |
| `lib/data/repositories/` | 11 SQLite repository classes |
| `lib/providers/` | 15 Riverpod providers & notifiers |
| `lib/ui/` | 52 UI screens, dialogs, and dashboard/report widgets |
| `test/` | 20 automated Dart test files (124 declared tests) |
| `android/`, `ios/`, `linux/`, `macos/`, `windows/`, `web/` | Platform runner & packaging scripts (`setup.iss`, `build_deb.sh`, `build_dmg.sh`) |
| `.github/workflows/` | `validate.yml` (manual lint check) and `release.yml` (multi-platform build & release) |
| `docs/` | Canonical project documentation (`01`–`16`) and preserved reference architecture specs |
| Root docs | `prd.md`, `features.md`, `run.md`, `implementation_plan.md`, `walkthrough.md`, `README.md` |

---

## 4. Developer Environment Setup & Commands

Refer to `run.md` for full setup details. Key commands:

```powershell
# Verify toolchain
flutter --version
dart --version
flutter doctor -v

# Install packages
flutter pub get

# Static analysis
flutter analyze
dart analyze --fatal-warnings

# Automated tests
flutter test
flutter test --coverage

# Run locally
flutter run -d windows
flutter run -d <android-device-id>

# Release builds
flutter build windows --release
flutter build apk --release
```

---

## 5. Architecture & Database Quick Reference

- **Architecture**: Presentation (`lib/ui/`) -> Riverpod (`lib/providers/`) -> Repositories (`lib/data/repositories/`) -> `AppDatabase` -> SQLite (`personal_finance_app.db`). See [01_System_Architecture_Document.md](01_System_Architecture_Document.md) and [02_Technical_Design_Document.md](02_Technical_Design_Document.md).
- **Database**: Version `9`, 17 tables, 20 indexes, `PRAGMA foreign_keys = ON` on disk opens (`AppDatabase.inMemory()` omits `onConfigure`). See [03_Database_Documentation_ER_Diagram.md](03_Database_Documentation_ER_Diagram.md).

---

## 6. Critical Files for Incoming Engineers

| Priority | File | Why It Matters |
|---|---|---|
| **P0** | `lib/core/database/app_database.dart` | Controls DB initialization, desktop portable pathing, `_upgradeSchema()`, `cleanUntokenizedData()`, `_ensureDemoUser()`, and `clearAllData()`. |
| **P0** | `lib/core/database/database_tables.dart` | Authoritative SQLite DDL for all 17 tables and 20 indexes. |
| **P0** | `lib/core/security/crypto_utils.dart` & `lib/data/repositories/auth_repository.dart` | Password hashing, session management, reset code generation, and reference tokenization. |
| **P0** | `lib/data/repositories/settings_repository.dart` | Full JSON backup/restore (`exportFullBackupJson`, `importBackupJson`) and CSV export/import. |
| **P1** | `lib/data/repositories/transaction_repository.dart` | Core accounting balance engine (`_applyBalanceDelta`, `_syncLinkedGoals`) and report queries. |
| **P1** | `lib/data/repositories/account_repository.dart` | Account CRUD, tokenization, net worth computation, soft delete, and adjustments. |
| **P1** | `lib/data/repositories/loan_repository.dart` & `recurring_repository.dart` | Loan repayment splitting and scheduled payment execution/undo engine. |

---

## 7. Known Technical Risks & Maintenance Guidance

Incoming maintainers should prioritize the following audit findings before adding features or shipping to end users:

1. **Disable Destructive Startup Cleanup (`AUD-01`, `AUD-13`)**: `cleanUntokenizedData()` runs twice on launch (`app_database.dart` `onOpen` + `main.dart`) and deletes accounts lacking `account_token` along with their transactions.
2. **Remove Automatic Demo User Seeding (`AUD-14`)**: `_ensureDemoUser()` re-creates `demouser` / `demo123` on every `onOpen`.
3. **Fix JSON Restore Column Bugs (`AUD-08`)**: Correct `investments` (`account_id`) and `financial_goals` (`linked_account_id`) column checks and avoid nullifying `NOT NULL` columns during `importBackupJson()`.
4. **Fix Loan Repayment Transaction Boundary (`AUD-07`)**: Wrap `loans` update, `transactions` creation, and `loan_repayments` insert inside a single atomic `db.transaction`.
5. **Harden Cryptography & Backups (`SEC-P1-01`..`SEC-P1-04`)**: Upgrade KDF from 1,000-round SHA-256 to Argon2id/PBKDF2, move session tokens out of plaintext `SharedPreferences`, and exclude/encrypt credentials in JSON backups.
6. **Complete Multi-User Isolation (`AUD-02`, `AUD-10`)**: Add `user_id` to `budgets` and pass `userId` to `ReportsScreen`, `SettingsRepository.exportTransactionsCsv()`, `GoalRepository`, and `RecurringRepository`.
7. **Enable Foreign Keys in Tests (`AUD-17`)**: Configure `PRAGMA foreign_keys = ON` in `AppDatabase.inMemory()` and run `flutter test` in CI (`validate.yml`).

---

## 8. Pending Work Roadmap

1. **Immediate Verification**: Run `flutter pub get`, `dart analyze --fatal-warnings`, and `flutter test` on a workstation with Dart `^3.12.2`.
2. **Stabilization & Security Hardening**: Resolve P0/P1 findings listed in Section 7 and configure release signing for Android/iOS/macOS.
3. **Feature Completion**: Implement OS local notifications for Daily Reminder (`reminderProvider`), real exchange-rate or per-account currency display, and Web SQLite adapter (or formally drop Web target).
4. **Future Sync Initiative**: Implement `sync_outbox`, canonical minor-unit money types, attachment object storage, and the optional backend API per [06_Offline_Synchronization_Documentation.md](06_Offline_Synchronization_Documentation.md).

---

## 9. Related Documents

- [08 - Test Execution & Performance Report](08_Test_Execution_Performance_Report.md)
- [10 - Backup, Recovery & Rollback Guide](10_Backup_Recovery_Rollback_Guide.md)
- [14 - Project Completion Report](14_Project_Completion_Report.md)
