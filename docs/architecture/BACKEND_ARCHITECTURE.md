# Backend Architecture

**Status:** Target architecture with Phase 3 authentication, profile, and device-management APIs implemented. Remaining financial and synchronization features are not exposed as placeholder endpoints.

## 1. Target Layout

```text
backend/src/main/java/com/personalfinance/
├── PersonalFinanceApplication.java
├── common/                 # Shared primitives used across features only
├── security/               # Authentication filters, principal, authorization policies
├── configuration/          # Spring beans, profiles, Jackson, OpenAPI, CORS, persistence
├── exception/              # Exception types and global exception-to-HTTP mapping
├── audit/                  # Audit metadata/listeners and audit-event persistence contracts
└── features/
    └── <feature>/
        ├── controller/     # HTTP request/response boundary
        ├── service/        # Use cases and transaction/ownership orchestration
        ├── repository/     # Spring Data persistence interfaces
        ├── entity/         # JPA entities
        ├── dto/            # Request/response DTOs
        ├── mapper/         # DTO/entity/domain conversion
        └── validator/      # Feature-specific request/domain validation when needed
```

Use only subpackages needed by the implemented feature. Do not create empty controllers, service interfaces, validators, or package placeholders just to fill this template.

## 2. Responsibilities and Request Flow

```text
HTTP request
 -> security authentication and principal
 -> controller: bind + DTO validation
 -> service: authorization + use case + transaction
 -> repository: persistence
 -> mapper: response DTO
 -> ApiResponse / ApiErrorResponse
```

- **Controllers:** thin, versioned HTTP boundary; no SQL/JPA calls and no financial calculations.
- **Services:** application workflows, ownership enforcement, business invariants, transaction demarcation, and sync conflict decisions.
- **Repositories:** database access only. Prefer Spring Data interfaces; add custom queries for actual access patterns.
- **Entities:** persistence representation, not public API contracts. Avoid exposing JPA entities from controllers.
- **DTOs:** validated external input and stable response shape; never bind untrusted owner IDs as authorization.
- **Mappers:** explicit conversion; use MapStruct only if mapping complexity warrants the dependency.
- **Validators:** use Jakarta Bean Validation for request-level checks; keep cross-row/business invariants in services.

## 3. Feature Packages

Initial package candidates: `authentication`, `users`, `accounts`, `transactions`, `categories`, `budgets`, `recurringtransactions`, `loans`, `financialgoals`, `investments`, `attachments`, `backup`, and `synchronization`.

Add a module only when its API/use case is being implemented. Reports/dashboard may initially be query use cases over existing data modules rather than separate persistence modules.

## 4. Security and Ownership

- Resolve the owner from a verified Spring Security principal.
- Services enforce `owner_id`/tenant scope on every read and write, including lookups by entity ID.
- Never trust a user ID supplied by the Flutter client as an authorization decision.
- Keep password/session material out of DTO responses and logs.
- Use stateless access tokens only after a concrete issuer, validation, expiry, refresh/revocation, and key-rotation policy is approved.
- Permit anonymous access only to explicitly designed authentication/health endpoints; the current permit-all auth route is a placeholder, not a production policy.
- Configure CORS narrowly for known clients if browser clients become supported.
- Secure backups and attachment endpoints independently from ordinary record APIs.

## 5. Database Access and Transactions

- PostgreSQL is the server persistence store only for synchronized/remote state.
- Add Flyway or an equivalent ordered migration tool before introducing entities.
- Keep Hibernate schema generation in `validate` mode outside disposable tests.
- Use `@Transactional` on service-level use cases that must be atomic.
- Use optimistic version/revision checks for sync conflict-sensitive records.
- Store monetary values as integer minor units plus ISO currency code; use exact numeric types only when a specific domain requires greater precision.
- Index owner-scoped query paths and enforce uniqueness/relationship rules in the database.
- Design deletion/tombstone policy explicitly for sync; never rely on cascading deletes that erase unsynchronized history.

## 6. API Response and Error Contract

Reuse `ApiResponse<T>` for successful responses and `ApiErrorResponse` for failures.

- Use standard status codes: `200/201/204`, `400`, `401`, `403`, `404`, `409`, `422` only where semantics are distinct, and `500`.
- Error codes are stable identifiers, not exception class names.
- Validation errors return safe field-level details.
- Unexpected errors return a generic message, request path, timestamp, and correlation ID; stack traces remain server-side.
- Use consistent JSON property naming and ISO-8601 UTC timestamps.
- Bound and document pagination.
- Return `409 Conflict` for stale revisions/idempotency-key collisions with a clear machine-readable code.
- Avoid success-shaped fallbacks and broad exception swallowing.

## 7. Configuration

- Keep `application.yml` for safe shared defaults.
- Use `application-dev.yml`, test overrides, and production environment/secret manager for profile-specific settings.
- Require valid `DB_URL`, `DB_USERNAME`, and `DB_PASSWORD` for deployed environments; an empty default datasource is not an operational configuration.
- Keep signing keys, credentials, and tokens out of Git and application images.
- Validate configuration at startup; fail fast on missing required production settings.
- Centralize allowed origins, request limits, timeouts, and logging levels in typed configuration.
- Do not enable verbose SQL/bind logging in production.

## 8. Logging and Audit

- Use SLF4J parameterized messages; include request/correlation ID, feature, operation, and outcome.
- Log authentication and authorization events without passwords, bearer tokens, reset codes, or sensitive payloads.
- Avoid logging whole transaction DTOs, account references, backup contents, or attachment content.
- Security audit events and financial audit records are distinct concerns. Audit records must be access-controlled, transactionally consistent where required, and append-only by policy.
- Record sufficient safe metadata for diagnosis while honoring data minimization.

## 9. Testing

- Unit-test service rules without Spring where practical.
- Controller tests verify request validation, status codes, response envelopes, and safe errors.
- Repository tests validate query semantics and ownership constraints against PostgreSQL-compatible behavior.
- Integration tests use an isolated PostgreSQL instance/container once infrastructure is approved; H2-only tests are not proof of PostgreSQL compatibility.
- Migration tests build schema from empty and prior supported versions.
- Sync tests verify idempotency, stale revisions, retries, deletion/tombstones, and owner isolation.
- Never use production credentials or real user finance data in tests.

## 10. Current Implementation Status

Existing backend code includes the Spring Boot application scaffold, common response/error/security helpers, PostgreSQL environment placeholders, and a small set of helper tests. Feature packages are largely `package-info.java` only. No financial endpoints, JPA entities/repositories, or database migrations are currently implemented. This document describes the target, not a claim of existing functionality.
