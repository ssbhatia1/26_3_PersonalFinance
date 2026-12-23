# Personal Finance API v1

This document describes routes currently implemented in the backend. See the [sync API contract](SYNC_API_CONTRACT.md) for synchronization behavior.

## Common conventions

- Base path: `/api/v1`
- JSON success envelope: `{"timestamp":"...","success":true,"message":"...","data":...}`
- JSON error envelope: `{"timestamp":"...","status":400,"code":"...","message":"...","path":"..."}`
- Protected routes require `Authorization: Bearer <accessToken>`.
- Authentication endpoints are rate-limited per source IP and route, in-process (10 requests per 5-minute window).
- An `X-Correlation-Id` response header is generated for request tracing.
- OpenAPI: `/v3/api-docs`; Swagger UI: `/swagger-ui/index.html`.

## Authentication

### `POST /api/v1/auth/register`

Registers a user and their first device, hashes the password using PBKDF2-HMAC-SHA256, and returns access and refresh tokens. Returns `201`; duplicate email/device conflicts return `409`.

```json
{
  "email": "person@example.test",
  "password": "minimum-12-characters",
  "fullName": "Example Person",
  "device": {
    "deviceId": "stable-client-device-id",
    "platform": "android",
    "displayName": "Personal phone"
  }
}
```

### `POST /api/v1/auth/login`

Authenticates email/password and registers or refreshes the supplied active device's last-seen time. Invalid credentials return `401` without disclosing whether the email exists.

### `POST /api/v1/auth/refresh`

Accepts `{"refreshToken":"..."}`. A successful response rotates the token. Reuse of a previously rotated token revokes active tokens in that token family and returns `401` (`REFRESH_TOKEN_REUSE`).

### `POST /api/v1/auth/logout`

Requires a valid access token. Accepts `{"refreshToken":"..."}` and revokes that owner's active refresh token.

### Authentication response

```json
{
  "accessToken": "<signed JWT>",
  "refreshToken": "<opaque random token>",
  "tokenType": "Bearer",
  "accessTokenExpiresAt": "2026-12-09T12:00:00Z",
  "user": {"id": "<user id>", "email": "person@example.test", "fullName": "Example Person"}
}
```

The access token is an HS256 JWT with a 15-minute default lifetime. Configure `JWT_SECRET_BASE64` with at least 32 random bytes encoded as Base64; the service fails startup if it is absent or invalid. Refresh-token hashes and user credentials are never included in API responses.

## User profile

### `GET /api/v1/users/me`

Returns the current user's ID, email, display name, and creation time.

### `PUT /api/v1/users/me`

Updates the current user's display name. Request: `{"fullName":"Updated Name"}`.

## Devices

### `GET /api/v1/devices`

Lists only devices owned by the authenticated user. Revoked-device state is included.

### `DELETE /api/v1/devices/{deviceId}`

Revokes an owned device and its active refresh tokens. A device belonging to another user is returned as `404`.

## Financial record creation

`POST /api/v1/accounts`, `POST /api/v1/categories`, and `POST /api/v1/transactions` accept an optional `Idempotency-Key` header (1–128 nonblank characters). A key is scoped to the authenticated owner and endpoint operation. The first successful request returns `201` and stores its response; a retry with the same key and equivalent request returns the original `201` response without creating another record or sync change. Reusing the key with a different request returns `409` with code `IDEMPOTENCY_KEY_REUSE`. Requests without the header retain the normal create behavior. The receipt, entity, sync change, and cursor update share the database transaction.

Validation failures do not create receipts. Receipt retention currently has no automatic expiry.

## Audit trail

### `GET /api/v1/audit?page=0&size=20`

Returns the caller's audit events newest-first. Page is zero-based and size is limited to 100. Event payload snapshots are not returned.

## Error status codes

`400` malformed request or request-parameter validation failure, `401` missing/invalid credentials, `404` resource not found within the caller's ownership scope, `409` duplicate/conflicting state, `422` a syntactically valid request that violates a domain or report-query rule, `429` authentication rate limit, `500` unexpected server failure. Internal exception details are logged server-side and are not returned.

## Not yet implemented

Transfers, budgets, recurring transactions, loans/repayments, goals, investments, attachment upload/storage, and synchronization endpoints are outside this document's implemented route set. Their schemas exist in Flyway; each API needs verified service invariants, owner scoping, and PostgreSQL integration coverage before use.
