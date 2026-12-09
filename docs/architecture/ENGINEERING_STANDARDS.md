# Engineering Standards

These standards apply to future changes. They do not authorize moving existing files or changing application behavior without an approved migration/task.

## 1. Naming and Layout

### Flutter/Dart

- Use `snake_case.dart` file names and `UpperCamelCase` types.
- Use `lowerCamelCase` members and `lowerCamelCaseProvider` provider names.
- Name feature directories by domain in `snake_case`; maintain existing module names during migration unless a rename is separately approved.
- Keep one primary public type per file where that matches existing project style.
- Avoid ambiguous suffixes such as `Helper` and `Manager`; name by role (`Repository`, `Notifier`, `UseCase`, `DataSource`) only when that role is real.

### Java

- Use `UpperCamelCase` classes, `lowerCamelCase` methods/fields, and package names in lowercase.
- Use descriptive DTO suffixes (`CreateTransactionRequest`, `TransactionResponse`) and explicit service/repository names.
- Keep package and endpoint names stable once published; APIs are versioned.

## 2. Dependency and Layer Rules

- Presentation depends on domain contracts/use cases, never SQL or HTTP clients.
- Domain remains framework-independent when present.
- Data implements domain contracts and owns external I/O.
- Spring controllers depend on services; services depend on repositories/contracts; repositories do not depend on controllers.
- Avoid circular feature dependencies; use a coordinating use case or a stable public contract.
- Do not add a wrapper/interface/package with no distinct behavior, ownership, or test seam.

## 3. Repository Interfaces

- Define an interface at the domain boundary when a use case needs an abstraction independent from persistence, when there are multiple legitimate implementations, or when it materially simplifies unit testing.
- Do not define an interface mechanically for every repository implementation.
- Keep method names use-case-oriented and scoped (e.g. owner/user scope is explicit).
- Do not return SQLite rows, JPA entities, raw SQL maps, or HTTP response objects across the boundary.
- Mutating operations return a meaningful result or a typed failure; they do not silently ignore database errors.

## 4. Error Handling

- Validate cheap input constraints at the UI/API boundary for usability, and enforce invariants again in domain/service/database layers.
- Use typed error/failure categories for validation, not-found, conflict, unavailable storage/network, and unexpected failures.
- Preserve causal exceptions for internal logs; redact sensitive details in user/API messages.
- Never catch broadly just to continue, convert failure to empty success, or swallow migration/import errors.
- Provide context-specific recovery actions such as retry, re-authenticate, or restore from backup.

## 5. API Conventions

- JSON success uses `ApiResponse<T>`; error uses `ApiErrorResponse`.
- Version external APIs under `/api/v1`.
- Use ISO-8601 UTC timestamps, documented money/currency units, explicit pagination, stable error codes, and standard HTTP status codes.
- Enforce authentication and owner-scoping server-side on every resource operation.
- Use idempotency keys for retryable sync writes. Define idempotency-key retention and payload mismatch behavior.
- Do not return secrets or internal stack details.

## 6. Configuration and Secrets

- Commit safe defaults only.
- Local app config must not require network access.
- Use build-time Flutter defines only for non-secret configuration.
- Use environment variables or secret managers for backend secrets; validate required production settings at startup.
- Never log or commit passwords, tokens, reset codes, signing keys, production database credentials, or full backups.

## 7. Logging and Auditing

- Logs describe operation and result, not entire financial objects.
- Include safe request correlation and feature/operation context.
- Avoid print/log calls in domain code; route through the platform logging boundary where needed.
- Keep financial audit history and operational/security logs separate.
- Audit entries for an accounting mutation must commit atomically with the mutation, subject to explicit retention/access policy.

## 8. Database Standards

- All SQL is parameterized.
- Ownership scope is applied within the query.
- Every multi-record business mutation has one transaction boundary.
- Keep foreign keys enabled in production and tests.
- Use explicit ordered schema migrations; fail loudly if a migration cannot complete.
- No destructive repair on application startup.
- Use integer minor units and explicit currency code for financial amounts before sync is enabled.
- Index observed query predicates and verify query plans for large datasets.

## 9. Offline-First and Sync Standards

- UI reads/writes local state; connectivity must not gate a core action.
- Persist local mutation and outbox item atomically.
- Sync is at-least-once delivery with idempotent server application, explicit acknowledgement, retry/backoff, and revision tracking.
- Never assume last-write-wins is safe for financial records.
- Define conflicts and deletion/tombstone behavior before implementing each synchronized entity.
- Keep account ownership, encryption, key lifecycle, and attachment transfer policy explicit.

## 10. Testing and Validation

- Test behavior, invariants, and boundaries, not private implementation details.
- Tests use isolated data, stable clocks/IDs where useful, and no demo-user dependence.
- Database tests run with foreign keys on and verify both successful commit and rollback.
- Flutter: format, `dart analyze --fatal-warnings`, focused tests, then full `flutter test`.
- Backend: Maven compile/test, migration integration tests, and API contract tests as features are added.
- CI must execute the checks it reports; skipped commands are visibly reported.
- Update architecture/API/database docs when their relevant contracts change.

## 11. Change and Migration Discipline

1. Capture the existing behavior and baseline.
2. Prepare a file-by-file, bounded migration plan for structural moves.
3. Obtain review/approval before moving source files.
4. Move one coherent feature at a time and preserve public behavior.
5. Run focused validation and review the full diff.
6. Do not combine unrelated security/data-model/feature changes with package moves.

## 12. Current Quality Gate

The Phase 0 baseline recorded 11 Flutter analyzer warnings and an incomplete Flutter test run with failures; backend tests passed 3/3. These are known baseline issues, not accepted standards. See [TEST_BASELINE_REPORT.md](../audit/TEST_BASELINE_REPORT.md).
