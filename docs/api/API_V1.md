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
  "username": "example_person",
  "device": {
    "deviceId": "stable-client-device-id",
    "platform": "android",
    "displayName": "Personal phone"
  }
}
```

`username` is optional for existing registration clients. When omitted, the backend assigns a unique generated username; supplied usernames are case-normalized and must match `[A-Za-z0-9_.-]{3,64}`.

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

Returns the authenticated user's ID, email, username, display name, and creation time. Usernames may be absent for legacy users until updated.

### `PUT /api/v1/users/me`

Partially updates the authenticated user's profile. Supported optional fields are `fullName`, `email`, and `username`; omitted fields are preserved and explicit null/non-string values are rejected. Email is normalized to lowercase. Duplicate normalized email or username values return `409`. Full-name-only requests remain supported.

### `POST /api/v1/users/me/password`

Requires `currentPassword`, `newPassword` (12–128 characters), and `confirmPassword`. The backend verifies the current password, hashes the new password with the configured encoder, then revokes all active refresh tokens for that user. Existing signed access tokens remain valid until their normal expiry (15 minutes by default).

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

## Attachments

All attachment routes require authentication and scope metadata and content to the authenticated owner.

### `POST /api/v1/attachments`

Accepts `multipart/form-data` with a `file` part and exactly one parent parameter: `transactionId` or `accountId`. The parent must be owned by the caller. Uploads are limited to 10 MiB by default and accept PDF, PNG, JPEG, or UTF-8 plain text whose detected content matches its extension and declared media type. Returns `201` with metadata and SHA-256 checksum; binary content is kept in the configured private server filesystem storage directory.

### `GET /api/v1/attachments`

Lists the caller's non-deleted attachment metadata.

### `GET /api/v1/attachments/{id}/content`

Downloads content only when the attachment belongs to the caller. The response includes `Cache-Control: no-store` and `X-Content-Type-Options: nosniff`; content length and SHA-256 are checked against persisted metadata before serving.

### `DELETE /api/v1/attachments/{id}`

Deletes the caller's attachment metadata and stored content. Attachments are not yet included in Flutter remote synchronization or cloud backup, and server-side file encryption is not implemented.

## Error status codes

`400` malformed request or request-parameter validation failure, `401` missing/invalid credentials, `404` resource not found within the caller's ownership scope, `409` duplicate/conflicting state, `422` a syntactically valid request that violates a domain or report-query rule, `429` authentication rate limit, `500` unexpected server failure. Internal exception details are logged server-side and are not returned.

## Not yet implemented

Transfers, budgets, recurring transactions, loans/repayments, goals, investments, and synchronization endpoints are outside this document's implemented route set. Their schemas exist in Flyway; each API needs verified service invariants, owner scoping, and PostgreSQL integration coverage before use.
