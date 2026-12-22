# Data Architecture & Persistence Layer

The Flutter client currently stores local financial data in SQLite, while the Spring Boot backend is configured for PostgreSQL but has no implemented entities or repositories. The local schema contains 17 tables and uses hand-written `sqflite` access; backend JPA is present as a dependency but not yet used by feature code.

## Database Configuration

| Service/Module | DB Type | Profile | Driver | Connection | Migration Tool |
|---|---|---|---|---|---|
| Flutter local store | SQLite | Mobile and desktop runtime | `sqflite`, `sqflite_common_ffi` | App-managed `personal_finance_app.db` path | `AppDatabase` version 9 callbacks; no formal migration framework |
| Backend | PostgreSQL | `dev` | PostgreSQL JDBC | `DB_URL`, `DB_USERNAME`, `DB_PASSWORD`; local URL fallback in dev config | None implemented; migration directory contains README only |
| Backend | PostgreSQL | `prod` | PostgreSQL JDBC | Required environment/secret injection | None implemented; Hibernate validates schema |
| Backend tests | No dedicated test database profile found | Test | N/A | Existing tests cover response helper only | None |

Connection pool details and PostgreSQL schema initialization are not configured in the inspected source. No database seed SQL is present for the backend. Flutter seeds local categories/users programmatically.

## Data Ownership per Service

| Service | Tables Owned | ORM Framework | Caching | Notes |
|---|---|---|---|---|
| Flutter accounts | `accounts`, account-related sensitive token rows, adjustments | Hand-written sqflite repository | None detected | `accounts.user_id` exists but nullable |
| Flutter transactions | `transactions`, transaction audit records | Hand-written sqflite repository | None detected | Includes transfer rows; balances updated in transaction workflow |
| Flutter categories | `categories` | Hand-written sqflite repository | None detected | No owner column |
| Flutter budgets | `budgets` | Hand-written sqflite repository | None detected | No owner column |
| Flutter recurring | `recurring_transactions`, `payment_records` | Hand-written sqflite repository | None detected | Payment query ownership is incomplete |
| Flutter loans | `loans`, `loan_repayments` | Hand-written sqflite repository | None detected | Repayment workflow requires atomicity review |
| Flutter goals | `financial_goals` | Hand-written sqflite repository | None detected | No owner column |
| Flutter investments | `investments` | Hand-written sqflite repository | None detected | Optional account relation |
| Flutter attachments | `attachments` and local files | Hand-written sqflite plus filesystem | None detected | Backup does not include physical file bytes |
| Flutter authentication/settings | `users`, `user_sessions`, `settings` | Hand-written sqflite and SharedPreferences | SharedPreferences session/settings | Local-only credentials and session behavior |
| Spring Boot backend | No financial tables implemented | Spring Data JPA dependency only | None detected | Feature packages are mostly placeholders |

## Entity Model

See [the current schema and proposed compatible ER diagrams](../../../../../docs/database/ER_DIAGRAM.md). Backend JPA entity and repository classes were not found. The existing Flutter schema is documented in `frontend/lib/core/database/database_tables.dart`.

<!-- mermaid-checked: every attribute is `<type> <name> [<key>] ["<description>"]` with at most one of PK/FK/UK, no \n in descriptions, no {} in descriptions, every relationship label is double-quoted -->
```mermaid
erDiagram
    users ||--o{ accounts : "owns"
    users ||--o{ user_sessions : "has sessions"
    accounts ||--o{ transactions : "source account"
    accounts o|--o{ transactions : "destination account"
    categories o|--o{ transactions : "categorizes"
    categories o|--o{ budgets : "budget category"
    accounts ||--o{ recurring_transactions : "source schedule"
    accounts o|--o{ recurring_transactions : "destination schedule"
    recurring_transactions o|--o{ payment_records : "has records"
    transactions o|--o{ payment_records : "records execution"
    accounts ||--o{ loans : "loan account"
    loans ||--o{ loan_repayments : "has repayments"
    accounts ||--o{ loan_repayments : "repayment account"
    accounts o|--o{ financial_goals : "linked account"
    accounts o|--o{ investments : "investment account"
    transactions o|--o{ attachments : "transaction attachment"
    accounts o|--o{ attachments : "account attachment"
    accounts ||--o{ account_adjustments : "has adjustments"
    transactions o|--o{ account_adjustments : "adjustment transaction"
    users {
        string id PK
        string email UK
        string username UK
    }
    accounts {
        string id PK
        string user_id FK
        string name
        decimal current_balance
        string currency
    }
    categories {
        string id PK
        string name
        string type
    }
    transactions {
        string id PK
        string source_account_id FK
        string destination_account_id FK
        string category_id FK
        string type
        decimal amount
        string date
    }
    budgets {
        string id PK
        string category_id FK
        decimal amount_limit
        string start_date
        string end_date
    }
    recurring_transactions {
        string id PK
        string source_account_id FK
        string category_id FK
        decimal amount
        string next_execution_date
    }
    payment_records {
        string id PK
        string schedule_id FK
        string transaction_id FK
        decimal amount
        string status
    }
    loans {
        string id PK
        string account_id FK
        decimal principal
        decimal outstanding_balance
    }
    loan_repayments {
        string id PK
        string loan_id FK
        string account_id FK
        decimal payment_amount
        decimal principal_amount
        decimal interest_amount
    }
    financial_goals {
        string id PK
        string linked_account_id FK
        decimal target_amount
        decimal current_amount
    }
    investments {
        string id PK
        string account_id FK
        decimal invested_amount
        decimal current_value
    }
    attachments {
        string id PK
        string transaction_id FK
        string account_id FK
        string file_path
    }
    account_adjustments {
        string id PK
        string account_id FK
        string transaction_id FK
        decimal adjustment_amount
    }
    audit_logs {
        string id PK
        string entity_type
        string entity_id
        string action
    }
    settings {
        string key PK
        string value
    }
    sensitive_tokens {
        string token_id PK
        string user_id
        string tokenized_surrogate
    }
    user_sessions {
        string token PK
        string user_id FK
        string expires_at
    }
```

## Key Repository Methods

| Service | Repository | Notable Methods | Purpose |
|---|---|---|---|
| Accounts | `AccountRepository` (`frontend/lib/features/accounts/data/repositories/account_repository.dart`) | `getAccounts`, `adjustAccountBalance`, net-worth/account summary methods | Account queries, balance adjustment, financial summary |
| Transactions | `TransactionRepository` (`frontend/lib/features/transactions/data/repositories/transaction_repository.dart`) | `createTransaction`, `updateTransaction`, `deleteTransaction`, `getTransactions`, cash-flow/report aggregations | Ledger writes, balance effects, and filtered/aggregate reads |
| Budgets | `BudgetRepository` (`frontend/lib/features/budgets/data/repositories/budget_repository.dart`) | Budget period and spending aggregation methods | Budget definitions and actual progress |
| Recurring | `RecurringRepository` (`frontend/lib/features/recurring_transactions/data/repositories/recurring_repository.dart`) | Schedule processing and payment lifecycle methods | Due schedule and payment records |
| Loans | `LoanRepository` (`frontend/lib/features/loans/data/repositories/loan_repository.dart`) | Repayment and outstanding-balance methods | Loan and repayment persistence |
| Goals | `GoalRepository` (`frontend/lib/features/financial_goals/data/repositories/goal_repository.dart`) | Goal CRUD and contribution/withdrawal | Goal tracking |
| Investments | `InvestmentRepository` (`frontend/lib/features/investments/data/repositories/investment_repository.dart`) | Investment summary/CAGR and scoped list queries | Portfolio reads and persistence |
| Backup/settings | `SettingsRepository` (`frontend/lib/features/settings/data/repositories/settings_repository.dart`) | `exportFullBackupJson`, `importBackupJson`, CSV operations | Data export and restore |
| Backend | No repositories found | N/A | JPA dependency is not yet used by feature modules |

## Caching Strategy

No application-level cache, Spring Cache provider, Redis, Hibernate second-level cache, or query-result cache was found. SQLite is the local persistence store, not a cache. Riverpod holds UI state but is not a durable or cross-session cache.

## Data Ownership Boundaries

The Flutter process uses one local SQLite database. It is the only implemented operational persistence boundary. Backend PostgreSQL is a configured target but currently has no live application data model or cross-service data access. There is no HTTP sync client, outbox, idempotency store, or server revision implementation. Existing ownership is not consistently enforced across local financial tables.

### Data Classification & Sensitivity

| Entity | Sensitive Fields | Classification (PII/PHI/PCI/None) | Controls in Place |
|---|---|---|---|
| `users` | email, full name, password hash, salt, reset token | PII and authentication secrets | Password hash exists but uses a custom low iteration count; reset/session data is not consistently protected |
| `accounts` | institution, balances, masked reference, notes | Sensitive financial data and PII-adjacent | Masking/tokenization exists; SQLite is not encrypted at rest |
| `transactions` | amounts, payee/payer, descriptions, reference, notes | Sensitive financial data and PII | Local database is not encrypted; no server implementation |
| `attachments` | local file path, file content reference | Potential PII/financial documents | Files are local; backup does not bundle bytes; no encryption-at-rest demonstrated |
| `audit_logs` | prior/new JSON snapshots | Sensitive financial data | No field-level encryption or retention controls demonstrated |

No health data was detected. Full payment-card numbers should not be stored; current schema only defines masked reference, but input paths require verification. Local JSON backup currently includes authentication fields and is not encrypted.
