# Module Completeness Matrix

**Audit date:** 2026-12-22. “Implemented” means source behavior exists; it does not imply production readiness or a successful PostgreSQL run. Priorities: P0 critical, P1 high, P2 medium, P3 low. Exact paths are repository-relative.

## Summary

| Module | Backend | Offline SQLite | Backend API / Flutter integration | Completeness |
|---|---|---|---|---|
| Authentication/devices | Implemented | Local login/session also exists | Auth/device APIs connected in sync client | Partial; local and cloud identity/session models are separate |
| Users/settings | Implemented | Implemented | Backend profile/settings endpoints exist; limited sync coverage | Partial |
| Accounts | Implemented | Implemented | REST and sync push/pull | Partial due to non-sync REST writes and inconsistent money representation |
| Transactions | Implemented | Implemented | REST and sync push/pull | Partial; same sync-feed and precision gaps |
| Categories | Implemented | Implemented | REST and sync push/pull | Partial; same sync-feed gap |
| Budgets | Implemented | Implemented | Backend CRUD/reporting; no sync | Partial |
| Loans/repayments | Implemented | Implemented | Backend APIs; no sync | Partial; interest model scope and parity need validation |
| Investments | Implemented | Implemented | Backend APIs; no sync | Partial |
| Financial goals | Implemented | Implemented | Backend APIs; no sync | Partial |
| Recurring transactions | Implemented + scheduler | Implemented + local execution | Backend APIs; no sync | Partial; two execution authorities and idempotency need cross-store design |
| Dashboard | Implemented | Implemented | Backend endpoint/client read path | Partial; remote snapshot supplements local data |
| Reports | Implemented | Implemented | Backend reports exist; frontend largely local | Partial |
| Notifications | Implemented in-app API | Local reminders/notifications | Backend in-app API; no push delivery implementation seen | Partial |
| Synchronization | Implemented narrow protocol | Outbox, state, conflicts, retry records | Client and PostgreSQL endpoints | Partial/high risk: only 3 entity types; server change capture is incomplete |
| Attachments | No backend implementation | Local models/repository/file handling | No backend endpoint integration | Missing backend |
| Backup/restore | No backend implementation | Local export/import and validation | Local only | Missing backend |
| Audit | Implemented | Implemented | Backend audit query, local audit | Partial; retention/privacy and wider module coverage need review |
| Scheduling | Implemented | Local recurring processing | Backend scheduler | Partial; verify clustered execution and exactly-once expectations |

## Detailed findings

### Authentication and device management — P1

- **Existing implementation:** Register/login, PBKDF2 password verification, JWT access tokens, hashed rotating refresh tokens, reuse-family revocation, logout, device listing/revocation, rate-limit filter and audit events.
- **Missing / risk:** No cross-platform single identity migration from local SQLite users; operational key rotation/revocation strategy is not represented in app configuration. Public OpenAPI/Swagger paths are allowed by the security chain. Review rate limiter deployment behavior and test coverage.
- **Files:** `backend/src/main/java/com/personalfinance/features/authentication/{controller,service,repository,entity,dto}/*`; `backend/src/main/java/com/personalfinance/common/config/SecurityConfig.java`; `backend/src/main/java/com/personalfinance/common/security/AuthenticationRateLimitFilter.java`; `backend/src/main/resources/db/migration/V1__initial_financial_sync_schema.sql`; `V2__authentication_and_idempotency.sql`; Flutter `frontend/lib/core/sync/backend_sync_client.dart`, `frontend/lib/core/sync/backend_session_storage.dart`, `frontend/lib/features/authentication/data/session_token_storage.dart`.
- **Business impact:** Session/device compromise and inconsistent local/cloud identities affect all cloud records.
- **Required changes:** Document/manage key rotation; decide production API docs policy; test refresh reuse, revoked device, ownership, and concurrent refresh behavior; define account-link lifecycle.
- **Tests needed:** `AuthenticationApiIntegrationTest`, device API tests, token rotation/reuse tests, account-link multi-user integration tests.

### Users and settings — P2

- **Existing implementation:** Profile read/update and JSONB settings read/update are owner-scoped; whitelist of supported keys and defaults.
- **Missing / risk:** Settings validation enforces only select enum/range checks; several keys accept arbitrary object types and some numeric validation uses `intValue()` (can truncate). Profile/settings have no sync operations. Flutter settings repositories remain local-first.
- **Files:** `backend/src/main/java/com/personalfinance/features/users/{controller,service,repository,entity,dto}/*`; `backend/src/main/resources/db/migration/V1__initial_financial_sync_schema.sql`; `V2__authentication_and_idempotency.sql`; `frontend/lib/features/settings/data/repositories/settings_repository.dart`; `frontend/lib/features/profile/presentation/screens/profile_settings_screen.dart`.
- **Business impact:** Invalid preferences can break rendering, locale, or backup behavior and preferences can diverge across devices.
- **Required changes:** Strict typed schema and range validation; define profile/settings sync or explicitly server-authoritative ownership.
- **Tests needed:** Invalid JSON types, numeric bounds, partial updates, owner isolation, persistence round-trip, frontend/backend setting contract.

### Accounts — P1

- **Existing implementation:** Owner-scoped CRUD, soft delete, currency validation, opening/current balance minor units, credit/interest metadata, audit events.
- **Missing / risk:** Account balance is changed by transactions and backend transaction APIs, but there is no general reconciliation/adjustment endpoint parity in the audited backend package. Account REST mutations do not emit sync change-log events. Flutter uses `REAL` balances.
- **Files:** `backend/src/main/java/com/personalfinance/features/accounts/{controller,service,repository,entity,dto}/*`; `backend/src/main/resources/db/migration/V1__initial_financial_sync_schema.sql`; `frontend/lib/core/database/database_tables.dart`; `frontend/lib/features/accounts/data/repositories/account_repository.dart`; `frontend/lib/core/sync/sync_coordinator.dart`.
- **Business impact:** Balance drift and incomplete multi-device convergence undermine the ledger's source of truth.
- **Required changes:** Establish ledger-derived/reconciliation invariant and explicit adjustment API; publish every backend account mutation to sync; align integer minor-unit conversions including currency exponent.
- **Tests needed:** Concurrent updates, transfer/adjustment reconciliation, soft delete, currency exponents, ownership, REST-write pull to second device.

### Transactions — P1

- **Existing implementation:** Owner-scoped CRUD; status-aware account balance deltas; sorted row locks; same-currency and transfer checks; timezone/local date consistency; integer minor units; soft delete and audit.
- **Missing / risk:** REST create/update/delete does not write sync log; Flutter persists `REAL`; reports and balance behavior need independent PostgreSQL boundary tests. Reversal/refund/adjustment semantics need product-level accounting assertions.
- **Files:** `backend/src/main/java/com/personalfinance/features/transactions/{controller,service,repository,entity,dto}/*`; `backend/src/main/resources/db/migration/V1__initial_financial_sync_schema.sql`; `frontend/lib/core/database/database_tables.dart`; `frontend/lib/features/transactions/data/repositories/transaction_repository.dart`; `frontend/lib/core/sync/sync_coordinator.dart`.
- **Business impact:** Missing cloud changes on other devices and conversion rounding can produce stale data or balance mismatch.
- **Required changes:** Add transaction-safe change capture for REST mutations; formalize canonical currency/minor-unit contract; define correction/reversal semantics and add invariant checks.
- **Tests needed:** Balance delta matrix for all types/statuses, concurrent update, overflow, timezone daylight-saving boundaries, duplicate IDs, second-device round trip.

### Categories — P2

- **Existing implementation:** Owner-scoped CRUD, soft delete, category type, parent reference, uniqueness and parent ownership constraints; included in sync operations.
- **Missing / risk:** REST mutations are absent from change log; parent cycles/depth constraints should be tested; delete behavior with dependent records must be explicit.
- **Files:** `backend/src/main/java/com/personalfinance/features/categories/{controller,service,repository,entity,dto}/*`; `backend/src/main/resources/db/migration/V1__initial_financial_sync_schema.sql`; `frontend/lib/features/categories/data/repositories/category_repository.dart`; `frontend/lib/core/sync/sync_coordinator.dart`.
- **Business impact:** Category differences affect reports and budgets; hierarchy errors can invalidate navigation and analytics.
- **Required changes:** Capture REST changes; define hierarchy constraints and dependent-delete policy; verify soft-deleted category behavior in references.
- **Tests needed:** Parent ownership/cycle, duplicate normalized name/type, delete referenced category, sync conflict and REST mutation round trip.

### Budgets — P2

- **Existing implementation:** Owner-scoped CRUD, date range/scope checks, spend projections and dashboard/report summaries; schema uses integer minor units.
- **Missing / risk:** No sync support; Flutter budget values use local `REAL`; verify category/account/overall aggregate filters, status and date boundaries.
- **Files:** `backend/src/main/java/com/personalfinance/features/budgets/{controller,service,repository,entity,dto}/*`; `backend/src/main/java/com/personalfinance/features/dashboard/*`; `backend/src/main/java/com/personalfinance/features/reports/*`; `backend/src/main/resources/db/migration/V1__initial_financial_sync_schema.sql`; `frontend/lib/features/budgets/data/repositories/budget_repository.dart`.
- **Business impact:** Cross-device budgets and overspend indicators may disagree.
- **Required changes:** Define sync policy; currency-safe aggregation and date-boundary contract; add monthly/weekly recurrence semantics if required.
- **Tests needed:** All budget scopes, boundaries, deleted/pending transactions, currency isolation, zero spend, owner isolation.

### Loans and repayments — P1

- **Existing implementation:** Owner-scoped loan/repayment APIs, repayment idempotency, payment split fields, linked transaction, balance/outstanding updates and migration constraints.
- **Missing / risk:** No sync support. Calculation contract for rate accrual, principal/interest split, compounding/day count and rounding is not evidenced as a general amortization engine. Flutter loan values use `REAL`.
- **Files:** `backend/src/main/java/com/personalfinance/features/loans/{controller,service,repository,entity,dto}/*`; `backend/src/main/resources/db/migration/V1__initial_financial_sync_schema.sql`; `V2__authentication_and_idempotency.sql`; `frontend/lib/features/loans/data/repositories/loan_repository.dart`; `frontend/lib/core/database/database_tables.dart`.
- **Business impact:** A duplicate or incorrectly split repayment changes both liability and cash ledger; precision errors compound.
- **Required changes:** Specify borrowed/lent cash-flow sign conventions and interest policy; add server/local parity strategy; ensure repayment and linked transaction remain atomic.
- **Tests needed:** Duplicate idempotency key same/different payload, concurrent repayment, overpayment, repayment correction/delete, rounding, loan ownership and balance reconciliation.

### Investments — P2

- **Existing implementation:** Backend CRUD, owner filters, amount/return fields and summary; Flutter local CRUD and calculations.
- **Missing / risk:** No sync and no independent market-price data source; current value is user-entered/static. Return/annualization method and maturity behavior require specification.
- **Files:** `backend/src/main/java/com/personalfinance/features/investments/{controller,service,repository,entity,dto}/*`; `backend/src/main/resources/db/migration/V1__initial_financial_sync_schema.sql`; `frontend/lib/features/investments/data/repositories/investment_repository.dart`; `frontend/lib/core/database/database_tables.dart`.
- **Business impact:** Portfolio and net-worth views diverge; users may mistake stored values for live valuations.
- **Required changes:** Define valuation timestamp/source and calculation formula; provide sync and minor-unit conversion policy.
- **Tests needed:** Return/percentage edge cases, date/maturity boundaries, zero principal, rounding, multi-currency totals, ownership.

### Financial goals — P2

- **Existing implementation:** Backend CRUD, status and summary/progress; local goals and account-linked behavior.
- **Missing / risk:** No sync; progress ownership semantics unclear where linked account balance changes; SQLite values are `REAL`.
- **Files:** `backend/src/main/java/com/personalfinance/features/financialgoals/{controller,service,repository,entity,dto}/*`; `backend/src/main/resources/db/migration/V1__initial_financial_sync_schema.sql`; `frontend/lib/features/financial_goals/data/repositories/goal_repository.dart`; `frontend/lib/core/database/database_tables.dart`.
- **Business impact:** Goal progress can disagree with account balance and device data.
- **Required changes:** Specify manual versus linked-account current amount, update lifecycle and currency; add sync if multi-device is supported.
- **Tests needed:** Progress bounds, linked-account update/delete, status transitions, currency/precision, ownership.

### Recurring transactions and scheduling — P1

- **Existing implementation:** Backend schedule CRUD, execution, configurable Spring scheduler, notification event; Flutter also has schedule/payment record processing and local transaction creation.
- **Missing / risk:** No sync support for schedules or payment records. Two independent execution engines risk duplicate or divergent payments when online/offline. Cluster coordination/idempotency of scheduled runs and catch-up policy need proof.
- **Files:** `backend/src/main/java/com/personalfinance/features/recurringtransactions/*`; `backend/src/main/java/com/personalfinance/features/scheduling/*`; `backend/src/main/java/com/personalfinance/features/notifications/service/RecurringTransactionNotificationListener.java`; `backend/src/main/resources/application.yml`; `frontend/lib/features/recurring_transactions/data/repositories/recurring_repository.dart`; `frontend/lib/core/database/database_tables.dart`.
- **Business impact:** Duplicate or missed ledger entries and notifications.
- **Required changes:** Select one execution authority; design occurrence idempotency and offline reconciliation; explicitly handle leases/locks for multiple backend instances.
- **Tests needed:** Concurrent scheduler instances, retry after partial failure, catch-up caps, timezone/DST, flexible amount, duplicate occurrence, offline replay.

### Dashboard and reports — P2

- **Existing implementation:** Read APIs and SQL/JPA projections for summary, cash flow, categories, monthly, accounts, budgets, loans, investments and goals. Flutter has remote dashboard client/provider and extensive local reports.
- **Missing / risk:** Frontend remains local-data-first for reports; remote dashboard is a separate snapshot. Cross-currency totals, report date inclusion and parity are not demonstrated by source presence alone.
- **Files:** `backend/src/main/java/com/personalfinance/features/dashboard/*`; `backend/src/main/java/com/personalfinance/features/reports/*`; `backend/src/main/resources/db/migration/V4__reports_local_date_index.sql`; `frontend/lib/features/dashboard/data/dashboard_remote_provider.dart`; `frontend/lib/features/reports/data/models/report.dart`; `frontend/lib/features/reports/presentation/screens/reports_screen.dart`.
- **Business impact:** Online and offline dashboard/report totals can differ and can aggregate incompatible currencies.
- **Required changes:** Publish a shared aggregation/currency contract; complete remote report integration or label report authority; test server/local parity on fixed fixtures.
- **Tests needed:** Date/timezone edges, empty sets, multiple currencies, pending/deleted rows, account filters, cross-module parity.

### Notifications — P2

- **Existing implementation:** Owner-scoped in-app notification list/read/delete/unread APIs and per-user preferences; recurring listener creates enabled notifications.
- **Missing / risk:** No push provider delivery, scheduling/reminder parity, or sync path found; mark-all-read loads all owner notifications before updating.
- **Files:** `backend/src/main/java/com/personalfinance/features/notifications/*`; `backend/src/main/resources/db/migration/V3__notifications.sql`; `frontend/lib/features/notifications/presentation/screens/notification_center_screen.dart`; `frontend/lib/features/settings/presentation/providers/reminder_provider.dart`.
- **Business impact:** Users may expect remote push/reminders that are not delivered; large notification histories may make mark-all-read inefficient.
- **Required changes:** Define in-app versus push scope; add bounded bulk update, delivery/outbox semantics only if push is required; retention policy.
- **Tests needed:** Owner isolation, preference defaults/update, duplicate source event, mark-all-read scale and repeat, delivery failure semantics.

### Synchronization — P0/P1

- **Existing implementation:** Client outbox, in-flight recovery, retries, conflict queue and cursor; server owner/device validation, per-operation transaction, idempotency receipts, optimistic base revision, advisory locks, pull pagination, acknowledgement. Server supports `category`, `account`, `transaction` only.
- **Missing / risk:** Backend direct CRUD is not captured in `sync_change_log`; budgets, loans, repayments, investments, goals, recurring records, settings, notifications and attachments are unsupported. Duplicate receipts have no demonstrated retention/cleanup lifecycle; status field `acknowledgedOperations` counts receipts and is not proof of pending state. Conflict policy and queue growth need operational limits.
- **Files:** `backend/src/main/java/com/personalfinance/features/synchronization/{controller,service,dto}/*`; `backend/src/main/resources/db/migration/V1__initial_financial_sync_schema.sql`; `V2__authentication_and_idempotency.sql`; `frontend/lib/core/sync/{backend_sync_client.dart,sync_coordinator.dart,sync_outbox_repository.dart,sync_connectivity_monitor.dart}`; `frontend/lib/core/database/database_migrations.dart`.
- **Business impact:** Remote changes can be invisible to clients; partial entity coverage creates split-brain product behavior.
- **Required changes:** Implement transactional outbox/change capture for all supported REST writes; prioritize supported entity roadmap; clarify ack/status/receipt semantics and retention; specify conflict resolution and retry/backoff behavior.
- **Tests needed:** Postgres race/idempotency/revision tests, revocation mid-batch, replay, pull pagination, tombstone, conflict resolution, all CRUD paths, restore/relink and multi-user isolation.

### Attachments — P1

- **Existing implementation:** Flutter has local attachment model/repository, preview UI and local persistence/file references.
- **Missing implementation:** Backend feature directory contains only `package-info.java`: no controller, service, repository, entity, DTO, validation, authorization, migration, integration tests or upload/download client. Backend multipart limits/config are not an implementation.
- **Files:** `backend/src/main/java/com/personalfinance/features/attachments/package-info.java`; `backend/src/main/resources/application.yml`; `frontend/lib/features/attachments/data/repositories/attachment_repository.dart`; `frontend/lib/core/database/database_tables.dart`.
- **Business impact:** Attachments cannot follow cloud transactions/devices; local file paths are device-specific and can be lost.
- **Required changes:** Plan metadata/blob storage schema, ownership, content validation, quotas, encryption, checksum, malware policy, sync metadata and migration; do not expose local paths as remote identifiers.
- **Tests needed:** Unauthorized/cross-owner access, content type/size, checksum, duplicate upload, interrupted transfer, deletion, orphan cleanup, backup/restore.

### Backup and restore — P1

- **Existing implementation:** Flutter exports/imports local data and validates backup payloads.
- **Missing implementation:** Backend feature directory contains only `package-info.java`; no API, service, repository, entity, validation, schema, tests or cloud integration. Local SQLite backup does not cover cloud data and attachment blobs need separate treatment.
- **Files:** `backend/src/main/java/com/personalfinance/features/backup/package-info.java`; `frontend/lib/features/backup_restore/data/services/backup_validation_service.dart`; `frontend/lib/features/settings/data/repositories/settings_repository.dart`; `frontend/lib/core/database/database_tables.dart`.
- **Business impact:** There is no server backup/restore/recovery path; local exports may omit non-database files and cannot restore another device's backend state.
- **Required changes:** Decide local-only vs server backup; define encrypted format, versioning, integrity, ownership, attachment inclusion, atomic restore, conflict/replay and retention before schema/API work.
- **Tests needed:** Round trip every entity, corrupt/partial file, version upgrade, atomic rollback, secrets exclusion, attachment restoration and cross-owner denial.

## Validation and test coverage note

Per-module backend service and API test classes exist for most implemented modules, but runtime verification is constrained by the PostgreSQL test database requirement. The test class inventory is in `backend/src/test/java/com/personalfinance/features/`; there are no backend tests for attachment or backup modules because those implementations are absent. Tests must assert behavior, isolation, schema constraints and money invariants rather than only endpoint status codes.
