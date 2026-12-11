# Personal Finance — Backend Scaffold (Spring Boot)

> **Status:** `EARLY IMPLEMENTATION` — The backend provides registration/login with signed JWT access tokens and initial account, user, and attachment-metadata APIs. Other financial modules and multi-device synchronization remain scaffolding; this is not yet a production-ready sync service.

---

## Architecture Alignment

- **Local-First Boundary**: The Flutter client (`../frontend/`) continues to run 100% offline using local SQLite (`personal_finance_app.db`).
- **Role of Backend**: Optional opt-in cloud synchronization across the same authenticated user's authorized devices, with idempotent outbox processing, revision-based conflict checks, and strict owner isolation.
- **No Bank Integrations**: No external Open Banking or bank aggregation adapters are included.

---

## Tech Stack

- **Java**: 21
- **Framework**: Spring Boot `3.3.4` (Web, Security, Data JPA, Bean Validation)
- **Database Target**: PostgreSQL (`org.postgresql:postgresql` runtime driver)
- **Build Tool**: Apache Maven

---

## Package Structure (`com.personalfinance`)

```text
src/main/java/com/personalfinance/
├── PersonalFinanceApplication.java
├── common/
│   ├── audit/         # AuditableEntity base metadata (createdAt, updatedAt, deletedAt)
│   ├── config/        # SecurityConfig placeholder (stateless + BCryptPasswordEncoder)
│   ├── exception/     # GlobalExceptionHandler & ResourceNotFoundException
│   ├── response/      # Standardized ApiResponse & ApiErrorResponse envelopes
│   ├── security/      # CurrentUserContext helper
│   └── util/          # SyncConstants
└── features/          # 15 isolated feature modules:
    ├── authentication/
    ├── users/
    ├── dashboard/
    ├── accounts/
    ├── transactions/
    ├── categories/
    ├── budgets/
    ├── recurringtransactions/
    ├── loans/
    ├── financialgoals/
    ├── investments/
    ├── reports/
    ├── attachments/
    ├── backup/
    └── synchronization/
```

---

## Environment Variables (No Hardcoded Credentials)

Configure before running against PostgreSQL:

| Variable | Description |
|---|---|
| `SPRING_PROFILES_ACTIVE` | `dev` or `prod` |
| `DB_URL` | JDBC PostgreSQL URL (e.g., `jdbc:postgresql://localhost:5432/personal_finance`) |
| `DB_USERNAME` | PostgreSQL role username |
| `DB_PASSWORD` | PostgreSQL role password |
| `JWT_SECRET` | Base64-encoded random secret with at least 32 bytes for signing access tokens |
| `JWT_EXPIRATION_MS` | Optional access-token lifetime in milliseconds (defaults to `86400000`) |
| `PORT` | Optional HTTP server port (defaults to `8080`) |

---

## Build & Test Commands

```powershell
cd backend
mvn clean compile
mvn test
```
