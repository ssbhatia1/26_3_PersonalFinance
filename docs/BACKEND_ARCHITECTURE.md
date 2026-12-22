# Backend Architecture Documentation (Spring Boot Scaffold)

| Metadata | Details |
|---|---|
| **Document ID** | BE-ARC-001 |
| **Project** | Personal Finance Management System (`personal_finance_backend`) |
| **Workspace** | `backend/` |
| **Base Package** | `com.personalfinance` |
| **Tech Stack** | Java 21, Spring Boot `3.3.4`, Spring Security, Spring Data JPA, Bean Validation, PostgreSQL, Maven |
| **Implementation Status** | Auth/profile/device/audit APIs and PostgreSQL schema are implemented; financial sync APIs are not yet implemented |

---

## 1. Purpose & Local-First Role

The `backend/` directory provides a modular, feature-based **Spring Boot** backend and PostgreSQL persistence for connected synchronization across a single user's authorized devices. The app remains local-first and must continue to function while offline.

- **Non-Mandatory Connectivity**: The Flutter app (`frontend/`) remains 100% local-first with SQLite as its primary store.
- **Zero Fake Business Logic**: Per project constraints, no unverified financial REST controllers, bank integrations, or hardcoded credentials are implemented in this scaffold.

---

## 2. Package Architecture (`com.personalfinance`)

```mermaid
flowchart TD
    classDef be fill:#ECFDF5,stroke:#10B981,stroke-width:1.5px,color:#065F46
    classDef cfg fill:#FFF7ED,stroke:#EA580C,stroke-width:1.5px,color:#9A3412
    classDef sec fill:#F5F3FF,stroke:#7C3AED,stroke-width:1.5px,color:#4C1D95

    App["PersonalFinanceApplication.java"]:::cfg --> Common["common/ (config, exception, response, security, audit, util)"]:::sec
    App --> Features["features/ (15 Modular Feature Packages)"]:::be
    Common --> SecCfg["SecurityConfig (Stateless + BCrypt)"]:::sec
    Common --> Exc["GlobalExceptionHandler -> ApiErrorResponse"]:::cfg
    Common --> Audit["AuditableEntity (createdAt, updatedAt, deletedAt, serverRevision)"]:::be
    Features --> PG[("PostgreSQL (Env-Configured, No Hardcoded Creds)")]:::be
```

### Common Infrastructure (`com.personalfinance.common`)

| Package | Class(es) | Responsibility |
|---|---|---|
| `common.config` | `SecurityConfig` | Stateless Spring Security filter chain placeholder (`BCryptPasswordEncoder(12)`); ready for JWT/OAuth2 resource server wiring. |
| `common.exception` | `GlobalExceptionHandler`, `ResourceNotFoundException` | Translates domain, validation, and unexpected exceptions into `ApiErrorResponse`. |
| `common.response` | `ApiResponse<T>`, `ApiErrorResponse` | Standardized JSON response and error envelopes. |
| `common.security` | `CurrentUserContext` | Resolves authenticated principal safely from `SecurityContextHolder` (never trusts client-supplied owner IDs). |
| `common.audit` | `AuditableEntity` | `@MappedSuperclass` supplying `createdAt`, `updatedAt`, tombstone `deletedAt`, and `serverRevision`. |
| `common.util` | `SyncConstants` | Shared `/api/v1`, `X-Idempotency-Key`, and `X-Device-Id` constants. |

### Feature Modules (`com.personalfinance.features.*`)

15 feature packages structured with only the subpackages relevant to each domain (`controller`, `service`, `repository`, `entity`, `dto`, `mapper`, `validation`):

`authentication`, `users`, `dashboard`, `accounts`, `transactions`, `categories`, `budgets`, `recurringtransactions`, `loans`, `financialgoals`, `investments`, `reports`, `attachments`, `backup`, `synchronization`.

---

## 3. Configuration & Migration Structure (`src/main/resources/`)

- `application.yml`: Base configuration (`spring.jpa.open-in-view: false`, `hibernate.ddl-auto: validate`, environment-driven `DB_URL`, `DB_USERNAME`, `DB_PASSWORD`, `PORT`).
- `application-dev.yml`: Development profile (`show-sql: true`, env-injected datasource credentials).
- `application-prod.yml`: Production profile requiring explicit environment/secret-manager injection.
- `db/migration/README.md`: Reserved directory for future Flyway/SQL PostgreSQL migrations.

---

## 4. Related Documents

- [Project Structure](PROJECT_STRUCTURE.md)
- [Frontend Architecture](FRONTEND_ARCHITECTURE.md)
- [04 - API Documentation](04_API_Documentation_OpenAPI.md)
- [06 - Offline Synchronization Documentation](06_Offline_Synchronization_Documentation.md)
