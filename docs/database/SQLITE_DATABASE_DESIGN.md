# SQLite Database Design

**Status:** Additive SQLite v11 sync foundation implemented; financial-model expansion remains proposed.
**Operational role:** Primary store for Flutter workflows, including all offline reads and writes.  
**Current baseline:** SQLite schema version 11. Legacy financial tables remain unchanged; v10 added three sync tables and v11 added account-link metadata and outbox base revisions.

## 1. Existing Schema Summary

The original financial schema has 17 tables: `users`, `user_sessions`, `accounts`, `categories`, `transactions`, `budgets`, `recurring_transactions`, `payment_records`, `loans`, `loan_repayments`, `financial_goals`, `investments`, `attachments`, `account_adjustments`, `audit_logs`, `settings`, and `sensitive_tokens`. Version 10 adds `devices`, `sync_outbox`, and `sync_state`; version 11 adds `sync_account_links`; total is 21 tables.

- Primary keys are `TEXT`; generated IDs are a mixture of UUIDs and prefixed strings.
- Monetary values use SQLite `REAL`; amounts are Dart `double`.
- Account currency exists, but transactions and most other monetary entities have no explicit currency.
- Ownership is incomplete: accounts optionally have `user_id`, while most financial tables do not.
- Transfers are transaction rows with `type='transfer'`, source and destination account IDs, and one amount; there is no separate transfer table.
- Account balances are persisted as `current_balance` and adjusted by repository operations.
- Production and in-memory SQLite now enable foreign keys.
- The legacy `_upgradeSchema()` still uses broad exception catches around old additive DDL. New v10/v11 sync DDL is isolated in versioned migrations and failures propagate.
- Startup no longer calls `cleanUntokenizedData()`. The explicit legacy cleanup method remains available and is not part of v10 migration.

The complete current physical schema is in `frontend/lib/core/database/database_tables.dart`. Do not infer the current production DB layout from design documents alone.

## 2. Target Logical Model

SQLite and PostgreSQL use the same domain entities, identifiers, ownership semantics, money units, lifecycle fields, and synchronization identity. Physical types differ only where required by each engine:

| Logical concept | SQLite target | PostgreSQL target |
|---|---|---|
| Entity identifier | `TEXT` | `VARCHAR(128)` |
| Exact money | signed `INTEGER` minor units | `BIGINT` minor units |
| Currency | `TEXT` ISO 4217 code | `CHAR(3)` ISO 4217 code |
| Instant | ISO-8601 UTC text | `TIMESTAMPTZ` |
| Calendar date | `YYYY-MM-DD` text | `DATE` |
| Boolean | `INTEGER CHECK (value IN (0,1))` | `BOOLEAN` |
| Structured audit/settings payload | validated JSON text | `JSONB` |
| SHA-256 digest | 32-byte BLOB or normalized 64-char hex | `BYTEA` or normalized 64-char hex |

Use UUID v4 strings for newly created cross-device entities and mutation IDs. Preserve existing text IDs exactly and immutably; existing prefixed IDs are valid legacy identifiers and must not be rewritten merely to satisfy the new convention. The central database must therefore use a compatible string ID type rather than a UUID-only column until an explicit, lossless ID migration is approved.

All owner-scoped records carry a non-null `owner_id`. For local data this is the local profile ID; in the central store it maps to the authenticated server user ID. Copy system categories into each user's category set so financial foreign keys can enforce same-owner references without a global-category ownership exception.

**Compatibility status:** v11 adds account-link metadata and an outbox base revision to the owner/device-scoped sync foundation. Existing financial tables do not yet all have owner IDs, explicit transaction currencies, or minor-unit values. Consequently, the complete financial schema is not yet ready for cross-device synchronization; do not enqueue legacy financial rows until their ownership and currency are resolved under a later approved migration.

## 3. Monetary Representation

- Replace binary floating-point storage with signed integer minor units, paired with an explicit ISO 4217 currency code.
- The currency exponent is determined from a versioned ISO 4217 registry. Do not assume every currency uses two fractional digits.
- Use a signed 64-bit range with application-level overflow checks.
- Keep account balances in the account currency; transaction amount is in the source account currency.
- A transfer to a different currency records source amount/currency and destination amount/currency plus the exact agreed conversion quote representation. The initial release should reject cross-currency transfers unless a user-confirmed quote and rounding policy are present.
- Loan, repayment, goal, budget, and investment amounts include currency and cannot be summed across currencies without an explicit conversion policy.
- `current_balance_minor` is a query projection, not a second authority: write it atomically with ledger changes and periodically reconcile against opening balance plus ledger deltas.

### Legacy amount conversion gate

Existing `REAL` values may contain binary rounding artifacts and do not reliably record the original currency exponent. Do not bulk-round or replace current fields without approval. Use an expand/backfill/verify/contract process, compare old/new aggregates by account and currency, report every non-exact conversion, and retain the original value or a recoverable snapshot until conversion is approved and verified.

## 4. Proposed Tables and Constraints

The target entities and columns are defined in [Data Dictionary](DATA_DICTIONARY.md). SQLite constraints should include:

- `PRIMARY KEY (id)` on each entity; unique `(owner_id, id)` to support composite ownership foreign keys.
- `FOREIGN KEY (owner_id) REFERENCES users(id)` for every owner-scoped row.
- Composite foreign keys `(owner_id, account_id)` to `(owner_id, id)` for account-linked records, and equivalent category/loan/device/schedule/transaction relationships.
- `CHECK (amount_minor > 0)` for positive amount records; separate signed deltas only where a balance-adjustment model requires them.
- `CHECK` constraints on transaction type, transaction status, payment status, account status, currency code format, repayment arithmetic, and transfer endpoint inequality.
- Transfers stay in `transactions`, with explicit transfer fields; do not duplicate them in another ledger table.
- `UNIQUE (owner_id, device_id)` and `UNIQUE (owner_id, idempotency_key)` where appropriate.
- Attachments must reference at least one owning record; if both transaction and account are set, verify they belong to the same owner.
- Audit events are append-only by application policy and have no cascading delete from user-owned financial records.

SQLite `CHECK` expressions cannot reliably enforce every cross-row rule. Enforce those rules in a single transaction in the application and with composite foreign keys where possible.

## 5. Query-Driven Indexes

Keep indexes that correspond to known query patterns; validate each candidate using `EXPLAIN QUERY PLAN` against a representative fixture before shipping:

- `accounts(owner_id, is_deleted, status)`
- `transactions(owner_id, occurred_at_utc DESC, id DESC)`
- `transactions(owner_id, source_account_id, occurred_at_utc DESC)`
- `transactions(owner_id, destination_account_id, occurred_at_utc DESC)`
- `transactions(owner_id, category_id, occurred_at_utc DESC)`
- `transactions(owner_id, type, occurred_at_utc DESC)`
- `recurring_transactions(owner_id, is_active, next_execution_date)`
- `payment_records(owner_id, status, due_date)`
- `budgets(owner_id, start_date, end_date, is_deleted)`
- `loans(owner_id, account_id, status)`
- `loan_repayments(owner_id, loan_id, payment_date DESC)`
- `financial_goals(owner_id, target_date, is_completed)`
- `investments(owner_id, account_id, status)`
- `attachments(owner_id, transaction_id)` and `attachments(owner_id, account_id)`
- `audit_logs(owner_id, entity_type, entity_id, occurred_at_utc DESC)`
- `sync_outbox(status, next_attempt_at, created_at)` and unique idempotency indexes.

Retain existing indexes until query plans prove them redundant; drop no existing index/table during an additive migration.

## 6. Date, Timezone, and History

- Instants such as transaction occurrence, audit creation, sync receipt, and device activity are stored in UTC.
- Store `occurred_at_utc` as an instant and retain the user's IANA `timezone_id` plus a `local_date` snapshot for user-entered date-only financial events and reproducible reports.
- Budgets, due dates, and goal target dates are calendar dates (`YYYY-MM-DD`), not UTC-midnight timestamps.
- Serialize API instants as RFC 3339 UTC; preserve the originating timezone identifier separately where local-day interpretation matters.
- Store ledger edits as append-only audit events with actor/device, entity ID, action, revision, timestamp, and before/after snapshots with secrets redacted.
- A corrected transaction is an auditable update or reversal plus replacement; do not erase accounting history.

## 7. Offline and Synchronization Tables

- `devices`: local device identity and server registration metadata; no plaintext device secret.
- `sync_outbox` (SQLite only): durable mutation envelope committed in the same SQLite transaction as the local change; includes mutation UUID, owner, device, entity, operation, payload version, idempotency key, attempts, and retry time.
- `sync_state` (SQLite): per entity last acknowledged server revision and sync state.
- `sync_receipts`/idempotency records (central only): unique owner-scoped idempotency key and server result/revision.
- The client never waits for the server to commit a local financial mutation.
- Session credentials, refresh tokens, and private device keys belong in platform secure storage, not settings, backups, or sync payloads.

## 8. Retention and Deletion

- Financial rows use tombstones (`deleted_at`, `updated_at`, revision) for synchronization; do not hard-delete synchronized ledger rows during ordinary app operation.
- Local `clear all data` is explicit, confirmed, and preceded by an optional user backup; it must not run on startup.
- User erasure is a controlled workflow: revoke sessions/devices, retain only legally required records according to policy, anonymize where appropriate, and erase attachments and backups when eligible.
- Audit retention is policy/configuration-driven and access-controlled; avoid indefinite retention by accident.
- Attachment files use explicit retention and cleanup only after reference counts/tombstone windows are satisfied.
- Settings are user-scoped, but secrets are excluded from settings and backups.

## 9. Migration Rules

See [Migration Strategy](MIGRATION_STRATEGY.md). Required rules: version every migration, make each migration transactional where supported, backup before rewriting tables, preserve IDs/rows, validate FK and money invariants before advancing the schema version, and fail loudly rather than swallowing DDL errors.

## 10. Verification Status

SQLite v10 migration tests run against a synthetic version 9 file database containing representative rows for every legacy table. The tests verify table/row/ID preservation, repeatability, foreign-key and integrity checks, owner-scoped device references, and idempotency uniqueness. No production database was opened or modified. PostgreSQL uses a separate Flyway V1 baseline; Testcontainers integration test is present but requires Docker and is currently skipped in this environment.
