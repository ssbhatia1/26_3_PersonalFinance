# Database Migration Strategy

**Status:** SQLite v10/v11 additive migrations and PostgreSQL Flyway V1/V2 migrations implemented. PostgreSQL execution remains unverified in this environment. Legacy financial ownership and money conversion remain deferred.
**Safety constraint:** Never drop/reset existing tables or rewrite IDs. No migration runs automatically at startup unless it is a reviewed, versioned upgrade with preconditions and tests.

## 1. Current Migration Baseline

- SQLite reports logical version 11; version 10 is the migration source for the account-link and outbox-revision additions.
- Schema creation lives in `frontend/lib/core/database/database_tables.dart`.
- `AppDatabase._upgradeSchema()` uses cumulative `ALTER TABLE` statements wrapped in broad `catch` blocks and runs during create, upgrade, and open.
- Startup no longer invokes `cleanUntokenizedData()`. The legacy method remains available for explicit calls and can delete records; it must not be used by a migration.
- PostgreSQL authentication/user/device entities and repositories are present; financial API entities remain absent. Flyway V1/V2 are present and Hibernate remains in schema validation mode.
- No historical SQLite snapshots from versions 1-8 or representative anonymized production data were supplied.

**Do not use the current silent additive-repair pattern for new schema changes.** SQLite v10/v11 add sync schema without changing or deleting legacy financial tables. Money conversion and legacy owner backfill remain deferred.

## 2. Required Migration Principles

1. Create a backup/copy before any table rewrite or data conversion.
2. Never drop or reset existing tables, and never rename/drop legacy columns in the first migration.
3. Preserve existing IDs and all row counts; record a deterministic mapping only if a later approved ID conversion requires it.
4. Version migrations explicitly and apply each version once.
5. Fail loudly on any failed DDL, invalid row, foreign-key violation, or failed invariant.
6. Make SQLite migrations transactional where SQLite supports the DDL; otherwise use a shadow table, copy, validation, and atomic rename with rollback copy retained.
7. Keep foreign keys enabled for normal operations and tests. Do not disable them to make import succeed.
8. Use expand/backfill/verify/contract for ownership and minor-unit changes.
9. Keep Flutter compatible with old and new representations during rollout using explicit code-version gates.
10. Do not delete legacy fields/data until a later release, verified backup/restore, and explicit approval.

## 3. SQLite Migration Phases

### Phase A: Forensic inventory and backup

- Open a read-only copy of each supported starting version.
- Capture `PRAGMA user_version`, `sqlite_master`, `PRAGMA table_info`, `PRAGMA foreign_key_list`, `PRAGMA index_list`, row counts, distinct ID samples (redacted), and `PRAGMA integrity_check`.
- Verify backup can be restored to an isolated copy before any schema change.
- Identify orphan rows and duplicate normalized identities; do not repair automatically.

### Phase B: Additive expand

- Increment DB version with an ordered migration registry.
- Add nullable `owner_id`, `currency_code`, `amount_minor`, `deleted_at`, revision, and timezone/date fields as required, without dropping legacy columns.
- Version 10 adds `devices`, `sync_outbox`, and `sync_state` with explicit ownership, idempotency, and retry indexes.
- Version 11 adds `sync_outbox.base_revision` and `sync_account_links` without changing legacy financial records.
- Seed no credential/demo records as a migration side effect.

### Phase C: Backfill and quarantine

- Map owner only when the existing row has a verified owner relationship. Ambiguous/orphan records are reported and quarantined for explicit resolution; do not assign to an arbitrary or demo user.
- Infer currency from the linked account only when the relationship is valid and unambiguous.
- Convert real amount to minor units using the approved exponent and rounding rule; record old amount, new amount, delta, currency, and status in a migration report.
- Recompute account balance projection from opening balance plus eligible ledger movements and compare to old stored balance. Do not overwrite mismatches without review.
- Preserve transfer, repayment, and attachment links; report dangling links before FK strengthening.

### Phase D: Verify and constrain

- Verify row counts, IDs, money totals per account/currency, key relationships, balances, and sample histories.
- Run `PRAGMA integrity_check` and `PRAGMA foreign_key_check`.
- Add unique indexes, `CHECK` constraints, and ownership composite FKs only after all existing rows satisfy them.
- If constraints fail, abort the migration and retain the pre-migration DB; never silently skip the constraint.

### Phase E: Contract

- Only after at least one release has read/written the expanded representation, remove legacy columns in a separately approved release using a recoverable table rebuild.
- Never contract during the same change that performs an unverified backfill.
- Keep restore support for the prior backup format for a documented compatibility window.

## 4. PostgreSQL Migration Phases

- Add Flyway before JPA entities are deployed.
- Start with versioned additive migrations; do not use Hibernate DDL creation in a deployed environment.
- Create users/devices and owner-scoped tables with composite ownership keys and indexes.
- Add constraints `NOT VALID` where useful for large tables, backfill, then validate constraints explicitly.
- Backfill new fields in bounded batches with progress/counters and restartability.
- Use dual-read/dual-write only for a bounded compatibility period; central and local rows retain stable IDs.
- Deploy server compatibility before enabling client sync.
- Keep a tested rollback/recovery path; forward-fix is preferred for irreversible data migration.

## 5. Synchronization and Duplicate Prevention

- Each client mutation has immutable UUID mutation ID and owner-scoped idempotency key.
- Outbox row and local domain write commit in the same SQLite transaction.
- PostgreSQL `sync_receipts` has `UNIQUE(owner_id, idempotency_key)` and stores payload hash plus applied server revision.
- Repeating the same key and payload returns the original result. Reusing the key with a different payload yields conflict.
- Per-entity revision checks reject stale writes; conflict resolution is explicit, not last-write-wins.
- Server verifies owner/device from auth context and records a tombstone for deletion.
- Keep sync operations idempotent through retry windows and offline-device retention policy.

## 6. Representative Migration Test Matrix

Fixtures should include synthetic and anonymized records from each supported source version:

- user with normal UUID and legacy prefixed IDs;
- account with zero, positive, and negative balances and multiple currencies;
- income, expense, transfer (valid, missing destination, same account), and soft-deleted transaction;
- category-linked and unlinked budget;
- schedule and payment record in scheduled, completed, skipped, and failed states;
- loan and repayment with principal/interest split;
- linked and unlinked goal/investment;
- attachment with existing file, missing file, transaction link, and account link;
- orphaned rows, duplicate IDs/normalized emails, and malformed amount precision;
- audit rows with missing owner references and settings with legacy global scope.

For each fixture version verify:

1. Migration completes once and a second invocation is a no-op.
2. No table is dropped/reset and all original IDs remain unchanged.
3. Row counts and relationship counts match, except documented quarantine rows.
4. Exact amount conversions match approved rounding policy and produce a variance report.
5. Account balances reconcile to the ledger for the same currency.
6. `PRAGMA foreign_key_check` is empty and `integrity_check` returns `ok`.
7. An injected failure rolls back fully or leaves a recoverable pre-migration copy.
8. Backup/restore round-trip preserves rows, IDs, and attachment integrity.
9. Duplicate sync retries do not duplicate transactions or balance effects.
10. Cross-owner references, invalid amounts, same-account transfers, and invalid repayment arithmetic are rejected.

## 7. Test Execution Status and Approval Gate

- SQLite v9-to-v10 fixture tests: **4 passed**. They exercise a file-backed v9 database, the real version-upgrade callback, repeatable table creation, data and ID preservation, integrity checks, FK enforcement, and duplicate idempotency prevention.
- PostgreSQL Flyway/API Testcontainers tests: compiled, **skipped** because the environment has no Docker daemon. Local PostgreSQL services require credentials not configured in this environment; V1/V2 have not been executed against a live server here.
- No production database was opened, migrated, or modified.

User-approved deferred decisions:

- Legacy monetary conversion: **deferred**; retain existing `REAL` fields.
- Ambiguous/missing ownership: **quarantine and report**, never auto-assign.
- Cross-currency transfers: **reject initially** until explicit quote support is approved.
- Existing prefixed IDs: preserve unchanged.
- PostgreSQL data retention and real sync rollout remain gated on a production policy and PostgreSQL integration test.

Before any real database rollout, capture and test a restorable copy of each supported SQLite version and run PostgreSQL migrations on a disposable PostgreSQL instance. The current schema is a foundation, not a declaration that all legacy financial rows are ready to sync.
