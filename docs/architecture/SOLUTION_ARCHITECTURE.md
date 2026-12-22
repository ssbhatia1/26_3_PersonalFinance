# Solution Architecture

**Status:** Proposed target architecture; documentation only  
**Baseline:** Phase 0 repository audit, 2026-12-09  
**Implementation gate:** No source moves or structural refactors are authorized by this document. Review the migration sequence below and approve it before changing existing source paths.

## 1. Architecture Goals

- Keep the Flutter application useful without a network connection.
- Keep financial writes, calculations, and persistence boundaries explicit and testable.
- Make cloud synchronization optional and isolated from everyday local workflows.
- Use feature modules as ownership boundaries without creating empty layers or interfaces.
- Preserve existing behavior during any later migration; migrate incrementally and verify after each step.

## 2. System Context

```text
Flutter app
  app shell / feature UI
       |
  feature use cases and repositories
       |
  local SQLite (operational source of truth)
       |
  optional sync coordinator -> HTTPS API -> Spring Boot services -> PostgreSQL
```

The backend and synchronization path are optional. The local database remains usable and authoritative for unsynchronized work. The server stores authenticated users' synchronized data and accepts idempotent, revision-aware changes; it is not a dependency for local reads or writes.

## 3. Frontend and Backend Responsibilities

| Component | Owns | Must not own |
|---|---|---|
| Flutter presentation | Navigation, input, display formatting, accessibility, user-facing loading/error state | SQL, HTTP protocol details, authoritative accounting rules |
| Flutter domain | Feature rules, validation, calculations, use cases, repository contracts where useful | Flutter widgets, SQLite/HTTP packages |
| Flutter data | SQLite mappings/queries, file storage, backup serialization, future remote adapters | UI decisions or duplicated business rules |
| Flutter app/core/shared/configuration | Composition, cross-cutting primitives, common UI, runtime configuration | Feature-specific business logic |
| Spring controllers | HTTP binding, request validation, response status/headers | Persistence logic, authorization decisions based on client owner IDs |
| Spring services | Server-side use cases, transaction boundaries, ownership checks, sync conflict policy | HTTP serialization or direct SQL in controllers |
| Spring repositories | Persistence access through JPA | Business workflows or API concerns |
| PostgreSQL | Durable synchronized server state | Replacing local SQLite for offline usage |

## 4. Dependency Direction

Allowed dependency direction:

```text
presentation -> domain
data -> domain
app/composition -> presentation + data
feature A domain -> stable public contract of feature B only when necessary
```

Rules:

- Domain code must not import Flutter UI, Riverpod, SQLite, file-picker, or HTTP packages.
- Presentation must not import database tables or execute SQL.
- Data implementations satisfy domain contracts; dependency injection chooses implementations.
- Cross-feature workflows are coordinated by a use case in the feature that owns the workflow, or by a small explicit application-level use case when ownership is genuinely shared.
- Avoid feature-to-feature imports of private implementation details. Use a public model/contract, event, or workflow entry point.
- `shared/` and backend `common/` are for stable cross-cutting code, not a dumping ground.

## 5. Local-First and Synchronization Boundaries

1. All core ledger operations must work offline.
2. A successful local write commits to SQLite before any network request is attempted.
3. UI screens and feature use cases depend on feature repository contracts, not on a backend client.
4. When sync is introduced, local mutations enqueue durable outbox records in the same SQLite transaction as the domain mutation.
5. A sync coordinator sends queued changes with an idempotency key and stable client/device identifier; it records acknowledgements and server revisions locally.
6. Retries are safe and bounded. Connectivity is not evidence that a write succeeded.
7. Conflict rules are explicit per entity and versioned. Never silently overwrite a newer local or server revision.
8. Server user identity comes from the authenticated principal, never from an owner ID trusted from a request body.
9. Attachments require explicit upload/download metadata and integrity checks; ordinary financial API payloads do not embed file bytes.
10. No banking integration, background sync, or cloud dependency is implied by these structural documents.

## 6. Persistence and Financial Integrity

- SQLite access is owned by feature data sources/repositories and `core/database` infrastructure.
- Use parameterized SQL and explicit transactions for multi-row accounting workflows.
- A transaction that changes a ledger entry and account balances must be atomic, reversible, and auditable.
- Restore and migration operations must preserve referential integrity; they must never disable constraints as a general workaround.
- Do not delete user data as a side effect of app startup. Destructive maintenance requires an explicit user-visible operation, a recoverable backup, and tests.
- Adopt integer minor units with an explicit ISO currency code before introducing cross-device financial synchronization. Until that migration is approved, document current floating-point behavior as a known risk.
- No layer may invent exchange rates or aggregate unlike currencies as if they were equivalent.

## 7. API and Response Conventions

No financial REST API is currently implemented. When it is:

- Prefix routes with `/api/v1`.
- Use resource-oriented nouns, consistent plural collection paths, and standard HTTP status codes.
- Success uses the existing `ApiResponse<T>` envelope: `success`, `message`, `data`, and `timestamp`.
- Errors use `ApiErrorResponse`: stable machine-readable `code`, safe `message`, HTTP `status`, request `path`, and `timestamp`; add field-level validation details and a correlation/trace ID when available.
- Never expose stack traces, SQL, tokens, credentials, or internal exception messages in public responses.
- Use pagination for collections and stable ordering. Bound page size.
- Use idempotency keys for retriable sync mutations and revision/ETag preconditions for conflict-sensitive updates.
- Validate request DTOs at the boundary, then apply ownership and domain rules in services.

## 8. Configuration and Observability

- Flutter build-time configuration may select environment/base URL and feature flags; do not embed credentials or private signing material in the app.
- Local-first functionality must not require environment configuration or network secrets.
- Backend configuration is externalized through Spring profiles and environment/secret-manager values. Require explicit datasource settings outside local development; never commit secrets.
- Keep `ddl-auto: validate` (or equivalent) in deployed environments and introduce reviewed, ordered PostgreSQL migrations before adding persistence.
- Flutter logs use `debugPrint`/the selected logging facade for diagnostics, with debug-only verbose logging.
- Backend uses SLF4J parameterized logging with request correlation IDs and structured fields where practical.
- Never log passwords, tokens, reset codes, full backup contents, account references, or sensitive financial records. Log entity IDs only when appropriately scoped and non-sensitive.

## 9. Testing Strategy

- Feature unit tests cover domain calculations and validation without SQLite or widgets.
- Repository tests use an isolated in-memory/local database with production foreign-key behavior enabled.
- Integration tests cover atomic accounting workflows, migration/restore paths, ownership isolation, and idempotent sync behavior.
- Widget tests validate presentation behavior and meaningful states, not implementation-specific widget counts unless they are stable accessibility contracts.
- Spring tests cover domain services, validation, owner isolation, controller status/envelopes, and PostgreSQL migration compatibility.
- CI runs format/analyze, Flutter tests, Maven tests, and relevant build checks. Do not mark the suite green when a stage is skipped.
- Baselines and limitations are tracked in [the Phase 0 test report](../audit/TEST_BASELINE_REPORT.md).

## 10. Proposed Structural Migration and Approval Gate

The target package design is described in the companion documents. A later source migration should proceed in small, reviewable steps:

1. Agree on feature ownership, naming, and import/dependency rules.
2. Select one feature with focused tests; establish current behavior before moving files.
3. Add a domain layer only where it provides an actual use case, model, or repository contract.
4. Move one feature at a time using IDE refactoring, preserve public behavior, run focused tests/analyze.
5. Extract composition/configuration only after call sites are understood.
6. Move backend package placeholders only when implementing real behavior; do not create empty packages to satisfy a diagram.
7. Complete full validation and review the diff before merging.

**Approval required before step 2.** This phase creates architecture documentation only; existing source files and package paths remain unchanged.

## 11. Architecture Decision Summary

| Decision | Choice |
|---|---|
| Client operational database | Local SQLite |
| Offline behavior | Required for core workflows |
| State management | Riverpod at presentation/composition boundary |
| Frontend organization | Feature-first, layers added when useful |
| Backend role | Optional authenticated sync/API, not required for local workflows |
| Backend database | PostgreSQL, introduced with explicit migrations |
| Sync behavior | Durable local outbox, idempotent delivery, revision-aware conflict handling |
| Monetary representation | Minor-unit integer migration is a prerequisite for reliable sync |
