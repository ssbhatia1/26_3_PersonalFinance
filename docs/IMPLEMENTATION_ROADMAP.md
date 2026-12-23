# Backend Implementation Roadmap

**Audit baseline:** 2026-12-22. This roadmap is sequenced from the source audit. No implementation was started as part of the audit. Each item preserves existing working modules and requires additive migration/API planning where persistence changes.

## Phase 0 — Establish PostgreSQL verification (P0)

- **Existing:** 87 backend tests across unit/service and PostgreSQL integration suites; Maven compilation succeeds.
- **Gap:** Last run: 48 passed, 0 assertion failures, 39 errors, 0 skipped. Integration tests could not connect to Docker or a configured dedicated PostgreSQL 17 test DB, and intentionally failed instead of skipping.
- **Files:** `backend/src/test/java/com/personalfinance/database/PostgresTestDatabase.java`; `backend/src/test/java/com/personalfinance/database/PostgresMigrationIntegrationTest.java`; `backend/src/test/java/com/personalfinance/features/**`; `docs/POSTGRESQL_INTEGRATION_TESTING.md`.
- **Required change:** Provision/use the project’s dedicated test DB according to the documented approved command; do not use H2. Capture Surefire XML and verify migrations/API suites. Add CI provisioning for a real PostgreSQL service.
- **Tests:** Full Maven suite, Flyway schema/constraint test, account/transaction/auth/sync PostgreSQL integration.
- **Exit:** All integration tests pass against PostgreSQL; results published with DB version and migration baseline.

## Phase 1 — Close sync correctness for current entities (P0)

- **Existing:** Sync push/pull, receipt hashing/idempotency, optimistic revisions, outbox, retries, conflict queue for category/account/transaction.
- **Gap:** Normal REST writes do not publish change-log rows; cloud CRUD edits are invisible to pulling devices. Cursor/receipt status and retention are unclear.
- **Files:** `backend/src/main/java/com/personalfinance/features/synchronization/service/SyncService.java`; current `AccountService.java`, `CategoryService.java`, `TransactionService.java`; `backend/src/main/resources/db/migration/V1__initial_financial_sync_schema.sql`; `V2__authentication_and_idempotency.sql`; Flutter `frontend/lib/core/sync/sync_coordinator.dart`, `sync_outbox_repository.dart`.
- **Required change:** Add a transactional server outbox/change-capture boundary covering REST and internal writes; keep idempotency and audit atomic. Define receipt retention, cursor semantics, conflict UX contract, retry/backoff and tombstone retention. Avoid duplicate mutation logic.
- **Tests:** Server REST mutation then pull from another device; sync push exactly-once; concurrent revision; replay with same/different payload; revoked device mid-batch; pagination; tombstone; retry after process restart.
- **Exit:** Every current account/category/transaction mutation appears once in the ordered owner feed and survives retry/restart.

## Phase 2 — Define and migrate exact money representation (P1)

- **Existing:** PostgreSQL uses minor-unit integers for most financial values and numeric rates. SQLite tables/models widely use `REAL`/Dart `double`.
- **Gap:** Boundary conversion and currency exponent behavior are inconsistent, with potential rounding and balance drift.
- **Files:** `backend/src/main/resources/db/migration/V1__initial_financial_sync_schema.sql`; `frontend/lib/core/database/database_tables.dart`; `frontend/lib/core/database/app_database.dart`; `frontend/lib/core/sync/sync_coordinator.dart`; transaction/account/loan/budget/investment/goal model and repository files.
- **Required change:** Write a cross-platform amount contract (currency exponent, sign, rounding, range, display and JSON representation). Plan versioned SQLite migrations and compatibility handling; do not rewrite UI or silently coerce existing historical amounts.
- **Tests:** 0.01/0.001 currencies, large values/overflow, negative adjustments, repeated encode/decode, transaction transfers, legacy DB migration preserving sums.
- **Exit:** Canonical amounts round-trip exactly for every supported currency and old local data remains accounted for.

## Phase 3 — Expand sync by bounded entity groups (P1)

- **Existing:** Backend/local implementations for budgets, loans/repayments, investments, goals, recurring schedules, profile/settings, notifications.
- **Gap:** These entities are excluded from sync operations and change feed. No single authority is defined for local versus remote writes.
- **Files:** `backend/src/main/java/com/personalfinance/features/{budgets,loans,investments,financialgoals,recurringtransactions,users,notifications}/*`; migrations `V1`–`V4`; Flutter matching `frontend/lib/features/*/data/repositories` and `frontend/lib/core/sync/*`.
- **Required change:** Select one group at a time, add API contract/version, owner-scoped mutation, transactionally captured event, client serializer/apply path, tombstone and conflict policy. Begin with budgets/goals after transaction feed is stable; loan repayments require especially careful transaction/idempotency design.
- **Tests:** Full CRUD round-trip, second-device pull, ownership denial, stale base revision, duplicate request, offline conflict/retry, amount/date edge cases per group.
- **Exit:** Each group is explicitly marked either server-authoritative, local-only or synchronized; no implicit partial parity.

## Phase 4 — Recurring execution authority (P1)

- **Existing:** Flutter local due processing and backend `RecurringTransactionScheduler`/service.
- **Gap:** Both may create financial entries for the same schedule and no sync design covers schedules/payment records.
- **Files:** `backend/src/main/java/com/personalfinance/features/scheduling/*`; `backend/src/main/java/com/personalfinance/features/recurringtransactions/*`; `frontend/lib/features/recurring_transactions/data/repositories/recurring_repository.dart`; `backend/src/main/resources/application.yml`.
- **Required change:** Choose a canonical execution owner when online, define offline catch-up and an occurrence key, ensure database-enforced exactly-once behavior across replicas, and reconcile local pending occurrences.
- **Tests:** Multiple scheduler instances, crash/retry, DST, end date, catch-up limits, changed amount, offline replay, duplicate idempotency.
- **Exit:** A scheduled occurrence cannot produce a second ledger transaction under retry, concurrency, or reconnect.

## Phase 5 — Complete cloud dashboard/report contracts (P2)

- **Existing:** Backend dashboard and report SQL/read services; detailed local reports and remote dashboard snapshot client.
- **Gap:** Frontend reports primarily local, so online and offline totals can be derived from different data and currency rules.
- **Files:** `backend/src/main/java/com/personalfinance/features/dashboard/*`; `backend/src/main/java/com/personalfinance/features/reports/*`; `frontend/lib/features/dashboard/data/dashboard_remote_provider.dart`; frontend reports repository/provider paths.
- **Required change:** Define multi-currency and date-boundary semantics, stable report API DTOs, cache/staleness behavior, and when remote data supersedes local projections.
- **Tests:** Shared fixtures against SQLite and PostgreSQL, timezone/day boundary, pending/deleted transaction filters, multiple currencies, empty cases.
- **Exit:** Equivalent fixtures produce contract-equivalent aggregates.

## Phase 6 — Attachments backend design and implementation (P1, after storage design)

- **Existing:** Local attachment metadata/file handling and backend multipart configuration only.
- **Gap:** No backend endpoint/storage/schema/auth/test implementation.
- **Files:** `backend/src/main/java/com/personalfinance/features/attachments/package-info.java`; `backend/src/main/resources/application.yml`; `frontend/lib/features/attachments/data/repositories/attachment_repository.dart`; `frontend/lib/core/database/database_tables.dart`.
- **Required change:** Decide blob store, encryption, ownership, size/type quotas, checksum, content scanning, signed download, lifecycle cleanup, offline cache and attachment backup. Then plan metadata migration and API; do not store unbounded binary data in ordinary sync JSON.
- **Tests:** Cross-owner access, type/size, checksum, interrupted/resumed upload, duplicate, deletion/orphan cleanup, offline cache, backup/restore.
- **Exit:** Secure metadata/blob round trip across devices and documented recovery/retention behavior.

## Phase 7 — Backup and restore (P1, after entity/sync scope)

- **Existing:** Local backup validation, JSON/CSV export/import; no backend module implementation.
- **Gap:** No server/cloud backup APIs; complete attachment and cloud-state restore scope is undefined.
- **Files:** `backend/src/main/java/com/personalfinance/features/backup/package-info.java`; `frontend/lib/features/backup_restore/data/services/backup_validation_service.dart`; `frontend/lib/features/settings/data/repositories/settings_repository.dart`; `docs/backup_restore_implementation.md`.
- **Required change:** Define encrypted/versioned package, key handling, integrity/signature, exclusions, attachment inclusion, atomic restore, owner mapping, collision policy, compatibility, retention and disaster recovery before coding schema/API.
- **Tests:** Full entity round trip, tampered/corrupt payload, wrong key, version migration, transaction rollback, secrets exclusion, attachment restore, owner isolation.
- **Exit:** Restore is atomic and verifiable, with no ambiguous overwrite or silent data loss.

## Phase 8 — Security and operational hardening (P2)

- **Existing:** PBKDF2, short JWT lifetime, opaque hashed refresh token, device revocation, owner predicates, API error sanitization, correlation IDs.
- **Gap:** Production key lifecycle, OpenAPI exposure, audit retention/privacy, settings strict type validation, local SQLite encryption and backup protection need explicit controls.
- **Files:** `backend/src/main/java/com/personalfinance/common/config/SecurityConfig.java`; `JwtSecurityProperties.java`; authentication/device services; `GlobalExceptionHandler.java`; `backend/src/main/java/com/personalfinance/features/users/service/UserSettingsService.java`; `frontend/lib/core/database/app_database.dart`; deployment docs.
- **Required change:** Document and implement key rotation, deployment documentation policy, audit retention/redaction, strict settings schema, and local-data at-rest protection appropriate to supported platforms.
- **Tests:** Key misconfiguration, expired/wrong issuer token, revoke device, refresh reuse, settings wrong types, log redaction, persisted DB/session inspection.
- **Exit:** Security controls are verified by automated tests and deployment configuration review.

## Recommended next module

After enabling the PostgreSQL test environment, implement **transactional server change capture for the existing account/category/transaction sync scope**. It is the narrowest high-impact fix: the protocol and client already exist, but normal backend CRUD currently bypasses the change feed. Prove it with PostgreSQL integration tests before expanding entity coverage.
