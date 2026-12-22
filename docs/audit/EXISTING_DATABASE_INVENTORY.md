# Existing Database Inventory

## SQLite

- Engine: SQLite through `sqflite` mobile and `sqflite_common_ffi` desktop.
- Database name: `personal_finance_app.db` (installed/portable path resolution may differ).
- Logical version: 9.
- Foreign keys: enabled for production via `PRAGMA foreign_keys = ON`.
- In-memory test databases do not configure foreign keys explicitly.

## Tables

| Table | Primary Purpose | Important Columns | Relationships |
|---|---|---|---|
| `users` | Local profiles | id, email, username, password_hash, salt, reset_token | Referenced by accounts |
| `user_sessions` | 30-day session records | token, user_id, expires_at | `user_id -> users.id` |
| `accounts` | Financial accounts | id, user_id, account_token, opening/current balance, currency | `user_id -> users.id` |
| `categories` | Income/expense/transfer categories | id, name, type, icon, color, parent_id | Used by transactions/budgets |
| `transactions` | Ledger entries | source/destination account, type, amount, date, category, status | Account/category foreign keys |
| `budgets` | Category/overall spending limits | name, scope, period, amount_limit, dates | Category foreign key |
| `recurring_transactions` | Schedule templates | source/destination account, amount, frequency, next date | Accounts/categories |
| `payment_records` | Recurring execution history | schedule_id, transaction_id, status, due/execution dates | Schedule/transaction/account/category |
| `loans` | Loan and lending records | account_id, principal, interest, term, outstanding balance | Account |
| `loan_repayments` | Loan payment split | loan_id, payment/principal/interest, account, transaction | Loan/account |
| `financial_goals` | Savings targets | target/current amounts, linked account | Account |
| `investments` | Investment records | account_id, invested/current value, return, maturity | Account |
| `account_adjustments` | Balance reconciliation history | previous/new/adjustment balance, transaction_id | Account/transaction |
| `attachments` | Local file metadata | transaction_id, account_id, path, checksum-adjacent metadata | Transaction/account |
| `sensitive_tokens` | Masked account surrogate metadata | user_id, masked_value, tokenized_surrogate | Logical user/account linkage |
| `audit_logs` | Transaction/entity change history | entity type/id, action, previous/new JSON | No enforced entity foreign keys |
| `settings` | Key/value preferences | key, value | None |

## Relationships

- Accounts may belong to users.
- Transactions reference source accounts and optional destination/category accounts.
- Budgets reference categories.
- Recurring schedules reference accounts/categories.
- Payment records reference schedules, transactions, accounts, and categories.
- Loans reference accounts.
- Repayments reference loans/accounts.
- Goals reference linked accounts.
- Investments reference accounts.
- Adjustments reference accounts and optional transactions.
- Attachments reference transactions/accounts.

## Missing Constraints

- No `CHECK (amount > 0)` on money tables.
- No `CHECK` or enum constraints for transaction type/status.
- No `CHECK` for source/destination transfer inequality.
- Budgets, goals, investments, recurring transactions, and reports do not consistently include/enforce `user_id`.
- Most tables lack `ON DELETE` audit or ownership rules.
- No integer minor-unit money representation.
- No reconciliation-record table.
- No subcategory/tag/transaction-tag tables required by the PRD.
- No discrete migration history or schema migration test matrix.

## Migration Behavior

- `onCreate`, `onUpgrade`, and `onOpen` call `_upgradeSchema()` and `_createTables()`.
- `_upgradeSchema()` uses repeated `ALTER TABLE` attempts inside broad exception handlers.
- Missing table/column defects can therefore be silently swallowed.
- Startup also runs `cleanUntokenizedData()`, which permanently deletes rows.
- The same database version 9 is reused with additive repair behavior rather than ordered migration definitions.

## PostgreSQL

- PostgreSQL datasource variables are supported by Spring configuration.
- No JPA entities, Flyway/Liquibase migrations, schema DDL, or database tables are implemented.
- Status: scaffold only.
