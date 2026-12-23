# Complete Backend Architecture Audit

**Audit date:** 2026-12-22 (Asia/Calcutta)
**Scope:** Java/Spring backend, PostgreSQL/Flyway, Flutter SQLite repositories and sync integration. Source and test code were inspected; backend Maven tests were started and their observed results are summarized below. This is a source audit, not a production penetration test or deployment certification.

## Executive result

The repository has a real Spring Boot backend with JWT authentication, device sessions, PostgreSQL persistence, financial CRUD, reports, dashboard, notifications, recurring execution, and a deliberately narrow synchronization API. It must be preserved and extended incrementally. It is not a cloud mirror of the full SQLite product: attachments and backup/restore have no backend implementation; sync accepts only category/account/transaction; many other modules exist in both stores but have no sync path; and direct server CRUD does not publish sync changes.

Highest-impact issues:

1. Offline SQLite stores monetary values as `REAL`, while PostgreSQL financial APIs use integer minor units (`BIGINT`). Flutter models and calculations frequently use `double`; conversions and currency exponent behavior need a single audited contract.
2. Sync coverage is partial and its server change feed is only populated by sync push, not normal REST CRUD. Several local edits therefore cannot round-trip across devices.
3. Backend tests compile, but PostgreSQL integration tests cannot run here without the configured dedicated PostgreSQL test database or Docker. They report errors rather than being skipped.
4. Backend attachment and backup/restore endpoints, services, repositories, entities, and migrations are absent. Flutter currently performs these operations locally.

## System and persistence map

- Backend: `backend/pom.xml` declares Java 21, Spring Boot 3.3.4, Web, Security, JPA, Validation, OAuth2 resource server, PostgreSQL, Flyway, and Testcontainers. `backend/src/main/resources/application.yml` uses environment-provided DB/JWT values, `ddl-auto: validate`, and Flyway.
- PostgreSQL schema: `backend/src/main/resources/db/migration/V1__initial_financial_sync_schema.sql` through `V4__reports_local_date_index.sql`. The schema uses `TIMESTAMPTZ`, `DATE`, JSONB settings and integer minor units for financial amounts. Hibernate is validation-only; schema changes require planned Flyway migrations.
- Offline store: `frontend/lib/core/database/database_tables.dart`, `database_migrations.dart`, and `app_database.dart`. Financial values remain SQLite `REAL` in numerous tables (account balances, transactions, budgets, loans/repayments, investments, goals, recurring records). There are local sync outbox/state/conflict tables and account-link mapping.
- API client: `frontend/lib/core/sync/backend_sync_client.dart`; coordination and SQLite application logic in `sync_coordinator.dart` and `sync_outbox_repository.dart`.
- Working tree: `frontend/android/build/reports/problems/problems-report.html` was already modified at audit start and was preserved.

## Architecture and cross-cutting findings

| Area | Evidence and current behavior | Gap / impact | Priority |
|---|---|---|---|
| Authentication and sessions | `SecurityConfig` is stateless HS256 JWT resource-server auth; key must be configured and at least 256 bits. `AuthenticationService` uses Spring PBKDF2, hashed opaque refresh tokens, rotation/reuse family revocation, device records, audit events. Device API supports revocation. | Strong foundation; verify production secret rotation/key lifecycle and operational rate-limit behavior. Swagger/OpenAPI paths are publicly permitted in `SecurityConfig`, so production exposure is a deployment/documentation policy decision. | P2 |
| Authorization and ownership | `CurrentUserContext` binds operations to JWT subject; services/repositories generally take owner ID; transaction locks query by owner; sync verifies device ownership. | Must continue asserting cross-owner attempts return no data and do not mutate records; security correctness relies on service-level owner predicates, not method-level roles. Some test environment could not execute integration assertions. | P1 |
| Error handling | `GlobalExceptionHandler` maps validation, authentication, conflict, not-found and generic errors into API envelopes; `server.error` hides details. Sync masks operation failures. | Generic handler and sync rejection statuses need endpoint contract tests to ensure useful safe codes and no exception detail leakage. | P2 |
| Migrations | Four PostgreSQL Flyway scripts; `ddl-auto: validate`; schema has ownership FKs, checks, unique constraints, soft-delete timestamps and minor-unit amounts. | PostgreSQL migration/constraint tests are blocked by unavailable PostgreSQL/Docker in this run. Migration evolution and upgrade-from-existing-database behavior need a live PostgreSQL baseline. | P1 |
| Validation | DTO records use Jakarta constraints and controllers commonly use `@Valid`; services add business checks (currency, transfer shape, dates, balances). | Settings value validation is shallow and several APIs have behavior rules beyond declarative validation. Audit all bad-type, range, enum, cross-field, and maximum-size cases at service/controller boundaries. | P2 |
| Observability | Correlation ID filter and sanitized exception response exist; auth and financial audit events are persisted. | Review retention, access control and redaction for audit records; notification listener logs owner/schedule identifiers and exception stack. Ensure no request bodies/tokens are logged. | P2 |

## Financial correctness

- Backend account/transaction/budget/loan/investment/goal schema and DTOs primarily use `long` minor units; rates/percentages use `BigDecimal`. This is suitable for exact arithmetic when currency exponent rules are respected.
- `TransactionService` locks owner-scoped account rows in sorted order, applies balance deltas transactionally, reverses old deltas on update/delete, checks matching account currency and validates local date against the supplied timezone. Completed income/refund/adjustment credit, expense/reversal debit, transfer debits/credits; non-completed transactions do not alter balances.
- SQLite tables use `REAL` and frontend model/provider code uses `double`, including transaction amounts, account balances, budget limits, loan repayments, investments and goals. The sync coordinator rounds values into `amountMinor`; this creates precision/rounding risk at the local/API boundary and currently only covers a subset of entities.
- PostgreSQL `amount_minor` is a `BIGINT` with positive checks; currency is a three-letter code and transaction timezone/local-date are explicit. Some account/recurring/transaction relation constraints enforce same-currency references. Currency minor digits are not consistently surfaced as a currency-aware scale contract to Flutter; do not assume every ISO currency has two minor digits.
- Loan repayment derives principal/interest and creates a corresponding transaction under a DB transaction and idempotency key. Interest accrual/amortization is not a generalized schedule engine; validate the product's calculation assumptions and edge cases before claiming support for variable rates, compounding, or day-count conventions.
- Budgets/reports aggregate completed transaction rows and depend on local-date/date-range query semantics; verify boundary inclusivity, timezone, currency grouping, and soft-delete/status filters against PostgreSQL.
- Investments and goals have backend CRUD and arithmetic/summary behavior but no sync support. Verify return methods and rounding with tests; displayed market value is not independently priced by a market-data feed.

## Security findings

- Passwords: PBKDF2 via `Pbkdf2PasswordEncoder.defaultsForSpringSecurity_v5_8()`; no plaintext password persistence observed.
- Access token: signed HS256, issuer-validated, short configured TTL; secret is environment sourced and minimum 256 bits enforced.
- Refresh/session: random 32-byte refresh token returned once; only SHA-256 hash persisted; refresh rotation and reuse family revocation; device ownership and revocation checked. Tokens are not shown in the report.
- API: auth endpoints register/login/refresh and API docs are permitted; remaining endpoints require authentication. User ownership is embedded in queries and service calls.
- Local Flutter: session storage is separate from backend token storage, but SQLite financial data is not encrypted by the inspected database setup. This is a device-at-rest exposure concern. Backend's future attachment/backup storage will need explicit encryption, access control, retention and restore integrity design.
- No evidence in the inspected source of password/token logging. Keep tests for this property; avoid logging payloads in sync failures.

## Test audit

Backend test sources include `backend/src/test/java/com/personalfinance/features/**` service and API integration suites, `PostgresMigrationIntegrationTest`, PostgreSQL sync/reports integration tests, scheduler tests, and `ApiResponseTest`. These include many real behavior assertions; they are not just file-presence checks. Testcontainers and a dedicated PostgreSQL test database are required by `PostgresTestDatabase`.

The executed command was `mvn -f backend/pom.xml test`.

| Result | Observed |
|---|---|
| Passed | 48 tests, including `ApiResponseTest` and service/unit tests. |
| Failed | 0 assertion failures. |
| Errors | 39 tests errored during PostgreSQL integration startup (one migration test and 38 tests in API/scheduler/sync/reports integration suites). |
| Skipped | 0. |
| Blocked | All 39 errored PostgreSQL integration tests are blocked by unavailable Docker and absent `SYNC_PG_TEST_*` dedicated DB configuration. These tests intentionally do not skip. |
| Not executed | Flutter tests were inspected but not run. |

Surefire reported 87 total tests, 0 failures, 39 errors, and 0 skipped. Maven exited with BUILD FAILURE. Main and test sources compiled before test execution.

Do not interpret this as a passing backend suite. Re-run with the dedicated test database using the approved project command. No H2 substitution is appropriate.

## Module-by-module source findings

See [MODULE_COMPLETENESS_MATRIX.md](MODULE_COMPLETENESS_MATRIX.md) for per-layer status and module-specific exact paths, impacts, required changes, tests, and priorities. See [ONLINE_OFFLINE_GAP_ANALYSIS.md](ONLINE_OFFLINE_GAP_ANALYSIS.md) for store parity and sync gaps.

## Audit limitations

This audit did not change application source, schema, or Flutter screens. It did not test a deployed service, review runtime infrastructure/secret management, run Flutter tests, or obtain a successful PostgreSQL integration environment. Source claims are grounded in the listed files and inspected behavior; unexecuted runtime behavior is marked unverified.
