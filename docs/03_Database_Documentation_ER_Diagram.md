# 03 - Database Documentation & ER Diagram

| Metadata | Details |
|---|---|
| **Document ID** | DB-003 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Version** | 1.0 |
| **Document Status** | Complete (Verified Against DDL) |
| **Review Status** | Pending Stakeholder Review |
| **Database Engine** | SQLite (`sqflite` / `sqflite_common_ffi`) |
| **Schema Version** | `9` (`lib/core/database/app_database.dart`) |
| **Source Files** | `lib/core/database/database_tables.dart`, `lib/core/database/app_database.dart`, `lib/core/database/seed_data.dart` |

---

## 1. Database Overview

The application persists all operational data in a local SQLite database named `personal_finance_app.db` (or in-memory during automated tests via `AppDatabase.inMemory()`).

- **Foreign Keys**: Enabled via `PRAGMA foreign_keys = ON` in `onConfigure` of `openDatabase` (`app_database.dart` L75). Note: `AppDatabase.inMemory()` does **not** set `onConfigure` (`PRAGMA foreign_keys = ON`), and `SettingsRepository.importBackupJson()` temporarily sets `PRAGMA foreign_keys = OFF` during restore.
- **Total Verified Tables**: **17 tables** declared in `DatabaseTables.createTableStatements`.
- **Total Declared Indexes**: **20 explicit indexes** (`CREATE INDEX IF NOT EXISTS ...`) plus implicit primary key and `UNIQUE` indexes.

---

## 2. Entity-Relationship (ER) Diagram

```mermaid
erDiagram
    users ||--o{ user_sessions : "has sessions"
    users ||--o{ accounts : "owns"
    users ||--o{ sensitive_tokens : "has tokens (logical)"
    accounts ||--o{ transactions : "source_account_id"
    accounts ||--o{ transactions : "destination_account_id"
    categories ||--o{ transactions : "categorizes"
    categories ||--o{ categories : "parent_id (self)"
    categories ||--o{ budgets : "scopes"
    accounts ||--o{ recurring_transactions : "source_account_id"
    accounts ||--o{ recurring_transactions : "destination_account_id"
    categories ||--o{ recurring_transactions : "categorizes"
    recurring_transactions ||--o{ payment_records : "generates"
    transactions ||--o{ payment_records : "settles"
    accounts ||--o{ payment_records : "source / destination"
    categories ||--o{ payment_records : "categorizes"
    accounts ||--o{ loans : "linked account"
    loans ||--o{ loan_repayments : "repayments"
    accounts ||--o{ loan_repayments : "payment account"
    accounts ||--o{ financial_goals : "linked_account_id"
    accounts ||--o{ investments : "account_id"
    transactions ||--o{ attachments : "transaction_id"
    accounts ||--o{ attachments : "account_id"
    accounts ||--o{ account_adjustments : "account_id"
    transactions ||--o{ account_adjustments : "transaction_id"
```

> Note: `audit_logs` and `settings` are standalone operational tables without SQL foreign keys.

---

## 3. Complete Table & Column Data Dictionary (Actual SQLite Schema)

### 3.1 `users`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `id` | `TEXT` | `PRIMARY KEY` | — | User UUID or `usr_demo_primary` |
| `email` | `TEXT` | `UNIQUE NOT NULL` | — | Lowercased user email |
| `username` | `TEXT` | `UNIQUE NOT NULL` | — | Lowercased username |
| `full_name` | `TEXT` | `NOT NULL` | — | Display name |
| `password_hash` | `TEXT` | `NOT NULL` | — | Hex SHA-256 multi-round digest |
| `salt` | `TEXT` | `NOT NULL` | — | Base64 random salt (or static demo salt) |
| `reset_token` | `TEXT` | Nullable | `NULL` | 6-digit password reset code |
| `reset_token_expiry` | `TEXT` | Nullable | `NULL` | ISO-8601 expiration timestamp |
| `created_at` | `TEXT` | `NOT NULL` | — | ISO-8601 timestamp |
| `updated_at` | `TEXT` | `NOT NULL` | — | ISO-8601 timestamp |

### 3.2 `user_sessions`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `token` | `TEXT` | `PRIMARY KEY` | — | 64-char hex 256-bit session token |
| `user_id` | `TEXT` | `NOT NULL`, `FK -> users(id) ON DELETE CASCADE` | — | Owning user |
| `created_at` | `TEXT` | `NOT NULL` | — | ISO-8601 timestamp |
| `expires_at` | `TEXT` | `NOT NULL` | — | ISO-8601 expiry (30 days from login/register) |

### 3.3 `sensitive_tokens`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `token_id` | `TEXT` | `PRIMARY KEY` | — | UUID or `tok_id_<accountId>` |
| `user_id` | `TEXT` | `NOT NULL` | — | User identifier (no SQL FK declared) |
| `masked_value` | `TEXT` | `NOT NULL` | — | Masked display string (e.g., `•••• 1234`) |
| `tokenized_surrogate` | `TEXT` | `NOT NULL` | — | Surrogate token (`tok_...`) |
| `created_at` | `TEXT` | `NOT NULL` | — | ISO-8601 timestamp |

### 3.4 `accounts`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `id` | `TEXT` | `PRIMARY KEY` | — | Account UUID |
| `user_id` | `TEXT` | Nullable, `FK -> users(id) ON DELETE CASCADE` | — | Owner user ID |
| `account_token` | `TEXT` | Nullable | — | Cryptographic surrogate token (`tok_acc_...`) |
| `name` | `TEXT` | `NOT NULL` | — | Account name |
| `type` | `TEXT` | `NOT NULL` | — | One of 15 account types |
| `institution` | `TEXT` | Nullable | — | Bank or institution name |
| `masked_reference` | `TEXT` | Nullable | — | Masked card/account number |
| `opening_balance` | `REAL` | `NOT NULL` | `0.0` | Initial balance |
| `current_balance` | `REAL` | `NOT NULL` | `0.0` | Current calculated balance |
| `currency` | `TEXT` | `NOT NULL` | `'INR'` | Currency code |
| `status` | `TEXT` | `NOT NULL` | `'active'` | `active`, `inactive`, `frozen`, `closed` |
| `credit_limit` | `REAL` | Nullable | `0.0` | Credit limit (for credit cards) |
| `interest_rate` | `REAL` | Nullable | `0.0` | Annual interest rate % |
| `opened_at` | `TEXT` | Nullable | — | ISO-8601 opened date |
| `notes` | `TEXT` | Nullable | — | Account notes |
| `is_deleted` | `INTEGER` | `NOT NULL` | `0` | Soft-delete flag (`0` or `1`) |

### 3.5 `categories`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `id` | `TEXT` | `PRIMARY KEY` | — | Category ID |
| `name` | `TEXT` | `NOT NULL` | — | Category display name |
| `type` | `TEXT` | `NOT NULL` | — | `'income'`, `'expense'`, `'transfer'`, `'other'` |
| `icon` | `TEXT` | `NOT NULL` | — | Icon key |
| `color` | `TEXT` | `NOT NULL` | — | Hex ARGB color string |
| `parent_id` | `TEXT` | Nullable | `NULL` | Optional parent category ID (no SQL FK) |

### 3.6 `transactions`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `id` | `TEXT` | `PRIMARY KEY` | — | Transaction UUID |
| `source_account_id` | `TEXT` | `NOT NULL`, `FK -> accounts(id) ON DELETE RESTRICT` | — | Source or primary account |
| `destination_account_id` | `TEXT` | Nullable, `FK -> accounts(id) ON DELETE RESTRICT` | — | Destination account (for transfers) |
| `type` | `TEXT` | `NOT NULL` | — | `'income'`, `'expense'`, `'transfer'`, `'adjustment'`, etc. |
| `category_id` | `TEXT` | Nullable, `FK -> categories(id) ON DELETE SET NULL` | — | Category reference |
| `amount` | `REAL` | `NOT NULL` | — | Positive monetary amount |
| `date` | `TEXT` | `NOT NULL` | — | ISO-8601 transaction timestamp |
| `description` | `TEXT` | Nullable | — | Description |
| `payee_payer` | `TEXT` | Nullable | — | Counterparty |
| `payment_method` | `TEXT` | Nullable | — | Payment method label |
| `reference_number` | `TEXT` | Nullable | — | External reference |
| `status` | `TEXT` | `NOT NULL` | `'completed'` | Transaction status |
| `is_recurring_instance_of` | `TEXT` | Nullable | — | Source schedule ID (no SQL FK) |
| `notes` | `TEXT` | Nullable | — | Free-text notes |
| `is_reconciled` | `INTEGER` | `NOT NULL` | `0` | Reconciliation flag |
| `created_at` | `TEXT` | `NOT NULL` | — | ISO-8601 creation timestamp |
| `updated_at` | `TEXT` | `NOT NULL` | — | ISO-8601 update timestamp |
| `is_deleted` | `INTEGER` | `NOT NULL` | `0` | Soft-delete flag |

### 3.7 `budgets`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `id` | `TEXT` | `PRIMARY KEY` | — | Budget UUID |
| `name` | `TEXT` | Nullable | — | Budget name |
| `category_id` | `TEXT` | Nullable, `FK -> categories(id) ON DELETE CASCADE` | — | Category ID |
| `scope` | `TEXT` | `NOT NULL` | `'category'` | `'category'`, `'account'`, `'overall'` |
| `period_type` | `TEXT` | `NOT NULL` | `'monthly'` | `'weekly'`, `'monthly'`, `'yearly'`, `'custom'` |
| `amount_limit` | `REAL` | `NOT NULL` | — | Spending limit |
| `start_date` | `TEXT` | `NOT NULL` | — | ISO-8601 start |
| `end_date` | `TEXT` | `NOT NULL` | — | ISO-8601 end |
| `is_recurring` | `INTEGER` | `NOT NULL` | `0` | Auto-renew flag |
| `is_deleted` | `INTEGER` | `NOT NULL` | `0` | Soft-delete flag |

### 3.8 `recurring_transactions`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `id` | `TEXT` | `PRIMARY KEY` | — | Schedule UUID |
| `title` | `TEXT` | `NOT NULL` | — | Schedule title |
| `source_account_id` | `TEXT` | `NOT NULL`, `FK -> accounts(id) ON DELETE CASCADE` | — | Source account |
| `destination_account_id` | `TEXT` | Nullable, `FK -> accounts(id) ON DELETE SET NULL` | — | Destination account |
| `type` | `TEXT` | `NOT NULL` | — | `'income'`, `'expense'`, `'transfer'` |
| `category_id` | `TEXT` | Nullable, `FK -> categories(id) ON DELETE SET NULL` | — | Category ID |
| `amount` | `REAL` | `NOT NULL` | — | Scheduled amount |
| `frequency` | `TEXT` | `NOT NULL` | — | `'once'`, `'daily'`, `'weekly'`, `'monthly'`, `'quarterly'`, `'yearly'`, `'custom'` |
| `start_date` | `TEXT` | `NOT NULL` | — | ISO-8601 start date |
| `end_date` | `TEXT` | Nullable | — | Optional end date |
| `next_execution_date` | `TEXT` | `NOT NULL` | — | Next scheduled run date |
| `is_active` | `INTEGER` | `NOT NULL` | `1` | Active flag |
| `last_executed_at` | `TEXT` | Nullable | — | Last execution timestamp |
| `is_flexible_amount` | `INTEGER` | `NOT NULL` | `0` | Prompts user for variable amount if `1` |
| `interval_count` | `INTEGER` | `NOT NULL` | `1` | Custom interval multiplier |
| `interval_unit` | `TEXT` | `NOT NULL` | `'months'` | `'days'`, `'weeks'`, `'months'`, `'years'` |

### 3.9 `payment_records`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `id` | `TEXT` | `PRIMARY KEY` | — | Payment record UUID |
| `schedule_id` | `TEXT` | Nullable, `FK -> recurring_transactions(id) ON DELETE SET NULL` | — | Parent schedule |
| `transaction_id` | `TEXT` | Nullable, `FK -> transactions(id) ON DELETE SET NULL` | — | Linked ledger transaction |
| `title` | `TEXT` | `NOT NULL` | — | Payment title |
| `source_account_id` | `TEXT` | `NOT NULL`, `FK -> accounts(id) ON DELETE CASCADE` | — | Source account |
| `destination_account_id` | `TEXT` | Nullable, `FK -> accounts(id) ON DELETE SET NULL` | — | Destination account |
| `type` | `TEXT` | `NOT NULL` | — | `'income'`, `'expense'`, `'transfer'` |
| `category_id` | `TEXT` | Nullable, `FK -> categories(id) ON DELETE SET NULL` | — | Category ID |
| `amount` | `REAL` | `NOT NULL` | — | Scheduled or paid amount |
| `is_flexible` | `INTEGER` | `NOT NULL` | `0` | Flexible amount flag |
| `due_date` | `TEXT` | `NOT NULL` | — | Due date |
| `status` | `TEXT` | `NOT NULL` | `'scheduled'` | `'scheduled'`, `'pending'`, `'completed'`, `'skipped'`, `'failed'` |
| `execution_date` | `TEXT` | Nullable | — | Actual execution/skip/fail date |
| `notes` | `TEXT` | Nullable | — | Notes |
| `failure_reason` | `TEXT` | Nullable | — | Reason if failed |
| `created_at` | `TEXT` | `NOT NULL` | — | ISO-8601 timestamp |
| `updated_at` | `TEXT` | `NOT NULL` | — | ISO-8601 timestamp |

### 3.10 `loans`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `id` | `TEXT` | `PRIMARY KEY` | — | Loan UUID |
| `account_id` | `TEXT` | `NOT NULL`, `FK -> accounts(id) ON DELETE CASCADE` | — | Linked account |
| `borrower_lender_name` | `TEXT` | `NOT NULL` | — | Counterparty name |
| `loan_type` | `TEXT` | `NOT NULL` | — | `'borrowed'` or `'lent'` |
| `principal` | `REAL` | `NOT NULL` | — | Original principal |
| `interest_rate` | `REAL` | `NOT NULL` | `0.0` | Annual interest % |
| `is_flexible_interest` | `INTEGER` | `NOT NULL` | `0` | Flexible interest flag |
| `term_months` | `INTEGER` | `NOT NULL` | `12` | Tenure in months |
| `outstanding_balance` | `REAL` | `NOT NULL` | — | Remaining principal |
| `start_date` | `TEXT` | `NOT NULL` | — | Loan start date |
| `emi_amount` | `REAL` | Nullable | `0.0` | Configured EMI |
| `status` | `TEXT` | `NOT NULL` | `'active'` | `'active'` or `'closed'` |

### 3.11 `loan_repayments`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `id` | `TEXT` | `PRIMARY KEY` | — | Repayment UUID |
| `loan_id` | `TEXT` | `NOT NULL`, `FK -> loans(id) ON DELETE CASCADE` | — | Parent loan |
| `payment_amount` | `REAL` | `NOT NULL` | — | Total payment |
| `principal_amount` | `REAL` | `NOT NULL` | — | Principal portion |
| `interest_amount` | `REAL` | `NOT NULL` | `0.0` | Interest portion |
| `payment_date` | `TEXT` | `NOT NULL` | — | Payment timestamp |
| `account_id` | `TEXT` | `NOT NULL`, `FK -> accounts(id) ON DELETE RESTRICT` | — | Payment account |
| `transaction_id` | `TEXT` | Nullable | — | Primary ledger transaction ID |
| `notes` | `TEXT` | Nullable | — | Repayment notes |
| `created_at` | `TEXT` | `NOT NULL` | — | ISO-8601 timestamp |

### 3.12 `financial_goals`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `id` | `TEXT` | `PRIMARY KEY` | — | Goal UUID |
| `name` | `TEXT` | `NOT NULL` | — | Goal title |
| `target_amount` | `REAL` | `NOT NULL` | — | Target savings amount |
| `current_amount` | `REAL` | `NOT NULL` | `0.0` | Current saved amount |
| `target_date` | `TEXT` | `NOT NULL` | — | Target completion date |
| `linked_account_id` | `TEXT` | Nullable, `FK -> accounts(id) ON DELETE SET NULL` | — | Optional linked savings account |
| `icon` | `TEXT` | `NOT NULL` | `'savings'` | Icon identifier |
| `is_completed` | `INTEGER` | `NOT NULL` | `0` | Completion flag |

### 3.13 `investments`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `id` | `TEXT` | `PRIMARY KEY` | — | Investment UUID |
| `name` | `TEXT` | `NOT NULL` | — | Instrument name |
| `type` | `TEXT` | `NOT NULL` | — | `'fd'`, `'rd'`, `'mutual_fund'`, `'stock'`, `'bond'`, `'other'` |
| `account_id` | `TEXT` | Nullable, `FK -> accounts(id) ON DELETE SET NULL` | — | Linked funding account |
| `invested_amount` | `REAL` | `NOT NULL` | `0.0` | Cost basis |
| `current_value` | `REAL` | `NOT NULL` | `0.0` | Current market value |
| `expected_return_rate` | `REAL` | `NOT NULL` | `0.0` | Expected annual % |
| `start_date` | `TEXT` | `NOT NULL` | — | Start date |
| `maturity_date` | `TEXT` | Nullable | — | Maturity date |
| `frequency` | `TEXT` | Nullable | — | Contribution frequency |
| `maturity_amount` | `REAL` | Nullable | — | Expected maturity value |
| `notes` | `TEXT` | Nullable | — | Notes |
| `status` | `TEXT` | `NOT NULL` | `'active'` | `'active'`, `'matured'`, `'closed'` |
| `created_at` | `TEXT` | `NOT NULL` | — | ISO-8601 timestamp |
| `updated_at` | `TEXT` | `NOT NULL` | — | ISO-8601 timestamp |
| `is_deleted` | `INTEGER` | `NOT NULL` | `0` | Soft-delete flag |

### 3.14 `attachments`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `id` | `TEXT` | `PRIMARY KEY` | — | Attachment UUID |
| `transaction_id` | `TEXT` | Nullable, `FK -> transactions(id) ON DELETE CASCADE` | — | Linked transaction |
| `account_id` | `TEXT` | Nullable, `FK -> accounts(id) ON DELETE CASCADE` | — | Linked account |
| `file_name` | `TEXT` | `NOT NULL` | — | Sanitized base filename |
| `file_path` | `TEXT` | `NOT NULL` | — | Local file system path |
| `file_type` | `TEXT` | `NOT NULL` | — | MIME type |
| `file_size` | `INTEGER` | `NOT NULL` | `0` | File size in bytes |
| `uploaded_at` | `TEXT` | `NOT NULL` | — | ISO-8601 timestamp |

### 3.15 `account_adjustments`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `id` | `TEXT` | `PRIMARY KEY` | — | Adjustment UUID |
| `account_id` | `TEXT` | `NOT NULL`, `FK -> accounts(id) ON DELETE CASCADE` | — | Adjusted account |
| `previous_balance` | `REAL` | `NOT NULL` | — | Balance prior to adjustment |
| `new_balance` | `REAL` | `NOT NULL` | — | Target balance |
| `adjustment_amount` | `REAL` | `NOT NULL` | — | Absolute delta |
| `adjustment_type` | `TEXT` | `NOT NULL` | — | `'increase'` or `'decrease'` |
| `reason` | `TEXT` | `NOT NULL` | — | Audit reason |
| `created_at` | `TEXT` | `NOT NULL` | — | ISO-8601 timestamp |
| `transaction_id` | `TEXT` | Nullable, `FK -> transactions(id) ON DELETE SET NULL` | — | Linked adjustment transaction |

### 3.16 `audit_logs`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `id` | `TEXT` | `PRIMARY KEY` | — | Audit entry UUID |
| `entity_type` | `TEXT` | `NOT NULL` | — | `'TRANSACTION'`, `'ACCOUNT'` |
| `entity_id` | `TEXT` | `NOT NULL` | — | Target entity ID |
| `action` | `TEXT` | `NOT NULL` | — | `'CREATE'`, `'UPDATE'`, `'DELETE'` |
| `previous_value_json` | `TEXT` | Nullable | — | JSON snapshot prior to change |
| `new_value_json` | `TEXT` | Nullable | — | JSON snapshot after change |
| `timestamp` | `TEXT` | `NOT NULL` | — | ISO-8601 timestamp |

### 3.17 `settings`

| Column | SQLite Type | Constraints | Default | Description |
|---|---|---|---|---|
| `key` | `TEXT` | `PRIMARY KEY` | — | Setting key (`currency`, `theme_mode`, `has_seeded_demo`, `has_seen_onboarding`, `daily_reminder_enabled`, `daily_reminder_time`, `daily_reminder_prompted`) |
| `value` | `TEXT` | `NOT NULL` | — | String setting value |

---

## 4. Indexes Inventory

All 20 declared indexes in `DatabaseTables.createTableStatements`:

| Index Name | Table | Column(s) |
|---|---|---|
| `idx_transactions_date` | `transactions` | `date` |
| `idx_transactions_source` | `transactions` | `source_account_id` |
| `idx_transactions_dest` | `transactions` | `destination_account_id` |
| `idx_transactions_type` | `transactions` | `type` |
| `idx_transactions_category` | `transactions` | `category_id` |
| `idx_accounts_type` | `accounts` | `type` |
| `idx_accounts_user` | `accounts` | `user_id` |
| `idx_accounts_token` | `accounts` | `account_token` |
| `idx_users_email` | `users` | `email` |
| `idx_users_username` | `users` | `username` |
| `idx_sessions_user` | `user_sessions` | `user_id` |
| `idx_attachments_tx` | `attachments` | `transaction_id` |
| `idx_payment_records_status` | `payment_records` | `status` |
| `idx_payment_records_due` | `payment_records` | `due_date` |
| `idx_payment_records_schedule` | `payment_records` | `schedule_id` |
| `idx_investments_type` | `investments` | `type` |
| `idx_investments_account` | `investments` | `account_id` |
| `idx_investments_status` | `investments` | `status` |
| `idx_adjustments_account` | `account_adjustments` | `account_id` |
| `idx_adjustments_date` | `account_adjustments` | `created_at` |

---

## 5. Database Version & Migration History

- **Current Version**: `9` (`openDatabase(..., version: 9)` in `app_database.dart`).
- **Observed Migration Mechanism**: Rather than version-gated steps (`if (oldVersion < N)`), `onCreate`, `onUpgrade`, and `onOpen` all invoke `_upgradeSchema(db)`, `_createTables(db)`, `_upgradeSchema(db)`, and `cleanUntokenizedData(db)`.
- `_upgradeSchema(db)` executes 30+ `ALTER TABLE ... ADD COLUMN ...` and `CREATE TABLE IF NOT EXISTS ...` statements individually wrapped in `try { ... } catch (_) {}`, plus `UPDATE accounts SET user_id = 'usr_demo_primary' WHERE user_id IS NULL`.
- **Incremental Version History**: Prior schema versions `1` through `8` are **not preserved as discrete migration scripts** in the repository; only the cumulative schema version `9` state is inspectable.

---

## 6. Data Integrity & Identified Schema Risks

| Finding ID | Severity | Evidence | Risk Description | Recommended Action |
|---|---|---|---|---|
| **AUD-13** | High | `app_database.dart` L84–L372 | `onOpen` runs `_upgradeSchema` (ignoring all SQL exceptions) and `cleanUntokenizedData` (hard-deleting untokenized accounts and cascading to financial records) on every launch. | Replace catch-all `ALTER TABLE` blocks with strict versioned migrations (`oldVersion < N`) and replace destructive cleanup with an explicit non-destructive migration. |
| **AUD-14** | High | `app_database.dart` L98, `seed_data.dart` L173–L189 | `_ensureDemoUser(db)` runs in `onOpen` and `onUpgrade`, re-creating `usr_demo_primary` (`demouser` / `demo123`) with static salt `'s4lt_d3m0_2026'` even after user deletion or reset. | Remove `_ensureDemoUser` from `onOpen` in production builds; never seed static demo credentials automatically. |
| **AUD-15** | Medium | `database_tables.dart` | Direct `user_id` column exists only on `accounts`, `user_sessions`, and `sensitive_tokens`. `budgets`, `categories`, `financial_goals`, `investments`, `audit_logs`, and `settings` lack direct ownership columns. | Add `user_id` ownership columns before enabling multi-user or multi-device cloud sync. |
| **AUD-16** | Medium | `database_tables.dart` (`REAL` amounts) | All monetary columns (`amount`, `current_balance`, `opening_balance`, `principal`, etc.) use IEEE-754 `REAL` (`double`), risking binary floating-point rounding drift. | Migrate canonical storage to integer minor units (`INTEGER`) or fixed-decimal representations for sync readiness. |
| **AUD-17** | Medium | `app_database.dart` L43–L65 | `AppDatabase.inMemory()` omits `onConfigure` (`PRAGMA foreign_keys = ON`), meaning FK violations are not enforced during unit tests unless explicitly enabled. | Enable `PRAGMA foreign_keys = ON` in in-memory test initialization to catch FK bugs in CI/tests. |
| **AUD-18** | Low | `database_tables.dart` (`attachments.file_path`) | Stores absolute local file paths, which break across OS reinstalls, portable moves, or multi-device sync. | Store paths relative to the app attachments root and pair with content hashes/object keys for sync. |

---

## 7. Related Documents

- [01 - System Architecture Document](01_System_Architecture_Document.md)
- [06 - Offline Synchronization Documentation](06_Offline_Synchronization_Documentation.md)
- [10 - Backup, Recovery & Rollback Guide](10_Backup_Recovery_Rollback_Guide.md)
- Reference: [05_Database_Design.md](05_Database_Design.md)
