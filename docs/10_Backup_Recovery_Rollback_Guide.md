# 10 - Backup, Recovery & Rollback Guide

| Metadata | Details |
|---|---|
| **Document ID** | BKP-010 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Version** | 1.0 |
| **Document Status** | Complete (Static Inspection) |
| **Review Status** | Pending Operations & Security Review |
| **Repository Branch** | `trupti` |

---

## 1. Purpose

This guide separates **implemented backup/export/restore capabilities** verified in the source code from **recommended operational recovery and rollback procedures** required to protect local user financial data.

---

## 2. Implemented Backup & Export Functionality (`IMPLEMENTED`)

### 2.1 Full JSON Backup (`SettingsRepository.exportFullBackupJson`)

- **UI Entry Points**:
  - `SettingsScreen` -> **Create Backup File** / **Restore from Backup File**
  - `ExportDataDialog` -> **JSON Backup** tab (Save, Preview, Copy to Clipboard)
  - `AuthScreen` -> **Load Backup** (pre-login restore gateway)
- **Default Filename**: `personal_finance_backup_YYYYMMDD_HHmm.json` saved via `FilePicker.saveFile` (or Downloads/Documents fallback).
- **JSON Structure (`version: 1`)**:
  - `metadata`: `appName`, `version`, `exportedAt`, and entity `counts`.
  - **14 Exported Arrays**: `accounts`, `categories`, `transactions`, `budgets`, `recurringTransactions`, `paymentRecords`, `loans`, `loanRepayments`, `investments`, `financialGoals`, `settings`, `users`, `accountAdjustments`, `attachments`.
  - **Excluded Tables**: `user_sessions`, `sensitive_tokens`, `audit_logs`.
  - **Soft-Deleted Filtering**: `accounts`, `transactions`, `budgets`, and `investments` export only `is_deleted = 0` rows.

### 2.2 CSV Export & Import (`SettingsRepository`)

- `exportTransactionsCsv`: Exports 15 columns (`ID`, `Date`, `Type`, `Amount`, `Currency`, `Source Account`, `Destination Account`, `Category`, `Description`, `Payee/Payer`, `Payment Method`, `Reference Number`, `Status`, `Notes`, `Is Reconciled`) for active transactions (`is_deleted = 0`).
- `importTransactionsCsv`: Parses CSV rows with header detection into a single selected `defaultAccountId` via `TransactionRepository.createTransaction()`.

### 2.3 PDF Report Export (`PdfExporter.generateReportPdf`)

- Generates an A4 multi-page PDF statement containing KPI summary, accounts overview, financial goals, and up to **300** transactions (`pdf_exporter.dart` L287).

---

## 3. Critical Backup & Restore Risks Identified in Source Code

| Finding ID | Severity | Evidence | Risk / Defect Description |
|---|---|---|---|
| **SEC-P1-04** | High | `settings_repository.dart` L117, L153 | JSON backup exports raw `users` rows (`password_hash`, `salt`, `reset_token`, `reset_token_expiry`) and `accounts.account_token` in **unencrypted plaintext**. |
| **AUD-08** | High | `settings_repository.dart` L335–L610 | `importBackupJson()` disables `PRAGMA foreign_keys = OFF`, uses `ConflictAlgorithm.replace` (overwriting matching IDs), checks wrong column names (`invMap['linked_account_id']` instead of `account_id`; `gMap['account_id']` instead of `linked_account_id`), and sets `account_id = null` on `NOT NULL` columns (`loans`, `loan_repayments`, `account_adjustments`). |
| **AUD-18** | Medium | `settings_repository.dart` L119, `attachment_repository.dart` | JSON backup exports `attachments` metadata (`file_path`), **not** the physical receipt/PDF files stored under `<dbDir>/attachments/`. Restoring on another device leaves broken file paths. |
| **AUD-19** | Medium | `settings_repository.dart` L51 | `exportTransactionsCsv()` does not pass `userId`, potentially exporting transactions across multiple local user profiles on a shared device. |

---

## 4. Database Location & Manual File Backup Procedures (Recommended)

Because SQLite stores all records in a single file (`personal_finance_app.db`) plus the sibling `attachments/` folder, administrators/users can perform a physical cold backup:

1. **Locate Database Path**:
   - **Desktop Portable / Folder Mode**: `<AppExecutableDir>\personal_finance_app.db` or `<AppExecutableDir>\data\personal_finance_app.db`.
   - **Desktop Installed / Mobile**: `<ApplicationDocumentsDirectory>\personal_finance_app.db` (printed in debug logs as `Opening SQLite database at: <dbPath>`).
2. **Close the Application** completely before copying to avoid SQLite WAL/journal inconsistencies.
3. **Copy** both `personal_finance_app.db` (including any `-wal` / `-shm` / `-journal` files if present) and the `attachments/` directory to secure offline storage.

---

## 5. Recovery & Database Migration Rollback Considerations

### 5.1 Current Migration Behavior (`app_database.dart`)

- Schema version is `9`. `_upgradeSchema(db)` runs additive `ALTER TABLE` and `CREATE TABLE IF NOT EXISTS` statements inside `try/catch` blocks on `onCreate`, `onUpgrade`, and `onOpen`.
- **No automated downgrade (`onDowngrade`) or pre-migration snapshot** is implemented in `AppDatabase`.

### 5.2 Safe Recovery & Upgrade Rollback Procedure (Recommended)

If an application update introduces a schema or data issue:

1. **Before Upgrading**: Always create both a JSON backup (via Settings) and a physical copy of `personal_finance_app.db` + `attachments/`.
2. **On Failed Upgrade / Data Anomaly**:
   - **Do not** run `Clear All Data` or delete the database file.
   - **Do not** launch an older app binary against a newer database without checking `PRAGMA user_version;`.
   - Stop the app, preserve the damaged `personal_finance_app.db` under a timestamped copy for forensics, restore the pre-upgrade `personal_finance_app.db` + `attachments/` (or reinstall the prior app version and restore the pre-upgrade backup).
3. **Account-Level Recovery**: Soft-deleted accounts/transactions (`is_deleted = 1`) remain in SQLite until purged; however, there is **no UI "Undo Delete / Trash" screen** (`NOT IMPLEMENTED`), so recovery requires restoring from backup or SQLite inspection.
   - Note: Accounts deleted by `cleanUntokenizedData()` are **hard-deleted** (`db.delete`) and cannot be recovered without an external backup.

---

## 6. Post-Restoration Validation Checklist (Recommended)

After restoring via `Restore from Backup File` or replacing `personal_finance_app.db`:

- [ ] Sign in with the restored user profile and confirm all expected accounts appear.
- [ ] Run `PRAGMA integrity_check;` and `PRAGMA foreign_key_check;` (if inspecting the `.db` externally).
- [ ] Verify Total Assets, Total Liabilities, and Net Worth match pre-backup totals.
- [ ] Check `TransactionsScreen` and `LoansScreen` / `InvestmentsScreen` / `GoalsScreen` counts against `metadata.counts` in the backup JSON.
- [ ] Verify transaction attachments open properly if restored on the same device.
- [ ] Securely delete or encrypt plaintext `.json` backup files after verification.

---

## 7. Related Documents

- [03 - Database Documentation & ER Diagram](03_Database_Documentation_ER_Diagram.md)
- [07 - Security & RBAC Documentation](07_Security_RBAC_Documentation.md)
- [09 - Production Deployment Guide](09_Production_Deployment_Guide.md)
