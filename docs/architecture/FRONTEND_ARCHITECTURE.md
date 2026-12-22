# Frontend Architecture

**Status:** Proposed target; current implementation remains in place pending migration approval.

## 1. Target Layout

```text
frontend/
├── lib/
│   ├── app/                 # App shell, routing/navigation, theme, composition root
│   ├── configuration/       # Runtime/build configuration and environment selection
│   ├── core/                # Database/platform primitives, errors, logging, shared utilities
│   ├── shared/              # Stable cross-feature UI, value types, common presentation helpers
│   └── features/
│       └── <feature>/
│           ├── presentation/ # Screens, widgets, Riverpod controllers/providers
│           ├── domain/       # Use cases, rules, domain models, repository contracts when useful
│           └── data/         # Repository implementations, local/remote data sources, DTO mapping
└── test/
    ├── unit/
    ├── widget/
    ├── integration/
    └── support/
```

Existing tests currently live directly under `frontend/test/`. Do not move them solely to match this proposed layout; reorganize only as part of an approved migration.

## 2. Layer Responsibilities

### `app/`

- Own `PersonalFinanceApp`, startup, navigation, global theme, and Riverpod `ProviderScope`.
- Compose concrete repository implementations and application services.
- Keep application startup free of destructive database cleanup and feature workflows.

### `configuration/`

- Own typed configuration such as selected build flavor, optional sync base URL, and non-secret feature flags.
- Read Flutter compile-time values through one typed configuration boundary.
- Validate required values at startup and surface actionable configuration errors.
- Never store secrets, private API keys, or credentials in the shipped client.

### `core/`

- Own low-level cross-feature primitives: SQLite connection/migration runner, file storage abstractions when needed, error types, logging adapter, date/ID utilities.
- Do not house transaction, budget, loan, or account business rules.
- Use platform-specific implementations behind a small boundary only when the feature needs platform variation.

### `shared/`

- Own genuinely reused UI components and cross-feature display types.
- Avoid sharing feature-specific database models or repositories here.
- A concept used by only one feature stays in that feature.

### `features/<feature>/presentation/`

- Widgets render state and dispatch user actions.
- Riverpod Notifiers/controllers coordinate UI state and invoke domain workflows.
- Present loading, empty, success, and error states explicitly.
- Do not issue SQL, open files directly, or call `http` from widgets.

### `features/<feature>/domain/`

- Add only when the feature has meaningful business rules/use cases, a contract needed by multiple implementations, or domain types that must not depend on persistence/UI.
- Keep pure Dart and independently testable.
- Repository interfaces belong here when useful; avoid one interface per concrete class without a real boundary/testability need.

### `features/<feature>/data/`

- Implement repository contracts and map SQLite/remote representations into domain values.
- Own SQL, row mapping, persistence transaction boundaries, serialization and local file metadata.
- A local data source is an implementation detail; do not add a one-method wrapper around every query.
- Remote sync adapters are introduced only with an approved sync feature and must not replace the local source of truth.

## 3. Provider and Repository Composition

- Keep Riverpod at UI/application composition boundaries; domain logic should be ordinary Dart.
- Providers construct or expose feature workflows/repositories; widgets do not instantiate repositories.
- Inject the database connection through composition rather than reading a global singleton from every feature.
- Existing concrete repositories may remain until their migration is approved.
- Expose a repository contract only if domain code needs to depend on it, or if local/remote/fake implementations must be selected behind the same boundary.
- Avoid repository inheritance hierarchies and generic CRUD abstractions.

## 4. Local Data and Write Rules

- Feature repository is the entry point for feature data access.
- Database schema/table names and SQL remain below the repository/data-source boundary.
- Multi-row writes use one SQLite transaction. Balance changes, transaction rows, audit entries, and linked state changes commit or roll back together.
- Use parameterized SQL, explicit ordering, bounded reads, and pagination for potentially large ledgers.
- Perform user ownership checks in queries, not only in UI filters.
- Exports are explicit user actions. Backups have schema/version metadata and must not include authentication secrets.
- Keep attachments in app-managed storage and verify existence/integrity on restore.

## 5. Error Handling

- Domain rules return a typed result/failure or throw a documented domain exception; do not use strings as error protocols.
- Data layer translates SQLite/platform failures into actionable repository failures while preserving the original cause for diagnostics.
- Providers expose errors to presentation; screens show safe, useful messages and provide retry/recovery where applicable.
- Do not swallow failures, return empty data after an unexpected database error, or report success after a failed write.
- Cancellation/disposal must be respected: async provider work checks lifecycle before mutating state.

## 6. Feature Dependency Rules

- A feature can depend on stable public contracts of another feature only when the use case requires it.
- The dashboard and reports are read-model consumers; they must not own ledger mutations.
- Transactions own ledger write rules. Accounts own account metadata. A cross-feature accounting workflow should be an explicit use case with one atomic database transaction, not a chain of independent repository mutations.
- Authentication owns local identity/session. Session tokens live in platform secure storage; SQLite stores only a one-way token hash, and legacy plaintext tokens are migrated before restoration. Financial data access must apply that identity consistently.
- Backup/restore coordinates data-layer import/export but should use a schema-aware service and never bypass database integrity guarantees.

## 7. Testing

- Unit tests: pure domain calculations, validation, recurrence scheduling, currency/money behavior.
- Repository tests: real SQLite implementation, foreign keys enabled, transaction rollback, migration, ownership boundaries.
- Widget tests: visible behavior and user interaction, with providers/fakes supplied through Riverpod overrides.
- Integration tests: registration/session, transaction lifecycle, transfer invariants, restore round trip, and startup.
- Shared fixtures belong in `test/support/`; avoid hidden dependence on production demo data.
- Every regression test should fail before the corresponding fix and assert a user-visible/data-integrity invariant.

## 8. Existing-to-Target Mapping

Current code already has `app/`, `core/`, `shared/`, and feature `data/` + `presentation/` layers. The proposal adds `configuration/` and selective `domain/` layers; it does not require blanket migration or empty domain directories. See [Feature Boundaries](FEATURE_BOUNDARIES.md) for per-module guidance.
