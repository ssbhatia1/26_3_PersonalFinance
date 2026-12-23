# Online / Offline Gap Analysis

**Audit date:** 2026-12-22. This compares source behavior in PostgreSQL/Spring, local SQLite, and the Flutter client. “Both” means both persist something; it does not imply schema or behavior parity.

## Feature coverage

| Feature | SQLite/offline | PostgreSQL/backend | Connected sync / remote use | Gap |
|---|---|---|---|---|
| Authentication | Local user/session flow and SQLite user data | Registration/login/JWT/refresh/devices | Backend auth and session methods in `BackendSyncClient`; local account link is separately stored | Two identity/session domains need explicit linking, logout and migration policy |
| Profile/settings | Local preferences/profile | User profile and JSONB settings APIs | No settings sync entity; Flutter settings primarily read/write local DB | Values can diverge; whitelist/type validation differs |
| Accounts | CRUD, balances in SQLite `REAL` | CRUD with integer minor units and audit | Outbox/sync API supports account | REST writes not captured in server feed; money conversion/scale mismatch |
| Transactions | CRUD and balance changes in SQLite `REAL` | CRUD, atomic balance deltas in minor units | Outbox/sync API supports transaction | Same REST feed gap; round-trip uses conversion to/from minor units |
| Categories | CRUD local | CRUD server | Outbox/sync API supports category | Same REST feed gap; parent/deletion behavior needs parity |
| Budgets | Local CRUD/calculation in `REAL` | CRUD and server spend query in minor units | No sync entity/API operation | Local and server copies diverge |
| Loans/repayments | Local repayment/payment records in `REAL` | Loan and repayment APIs, minor units and idempotency | No sync entity/API operation | Repayment history/balance and interest logic cannot converge |
| Investments | Local CRUD and calculations in `REAL` | CRUD/summary in backend | No sync entity/API operation | Static/current value and return calculations diverge |
| Goals | Local goals and linked account behavior in `REAL` | CRUD/summary backend | No sync entity/API operation | Progress divergence and linked-account lifecycle mismatch |
| Recurring | Local schedule/payment records and local due processing | Backend schedules and scheduled processor | No sync entity/API operation | Independent execution can miss or duplicate occurrences |
| Dashboard | Local queries and aggregate UI | Backend dashboard endpoint | Remote snapshot client/provider present | Local and server snapshots may represent different populations/currencies |
| Reports | Local reports and exports | Backend reports APIs | Frontend reports are primarily local | Backend report parity and offline/online source selection incomplete |
| Notifications | Local reminders/settings | In-app notification API and settings | No demonstrated remote push delivery | Reminder and notification state differ by device |
| Attachments | Local metadata/files and previews | No implementation | None | Local paths/files are unavailable to remote devices and server backups |
| Backup/restore | Local JSON/CSV export/import and validation | No implementation | None | Cloud records/blobs lack server backup/restore path |

## Persistence and money representation

- PostgreSQL financial amounts are primarily `BIGINT` minor units (`amount_minor`, `*_minor`), with rates/percentages as numeric/`BigDecimal`. Schema/migrations: `backend/src/main/resources/db/migration/V1__initial_financial_sync_schema.sql` through `V4__reports_local_date_index.sql`.
- SQLite financial amounts are frequently `REAL`; examples include accounts, transactions, budgets, loans, repayments, goals, investments and recurring/payment rows in `frontend/lib/core/database/database_tables.dart` and additive definitions in `frontend/lib/core/database/app_database.dart`.
- The client sync coordinator translates selected transaction/account amounts to minor units and pulls back to `double`; it does not provide full feature coverage. Currency decimal digits are not a universal two-digit rule, so use the ISO currency exponent or a product-level supported-currency contract.
- A planned conversion must be additive/migration-backed, preserve historical values and define rounding and overflow handling. Do not alter current Flutter screens as part of this backend audit.

## Sync behavior actually present

1. Local changes in supported entities are recorded in the SQLite outbox with owner/entity/id/idempotency metadata; coordinator retries, applies acknowledgements, pulls server revisions and records conflicts.
2. Server push requires active user/device, validates payload version and supported entity/operation, checks base revision, serializes mutations with advisory locks, stores idempotency receipts, and writes `sync_change_log` rows.
3. Server pull is owner-scoped, cursor-based and bounded to 200 rows; it can optionally validate a device. Acknowledge rejects future cursors and updates per-device cursor.
4. Server supports only `category`, `account`, `transaction` (see `SyncService.apply`). Budgets, loans, repayments, investments, goals, recurring items, settings, notifications, attachments and backup are out of scope today.
5. Ordinary REST CRUD services do not write `sync_change_log`; only `SyncService` does. Consequently a change made directly through a REST CRUD endpoint does not become a pull event for other devices. Cloud dashboard reads do not repair this gap.
6. Retryable HTTP statuses are identified by `BackendSyncClient`; operation-level conflicts/rejections are returned as results. The client has conflict storage and retry scheduling, but complete automatic resolution is not implied.
7. Device revocation is checked during push and on device-aware pull/status/ack. Pull permits a missing device header, so authentication is still required but that request is not device-bound.

## Conflict, retry, and duplicate assessment

- **Duplicate prevention:** Server receipt key is owner-scoped, payload-hashed and protected by a per-owner advisory lock. A changed payload under the same key conflicts. Loan repayment has a separate idempotency repository/API contract. Local outbox keys and recovery state are implemented.
- **Conflict:** Server compares `baseRevision` to current entity revision and returns conflict; the client records conflicts. This is optimistic conflict detection, not field-level merge or user-visible resolution proof.
- **Retry:** Client retries eligible network/server outcomes and recovers in-flight mutations. Verify exponential backoff/jitter, retry exhaustion, app restart and permanent rejection behavior from sync tests before relying on them operationally.
- **Change-feed durability:** Change feed is transactionally written with sync push, but normal backend CRUD bypasses it. This is the largest correctness defect in online/offline parity.
- **Receipt/cursor lifecycle:** No retention/compaction policy was found in inspected migrations/services. `status()` exposes `acknowledgedOperations` from a receipt count, which does not represent a pending count; clarify field semantics and scale behavior.
- **Ownership:** Server repositories and direct mutation services use owner predicates; PostgreSQL also has owner FKs/composite relation constraints. Local queries use user IDs inconsistently across older repositories, so run account-switch and cross-user tests across every local DAO.

## Required target behavior

1. Every accepted server mutation must atomically publish a versioned change event, whether created through REST, sync push, scheduler, or internal service.
2. Each entity needs a declared source of truth, canonical ID, owner, currency/date representation, soft-delete/tombstone behavior, schema version and conflict policy.
3. Local and backend amounts need an explicit exact conversion contract and migration plan before expanding sync coverage.
4. Recurring execution needs a single authority or globally idempotent occurrence identity that safely reconciles offline replay.
5. Attachments and backup require their own secure storage/lifecycle design, not just JSON fields in the existing sync payload.
6. Integration tests must exercise PostgreSQL migrations and concurrent sync behavior against the dedicated database; the current run could not verify those behaviors.

## Priority order

See [IMPLEMENTATION_ROADMAP.md](IMPLEMENTATION_ROADMAP.md). Start with server change capture and precise money/sync contract, then expand one entity group at a time. Defer attachment and backup APIs until their storage and restore security decisions are written down.
