# PostgreSQL Database Design

**Status:** Initial V1 financial schema and additive V2 authentication/idempotency migration are implemented. The migration has not yet been executed against PostgreSQL in this environment.  
**Role:** Store data explicitly authorized for online access and synchronization. PostgreSQL does not replace the Flutter local operational database.

## 1. Current State

`backend/pom.xml` includes Spring Web, Security, Data JPA, Validation, and PostgreSQL driver. `application.yml` configures environment-provided JDBC access and Hibernate schema validation. Flyway V1 creates the central financial schema; V2 adds credential, refresh-session, idempotency, and owner sync cursor structures. Authentication, user-profile, and device APIs now use JPA. The financial schema remains ahead of its API/domain implementation.

## 2. Logical Model and Physical Types

Use the same logical fields, identity, ownership, currency, lifecycle, and synchronization concepts as SQLite. Recommended physical types:

- Entity and user IDs: `VARCHAR(128)` to accept immutable existing IDs and UUID strings for new entities.
- Monetary minor units: `BIGINT`; rates/ratios: exact `NUMERIC(p,s)` only where a rational or integer representation is not suitable.
- Currency code: `CHAR(3)` with a foreign key or check against a versioned currency catalog.
- Instants: `TIMESTAMPTZ`; date-only values: `DATE`.
- Booleans: `BOOLEAN`; lifecycle state: constrained `VARCHAR` or PostgreSQL enum only when lifecycle evolution is controlled.
- Audit and settings payloads: `JSONB`, schema-versioned and redacted.
- Attachment digest: `BYTEA` or a normalized fixed-length hex value.
- Concurrency revision: `BIGINT`; avoid unreviewed dependence on database-specific `xmin`.

## 3. Proposed Tables

### Identity and devices

- `users`: authenticated server identities, normalized unique email/username as policy permits, credential/provider metadata, lifecycle and audit fields.
- `devices`: owner, stable device ID, display name/platform, created/last-seen/revoked timestamps; one unique `(owner_id, device_id)`. Never store raw device secrets.

### Financial records

- `accounts`, `categories`, `transactions`, `budgets`, `recurring_transactions`, `payment_records`, `loans`, `loan_repayments`, `financial_goals`, `investments`, and `attachments`.
- Every financial entity has `owner_id`, stable `id`, `created_at`, `updated_at`, nullable `deleted_at`, and `server_revision` where synchronization applies.
- Transfers are transaction rows with type `transfer`; source/destination fields carry the transfer semantics. No duplicate transfer ledger table.
- `audit_logs` are append-only and carry owner, actor/device, entity reference, action, revisions, safe before/after JSON, and UTC event time.
- `settings` are user-owned non-secret preferences and versioned values.

### Synchronization

- `sync_receipts`: owner, device, idempotency key, payload hash, result code, applied revision, timestamp; unique `(owner_id, idempotency_key)`.
- `sync_change_log`: durable ordered change/revision records for pull requests and tombstones; key by owner and sequence/revision, with entity ID and payload/version.
- `sync_devices` can be represented by `devices` plus per-device cursor state if bounded retention and pull semantics permit. Do not duplicate device identity.

## 4. Ownership and Referential Integrity

- Each owner-scoped record has `owner_id NOT NULL`.
- Add `UNIQUE (owner_id, id)` on referenced parent tables.
- Use composite foreign keys such as `(owner_id, account_id) REFERENCES accounts(owner_id, id)` so a valid ID belonging to a different user cannot be referenced.
- Apply this pattern to transaction source/destination accounts and categories, loans/accounts, repayment loan/account/transaction, goals/accounts, investments/accounts, recurring accounts/categories, payment records, and attachments.
- Authentication derives owner from the verified security principal. Ignore or reject mismatching owner IDs in request payloads.
- Categories are owner-scoped; seed defaults as per-owner rows to keep relational ownership enforceable.
- Enforce same-owner transfer accounts and `source_account_id <> destination_account_id`.
- Deletion is tombstone-first for synchronized financial history; avoid cascading user deletion into ledger/audit rows.

## 5. Financial Constraints

- Amount minor units are positive for transaction, repayment, budget, goal, and investment amount fields unless a specific signed adjustment field is used.
- Currency code is explicit on each amount; no cross-currency sum without a conversion policy.
- Transfer has two distinct accounts and has destination amount/currency only when a conversion is recorded.
- Repayment amounts satisfy `payment_amount_minor = principal_amount_minor + interest_amount_minor` in the same currency.
- Loan outstanding balances and account balance projections update under a service transaction with optimistic locking or an explicit row lock where required.
- A duplicate sync mutation is rejected/returned as the previously applied result by unique idempotency key.
- Use `CHECK`, `UNIQUE`, and composite FK constraints as defense in depth; service validation remains necessary.

## 6. Index Strategy

Create indexes from observed query requirements and confirm using `EXPLAIN (ANALYZE, BUFFERS)` on representative data:

- Owner-scoped account and category lookup.
- Transactions by `(owner_id, occurred_at_utc DESC, id DESC)`, source/destination account, category, and type with date.
- Active recurring schedules by owner and next due date.
- Payment records by owner/status/due date.
- Budgets by owner and period.
- Loans/repayments by owner and account/loan/date.
- Goals and investments by owner/status/target or account.
- Attachments by owner and referenced entity.
- Audit by owner/entity/time.
- Unique idempotency constraint on `(owner_id, idempotency_key)` and index on per-device pull cursor.

Avoid redundant single-column indexes when a leading composite index supports actual query patterns; confirm after migration and production query telemetry.

## 7. Migration and Operations

- Use Flyway versioned SQL migrations; Hibernate `ddl-auto` remains `validate`.
- Migrations are additive first, transactionally applied where PostgreSQL supports it, with explicit locks/timeouts and pre/postconditions.
- Expand/backfill/contract when changing money representation or ownership constraints.
- A release must have a tested forward migration and documented recovery plan; do not drop or reset tables.
- Keep database credentials, encryption keys, token-signing keys, and attachment storage secrets in a managed secret store/environment, never Git.
- Use separate least-privilege roles for migration and runtime access.
- Configure backups, point-in-time recovery, retention, and restore drills before production financial data is stored.
- Audit access to financial records and minimize logs.

## 8. Data Lifecycle and Retention

- Soft deletion/tombstones remain available through the supported sync retention window.
- Idempotency receipts and sync change history have explicit retention based on retry and offline-device windows; expiry policy must not permit duplicate reapplication.
- Audit retention is governed by approved legal/product policy and is not coupled to normal user-visible record deletion.
- User deletion revokes devices/sessions first, then applies approved retention/anonymization rules.
- Attachments use encrypted object storage if introduced; PostgreSQL stores metadata and integrity digest, not large file payloads by default.

## 9. Readiness Gate

Before deploying this schema, approve:

1. Central identity linking and authorization model.
2. Cross-currency transfer representation and rounding rules.
3. Minor-unit conversion and treatment of legacy floating-point amounts.
4. Sync idempotency/revision/conflict and tombstone retention protocol.
5. Migration tool/deployment ownership and PostgreSQL test environment.

No PostgreSQL schema has been deployed or changed in this phase.
