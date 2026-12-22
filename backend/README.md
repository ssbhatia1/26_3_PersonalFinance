# Personal Finance — Spring Boot Backend

> **Status:** Phase 3 implementation in progress. Authentication, refresh-token rotation, user profile, and device-management APIs are implemented. Financial CRUD, reports, attachments, and synchronization APIs are implemented as backend modules and remain subject to integration and production validation.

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

Passwords are hashed with PBKDF2-HMAC-SHA256. Access JWTs expire after 15 minutes; refresh tokens are random, stored only as SHA-256 hashes, and rotated on use. Registration/login/refresh have an in-process per-IP limiter; multi-instance deployments must also enforce a shared edge rate limit.

---

## Implemented API

- `POST /api/v1/auth/register`
- `POST /api/v1/auth/login`
- `POST /api/v1/auth/refresh`
- `POST /api/v1/auth/logout`
- `GET /api/v1/users/me`
- `PUT /api/v1/users/me`
- `GET /api/v1/devices`
- `DELETE /api/v1/devices/{deviceId}`
- `GET /api/v1/audit?page=0&size=20`
- OpenAPI JSON: `/v3/api-docs`; Swagger UI: `/swagger-ui/index.html`

See [`docs/api/API_V1.md`](../docs/api/API_V1.md) for request/response and security details.

## Package Structure (`com.personalfinance`)

```text
src/main/java/com/personalfinance/
├── PersonalFinanceApplication.java
├── common/
│   ├── config/        # Stateless JWT security, OpenAPI, and typed security settings
│   ├── exception/     # Consistent API errors and domain exceptions
│   ├── response/      # Standardized ApiResponse & ApiErrorResponse envelopes
│   └── security/      # Auth filters, current user context, and security handlers
└── features/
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
| `JWT_SECRET_BASE64` | Base64-encoded HMAC secret with at least 256 bits of entropy |
| `ATTACHMENT_STORAGE_DIRECTORY` | Reserved attachment storage root; no attachment API is currently exposed |
| `PORT` | Optional HTTP server port (defaults to `8080`) |

---

## Build & Test Commands

```powershell
cd backend
mvn clean compile
mvn test
```
