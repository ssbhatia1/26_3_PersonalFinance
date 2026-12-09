# Database Entity Relationship Diagrams

## 1. Current SQLite Schema (As Implemented)

The current SQLite model has 17 tables. It does not contain `devices`, synchronization tables, transfer-specific columns beyond a transaction type and destination account, or owner columns on every financial table.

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
    categories o|--o{ recurring_transactions : "schedule category"
    recurring_transactions o|--o{ payment_records : "has payment records"
    transactions o|--o{ payment_records : "records execution"
    accounts ||--o{ payment_records : "source payment account"
    accounts o|--o{ payment_records : "destination payment account"
    accounts ||--o{ loans : "loan account"
    loans ||--o{ loan_repayments : "has repayments"
    accounts ||--o{ loan_repayments : "repayment account"
    transactions o|--o{ loan_repayments : "repayment transaction"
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
        string full_name
        string password_hash
        string salt
    }
    user_sessions {
        string token PK
        string user_id FK
        string expires_at
    }
    accounts {
        string id PK
        string user_id FK
        string name
        string type
        decimal current_balance
        string currency
    }
    categories {
        string id PK
        string name
        string type
        string parent_id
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
        string scope
        decimal amount_limit
        string start_date
        string end_date
    }
    recurring_transactions {
        string id PK
        string source_account_id FK
        string destination_account_id FK
        string category_id FK
        decimal amount
        string next_execution_date
    }
    payment_records {
        string id PK
        string schedule_id FK
        string transaction_id FK
        string source_account_id FK
        decimal amount
        string status
    }
    loans {
        string id PK
        string account_id FK
        decimal principal
        decimal outstanding_balance
        string status
    }
    loan_repayments {
        string id PK
        string loan_id FK
        string account_id FK
        string transaction_id
        decimal payment_amount
        decimal principal_amount
        decimal interest_amount
    }
    financial_goals {
        string id PK
        string linked_account_id FK
        decimal target_amount
        decimal current_amount
        string target_date
    }
    investments {
        string id PK
        string account_id FK
        decimal invested_amount
        decimal current_value
        string status
    }
    attachments {
        string id PK
        string transaction_id FK
        string account_id FK
        string file_path
        string file_type
    }
    account_adjustments {
        string id PK
        string account_id FK
        string transaction_id FK
        decimal previous_balance
        decimal new_balance
        decimal adjustment_amount
    }
    audit_logs {
        string id PK
        string entity_type
        string entity_id
        string action
        string timestamp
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
```

`audit_logs`, `settings`, and `sensitive_tokens` have no enforced foreign keys in the current schema. A nullable transfer destination is shown as optional. Some displayed current columns were added by cumulative upgrades; verify the exact installed schema with SQLite `PRAGMA table_info` before any migration.

## 2. Proposed Compatible Local and Central Logical Model

This is a target model, not an installed schema. SQLite uses `TEXT`/`INTEGER`; PostgreSQL uses `VARCHAR`/`BIGINT`/`TIMESTAMPTZ`/`JSONB`. All IDs are stable strings; newly generated shared IDs are UUIDs, while existing IDs remain unchanged.

<!-- mermaid-checked: every attribute is `<type> <name> [<key>] ["<description>"]` with at most one of PK/FK/UK, no \n in descriptions, no {} in descriptions, every relationship label is double-quoted -->
```mermaid
erDiagram
    users ||--o{ devices : "registers"
    users ||--o{ accounts : "owns"
    users ||--o{ categories : "owns"
    users ||--o{ transactions : "owns"
    users ||--o{ budgets : "owns"
    users ||--o{ recurring_transactions : "owns"
    users ||--o{ loans : "owns"
    users ||--o{ financial_goals : "owns"
    users ||--o{ investments : "owns"
    users ||--o{ attachments : "owns"
    users ||--o{ audit_logs : "owns history"
    users ||--o{ settings : "owns preferences"
    users ||--o{ sync_metadata : "has sync state"
    accounts ||--o{ transactions : "source account"
    accounts o|--o{ transactions : "destination account"
    categories o|--o{ transactions : "categorizes"
    categories o|--o{ budgets : "budget category"
    accounts o|--o{ budgets : "budget account"
    accounts ||--o{ recurring_transactions : "source schedule"
    accounts o|--o{ recurring_transactions : "destination schedule"
    recurring_transactions o|--o{ transactions : "generates"
    accounts ||--o{ loans : "loan account"
    loans ||--o{ loan_repayments : "has repayments"
    accounts ||--o{ loan_repayments : "repayment account"
    transactions o|--o{ loan_repayments : "repayment entry"
    accounts o|--o{ financial_goals : "linked goal account"
    accounts o|--o{ investments : "investment account"
    transactions o|--o{ attachments : "transaction attachment"
    accounts o|--o{ attachments : "account attachment"
    devices ||--o{ sync_metadata : "tracks cursor"
    users {
        string id PK
        string email UK
        string full_name
        string created_at
    }
    devices {
        string id PK
        string owner_id FK
        string device_id
        string revoked_at
    }
    accounts {
        string id PK
        string owner_id FK
        string name
        bigint opening_balance_minor
        bigint current_balance_minor
        string currency_code
        string deleted_at
    }
    categories {
        string id PK
        string owner_id FK
        string name
        string type
    }
    transactions {
        string id PK
        string owner_id FK
        string source_account_id FK
        string destination_account_id FK
        string category_id FK
        string type
        bigint amount_minor
        string currency_code
        bigint destination_amount_minor
        string occurred_at_utc
        string timezone_id
        string idempotency_key
    }
    budgets {
        string id PK
        string owner_id FK
        string category_id FK
        string account_id FK
        bigint amount_minor
        string currency_code
        string start_date
        string end_date
    }
    recurring_transactions {
        string id PK
        string owner_id FK
        string source_account_id FK
        string category_id FK
        bigint amount_minor
        string currency_code
        string next_execution_date
    }
    loans {
        string id PK
        string owner_id FK
        string account_id FK
        bigint principal_minor
        bigint outstanding_minor
        string currency_code
    }
    loan_repayments {
        string id PK
        string owner_id FK
        string loan_id FK
        string transaction_id FK
        bigint payment_minor
        bigint principal_minor
        bigint interest_minor
    }
    financial_goals {
        string id PK
        string owner_id FK
        string linked_account_id FK
        bigint target_minor
        bigint current_minor
        string currency_code
    }
    investments {
        string id PK
        string owner_id FK
        string account_id FK
        bigint invested_minor
        bigint current_value_minor
        string currency_code
    }
    attachments {
        string id PK
        string owner_id FK
        string transaction_id FK
        string account_id FK
        string storage_ref
        string checksum_sha256
    }
    audit_logs {
        string id PK
        string owner_id FK
        string actor_device_id FK
        string entity_type
        string entity_id
        string occurred_at_utc
    }
    settings {
        string id PK
        string owner_id FK
        string setting_key
        string value_json
    }
    sync_metadata {
        string id PK
        string owner_id FK
        string device_id FK
        string entity_type
        string entity_id
        bigint server_revision
        string idempotency_key
    }
```

In the target model a transfer is a `transactions` row whose type is `transfer`; the destination fields and checks enforce transfer shape. `sync_metadata` represents logical sync cursor/receipt state; implement separate local outbox and central idempotency/change-log tables when the sync protocol is approved.
