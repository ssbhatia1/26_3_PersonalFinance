# Synchronization Completion Report

**Status:** Partially implemented; supported-domain push/pull code exists, but full Flutter/PostgreSQL end-to-end sync is not verified.  
**Date:** 2026-12-17

## Existing implementation

- SQLite persists an outbox, per-entity revision state, conflicts, and account/device links. Local account, category, and transaction writes enqueue sync mutations in their repository transactions.
- Flutter has an HTTP client and push/pull coordinator. The server currently accepts `category`, `account`, and `transaction` mutations only.
- PostgreSQL has device-scoped receipts, owner revisions, and a revision-ordered change log. Sync endpoints derive owner from the authenticated principal and validate active devices.
- The production Flutter-to-PostgreSQL 12-step test exists but has not been run against a disposable live PostgreSQL environment. A full device-link UI workflow and background connectivity trigger have not been verified.

## Domain coverage

| Domain | Sync status | Evidence / boundary |
|---|---|---|
| Accounts | Partially supported | Local outbox and server create/update/delete; revision conflict checks; local pull applies remote account data. Live PostgreSQL E2E is pending. |
| Categories | Partially supported | Local outbox and server create/update/delete; pull handles parent ordering conflicts. Live PostgreSQL E2E is pending. |
| Transactions | Partially supported | Local outbox and server create/update/delete through transaction business services; balance effects use those services. Live multi-device balance verification is pending. |
| Budgets | Not implemented for sync | Local domain exists; backend sync rejects/blocks this type. |
| Recurring transactions | Not implemented for sync | Local/backend domain exists; no sync wire adapter. |
| Loan repayments / payments | Not implemented for sync | No sync wire adapter; dependency ordering and atomic repayment/account effects are not supported. |
| Loans | Not implemented for sync | No sync wire adapter. |
| Investments | Not implemented for sync | No sync wire adapter. |
| Financial goals | Not implemented for sync | No sync wire adapter. |
| Settings / preferences | Not implemented for sync | Separate profile/settings APIs do not constitute sync replication. |
| Attachments | Not implemented for sync | File transfer, secure storage and tombstone semantics are not part of the sync protocol. |

Unsupported types already present in the outbox remain on device as `blocked` with an explanation; they are not sent in the supported batch. The current implementation does not enqueue every unsupported local domain, and those domains remain local unless a separate API is used. They are not declared intentionally local-only.

## Protocol and safety behavior

- Push processes bounded batches; the client selects only the oldest unacknowledged mutation per entity so create/update/delete ordering is retained. Acknowledgements update the outbox transactionally; unacknowledged operations remain recoverable after restart.
- Idempotency receipts are keyed by authenticated owner and operation key. The request fingerprint now covers the entire mutation (key, entity type/id, operation, base revision, payload version and payload), and an identical replay is reported as `duplicate`. Reusing a key for a different mutation conflicts. Existing V1/V2 schemas are unchanged.
- Push checks `baseRevision` against the current server revision. Pull reads stable ascending server revisions and returns tombstones. On the client, each page's incoming records and local cursor are committed in one SQLite transaction; server acknowledgement happens after local commit and can be repeated.
- Local pending changes are preserved when a newer remote change arrives. The client stores both payloads and blocks the pending mutation for explicit user choice. Account/category/transaction conflicts are supported by the UI; conflict behavior has not been exercised against live PostgreSQL in this environment.
- Access tokens are held in the backend session abstraction, refresh uses a single-flight callback, device IDs are sent with authenticated sync requests, and server endpoints enforce owner/device scope. Secure-storage behavior, token expiry/rotation, and device revocation still require live end-to-end verification.
- Local account/category/transaction workflows do not require network access. Automatic sync-on-reconnect/background behavior is not verified.

## Changes made

- Existing implementation keeps unsupported outbox records blocked and out of server batches, exposes pending/failed/blocked/conflict status, persists local pull pages/cursors atomically, and supports explicit conflict resolution.
- Fixed backend receipt fingerprinting to include operation metadata as well as payload; exact replay now returns `duplicate` rather than the originally stored `applied` response. Added a PostgreSQL integration assertion for same payload with a different entity ID.
- The focused coordinator test verifies an unsupported loan record is preserved as blocked without a network request.

## Verification

- `flutter test --no-pub --concurrency=1 test/sync_outbox_repository_test.dart test/sync_local_mutations_test.dart test/sync_coordinator_test.dart`: **8 passed**.
- `flutter test --no-pub --concurrency=1 test/sync_comprehensive_test.dart`: **5 passed** (including restart/in-flight recovery, backoff, refresh, conflicts, pull pagination and tombstones).
- The comprehensive suite first exposed a clock mismatch in its retry test: in-flight recovery timestamps with wall-clock time while the fixture supplied an earlier fixed time. The test now initializes its clock after the recovered timestamp; the focused test and full comprehensive file both pass.
- `sync_status_screen_test.dart` did not settle under `pumpAndSettle`; it was stopped before completion. Its result is unverified.
- `mvn -f backend/pom.xml '-Dtest=SyncApiPostgresIntegrationTest' test`: **2 skipped, 0 failures, 0 errors; BUILD SUCCESS** when `SYNC_PG_TEST_URL` was absent. A follow-up attempt to create a disposable DB on the configured server was rejected by automatic safety review; no database changes were made.
- An initial combined Flutter command failed one stale-clock retry test and did not settle during the status-screen widget test. After fixing the fixture clock, the non-UI suites passed individually as listed above; the status-screen widget test remains unverified.
- The modified Java sources and test sources compiled in the Maven run. PostgreSQL API behavior remains unverified; the configured development database was not used for destructive integration setup, and the proposed temporary database operation was blocked by automatic review.
- `git diff --check` completed without whitespace errors; Git showed line-ending normalization notices on other pre-existing modified files.

## Remaining work

- Run `SyncApiPostgresIntegrationTest` against a disposable PostgreSQL database; it covers push/pull, replay idempotency, owner isolation, stale revisions, device revocation, token expiry/rotation, pagination and tombstones.
- Run SQLite sync repository/coordinator/status tests to completion and run `sync_e2e_postgres_test.dart` against a disposable backend URL.
- Verify registration/link and same-user second-device flows using persisted secure token storage; verify sign-out/account switching cannot sync under another local owner.
- Add domain wire models/services only after defining safe dependency ordering, atomic balance behavior, conflict/tombstone semantics and tests. Until then, keep unsupported types blocked and documented.
- Verify reconnect/background triggers; current manual sync remains the supported path unless the platform lifecycle wiring proves otherwise.

This report does not claim complete synchronization or production readiness.

## Follow-up implementation and verification (2026-12-18)

- Backend push now commits each operation independently using a new transaction, returning per-operation `applied`, `duplicate`, `conflict`, or `rejected` results. Invalid data in one operation no longer rolls back unrelated successful operations. The client acknowledges only `applied`/`duplicate` results and retains a stable server error code for blocked operations.
- Revision reads for existing entities use `SELECT ... FOR UPDATE` inside the per-operation transaction. Per-operation business mutation, balance effects, revision allocation, receipt, and change-log write remain in that transaction. The response and logs avoid returning raw exception details that may contain sensitive submitted values.
- The legacy outbox decimal fallback now parses decimal strings into integer minor units using integer arithmetic and half-up rounding. This does not repair precision already lost before the outbox snapshot was written; new account/transaction writes continue to carry their existing minor-unit field.
- Added regression coverage for partial server batch success and legacy decimal snapshot conversion. These tests are present; execution results must be appended after they are run.
- Sync remains limited to accounts, categories, and transactions. `ResponsiveScaffold` invokes `syncIfLinkedAndOnline` when the app resumes; that method checks account linkage but does not check connectivity. No connectivity-change listener starts sync when the network returns while the app remains open. Manual sync and app-resume attempts are available. Unsupported domains, online multi-device conflict behavior, and full PostgreSQL/Flutter end-to-end integration remain incomplete or unverified.
- PostgreSQL execution remains blocked in this shell because `SYNC_PG_TEST_URL`, `SYNC_PG_TEST_USERNAME`, and `SYNC_PG_TEST_PASSWORD` are unset. The only discovered `backend/.env` database URL is for `personal_finance_dev`; it was not used. No live PostgreSQL result is claimed.
- Verification after the follow-up edits: `mvn -f backend/pom.xml -DskipTests test-compile` **passed** (31 Java test sources compiled). The focused Flutter command `flutter test --no-pub --concurrency=1 test/sync_comprehensive_test.dart` **did not execute assertions**: the Dart compiler exited with `runtime/platform/allocation.cc: 30: error: Out of memory`; Flutter reported the compiler exited unexpectedly. It is an environment/resource failure, not a test pass. `dart format` was also stopped after remaining active without output; formatting is not confirmed.
- `git diff --check` completed with exit code 0; Git emitted line-ending normalization notices for pre-existing changed files.

## Continued work (2026-12-18)

- Added a `connectivity_plus` listener at the root scaffold. A transition from no network interface to an available interface triggers the existing sync notifier; the existing app-resume trigger remains active. The monitor checks initial connectivity, deduplicates repeated online notifications, and cancels its subscription when the scaffold is disposed. The notifier checks interface availability before automatic sync. Connectivity availability does not guarantee Internet access; HTTP error/backoff handling remains authoritative.
- Added `sync_connectivity_monitor_test.dart` for reconnect transitions, duplicate online events, initial connected state, and disposal. It did not reach assertions in this environment: the Dart compiler reported `Could not start thread DartWorker: 22` and then `AllocateArray`; execution was interrupted after the runtime crashed.
- Added PostgreSQL advisory transaction locks for operation idempotency keys and entity identities. This serializes simultaneous retries with the same key so the later request reads the committed receipt, and serializes concurrent creates/updates for an entity before revision checks. The existing unique constraints remain the final duplicate guard.
- Expanded `SyncApiPostgresIntegrationTest` with two barrier-synchronized request pairs: stale concurrent updates must produce one `applied` and one `conflict`; identical concurrent creates must produce one `applied` and one `duplicate`, with one persisted account. This source is not yet compiled or executed: a new Maven compile attempt failed when Windows reported the paging file too small (DOS error 1455) during Java's G1 allocation. A low-memory SerialGC retry was blocked because the sandbox denied Maven access to `C:\.m2`; no live PostgreSQL test ran.
- Current PowerShell, User, and Machine scopes all lack the three `SYNC_PG_TEST_*` values. PostgreSQL port 5432 is reachable. No `pgpass.conf`, `.pgpass`, or `pg_service.conf` was found under the current user's PostgreSQL roaming directory. The dedicated password is therefore still needed through a local secure prompt; it must not be copied from the development `.env` or sent in chat.
- The backend still synchronizes only categories, accounts, and transactions. SQLite outbox currently allows queue entries for budgets, recurring transactions, payment records, loans, loan repayments, goals, investments, attachments and settings, but the coordinator marks these unsupported entries blocked and the backend rejects them. No domain adapters were added because their relationship ordering, financial side effects and conflict/tombstone semantics need module-specific implementation and tests.
- The budget adapter is specifically blocked by a storage-contract mismatch: SQLite stores `amount_limit` as `REAL` and the current Budget model carries no currency or account ID, while PostgreSQL requires `amount_limit_minor`, `currency_code`, and an optional account reference. Investment, loan, recurring transaction, repayment, goal, and attachment models also require per-domain mapping, dependency ordering, and domain-specific side-effect review. Uploading current values without those mappings could silently corrupt financial amounts or references.
- Resource diagnosis: the focused Flutter attempt failed before tests with `Could not start thread DartWorker: 22`; a separate attempt reported an allocation failure. A host snapshot showed 308 processes and 4,441 threads, with the Memory Compression process using about 1.69 GiB. Maven reported Windows DOS error 1455 (paging file too small) while trying to reserve 120 MiB for G1. This points to host memory/thread pressure, not an assertion failure. The resource-limited Maven retry could not access `C:\.m2` within the sandbox; no existing IDE processes were terminated.
- PostgreSQL V1/V2 remain unchanged; this continuation adds no database migration. Current integration and end-to-end verification remains blocked.

To run the PostgreSQL test from the same PowerShell session after the dedicated test password is available, enter it only at this secure prompt. Maven's test harness validates exact database, host, port, and PostgreSQL 17 before creating a schema or running Flyway:

```powershell
$env:SYNC_PG_TEST_URL = 'jdbc:postgresql://localhost:5432/personal_finance_test'
$env:SYNC_PG_TEST_USERNAME = 'personal_finance_test_user'
$secure = Read-Host 'Dedicated test database password' -AsSecureString
$env:SYNC_PG_TEST_PASSWORD = [System.Net.NetworkCredential]::new('', $secure).Password
$env:MAVEN_OPTS = '-Xms48m -Xmx320m -XX:+UseSerialGC -XX:MaxMetaspaceSize=160m -XX:ReservedCodeCacheSize=48m'
mvn -f backend/pom.xml -Dtest=SyncApiPostgresIntegrationTest test
```

## Verification continuation (2026-12-18, latest run)

### Environment and PostgreSQL boundary

- Checked only whether `SYNC_PG_TEST_URL`, `SYNC_PG_TEST_USERNAME`, and `SYNC_PG_TEST_PASSWORD` exist in the current PowerShell process. All three are absent. Their values were not read or printed; no development or production database was used.
- Process-scoped PowerShell environment variables are inherited by child processes, such as Maven, but do not persist after the PowerShell process that set them exits. The earlier Maven/shell process therefore could not pass them into a later shell. User/Machine scopes were also previously checked and did not contain them. No global environment settings were changed.
- PostgreSQL port 5432 was previously reachable, but an open TCP port does not verify a PostgreSQL server, its version, or the selected database. The current PostgreSQL 17/database identity cannot be rechecked until the three dedicated test variables are set in the same process that runs Maven.
- Historical evidence remains: `PostgresMigrationIntegrationTest` passed 1/1 on 2026-12-18 and its guard validated PostgreSQL major version 17 and `current_database() = personal_finance_test` before Flyway/schema work. This does not establish that the current server is still the same instance.
- The prior `SyncApiPostgresIntegrationTest` Surefire XML is from 2026-12-17, not this latest run: 2 tests discovered, 0 failures, **2 errors**, 0 skipped. Both failed during isolated-schema setup with PostgreSQL `FATAL: sorry, too many clients already`; test assertions were not reached. A follow-on Spring context failure was not an independent assertion result. Do not interpret the stale XML as a current execution or pass.

### Backend compilation and PostgreSQL tests

- `mvn -f backend/pom.xml -DskipTests test-compile`: **BUILD SUCCESS** on 2026-12-18. Maven compiled 31 test source files. The synchronization service source timestamp (17:14:27) precedes its generated class (17:14:39), and the synchronization integration test source timestamp (17:15:00) precedes its generated test class (20:12:29). This confirms the current service and newly added test source were compiled.
- `SyncApiPostgresIntegrationTest` was **not executed in this continuation**: required test variables are absent, and no credentials were inferred from `backend/.env`. Therefore advisory lock behavior, duplicate-create prevention, concurrent update handling, and PostgreSQL partial-batch persistence remain unverified against a live PostgreSQL 17 database.
- No live Flutter SQLite -> Spring Boot -> PostgreSQL -> Spring Boot -> Flutter SQLite round trip was run. The Flutter E2E test needs a configured backend endpoint and a database-backed running backend; no end-to-end evidence is available from this run.

### Flutter verification

Commands were run serially with one test worker and without dependency resolution:

| Command | Result |
|---|---|
| `flutter test --no-pub --concurrency=1 test/sync_connectivity_monitor_test.dart` | **2 passed**, 0 failed, 0 skipped. Reconnection transition, initial state/disposal, and repeated-event behavior reached assertions. |
| `flutter test --no-pub --concurrency=1 test/sync_coordinator_test.dart` | **1 passed**, 0 failed, 0 skipped. Unsupported queued record isolation/status reached assertions. |
| `flutter test --no-pub --concurrency=1 test/sync_comprehensive_test.dart` | **6 passed**, 0 failed, 0 skipped. Covers outbox conversion/order, crash recovery/backoff, refresh retry, paginated pull/tombstones/balance projections, and conflict preservation/resolution. |

The focused Flutter suites completed successfully under the resource-aware serial strategy. Earlier Windows error 1455 (JVM could not reserve memory because paging-file/commit capacity was insufficient) and Dart allocation/worker-thread failures remain evidence of host memory/commit and thread pressure at those earlier attempts. No IDE/background process was terminated, and paging-file settings were not changed. The successful latest focused runs do not prove all Flutter tests are runnable on this host.

### Latest implementation and status

- The sync notifier now coalesces overlapping invocations onto one in-flight future before awaiting owner/session lookup. This closes the race where connectivity and app-resume triggers could both pass an early in-flight check before either set the flag. The connectivity monitor's tests verify repeated network events do not start repeated monitor callbacks; provider-level overlap is not yet independently tested.
- Automatic synchronization is triggered on a network-unavailable -> available interface transition while the app remains open. App-resume triggering remains wired. Interface availability is only a connectivity hint; HTTP failures still use existing retry behavior.
- No domain adapters beyond accounts, categories, and transactions were introduced. Other existing domains remain unsupported by sync.
- **Current synchronization status: PARTIAL.** Backend compilation and the three listed Flutter suites passed, but live PostgreSQL concurrency/idempotency behavior and the complete cross-process round trip are blocked by missing dedicated test environment variables. Current PostgreSQL identity/version, provider-level trigger overlap, and broader device-to-device behavior remain unverified.

## PostgreSQL integration execution attempt (2026-12-18)

- Inspected `PostgresTestDatabase.java`. Local mode requires all three `SYNC_PG_TEST_*` values, rejects URLs unless they point to localhost/127.0.0.1/::1 port 5432 and exactly `personal_finance_test`, then verifies JDBC product, server major version 17, and `current_database()` before creating a per-test-class isolated schema. Flyway is directed to that schema and Hibernate remains `validate`. No database-wide drop or truncate is part of this helper.
- Windows service `postgresql-x64-17` reports `Running`; TCP probes and listener inspection confirm port 5432 is listening. `psql` is not available on PATH. Service/port state alone does not verify the running server's version or database identity.
- Process, User, and Machine scopes did not contain the three test variables. No credential values were read. A Maven process was started with the exact dedicated test URL and username and is waiting at PowerShell `Read-Host -AsSecureString` for the database password. The password is used only as a process environment variable for that Maven invocation and removed when it exits; no database connection, migration, or test result is available until input is supplied.
- **Result at report update:** `SyncApiPostgresIntegrationTest` has not yet begun; tests discovered/passed/failed/errors/skipped are therefore **not available**. Advisory locks, duplicate prevention, concurrent updates, partial batch success, rejected-operation handling, and persistence are not yet verified against the live database. Do not treat compilation or the older Surefire report as this execution.
- A subsequently supplied `mvn spring-boot:run` log shows the application started with the `dev` profile, then failed during Flyway connection setup with PostgreSQL SQLSTATE `08004`: SCRAM authentication was requested but no password was provided. The dev profile defaults to `personal_finance_dev`; this was an application startup attempt, not a test run. Spring Boot does not automatically import `backend/.env`, so values stored only in that file are not available to a plain `mvn spring-boot:run` launched from `cmd.exe`. The authentication failure occurred before Flyway could connect; no successful migration or database operation is evidenced. No credential values were read from the attachment.
