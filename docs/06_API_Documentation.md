# 06 - API Documentation

## 1. Purpose

This document defines the proposed REST API contracts for the Personal Finance
application's optional online synchronization capability.

The existing inspected repository does not establish an implemented backend API.
All endpoints in this document are proposed.

## 2. API Design Principles

- REST-based communication.
- JSON request and response bodies.
- HTTPS for all production communication.
- Versioned API routes.
- Token-based authentication.
- Server-side ownership validation.
- Consistent error responses.
- Idempotent synchronization operations.
- Pagination for large datasets.

## 3. Base URL

Proposed production base URL:

    https://api.example.com/api/v1

The actual production hostname must be configured during deployment.

## 4. Authentication APIs

| Method | Endpoint | Purpose |
|---|---|---|
| POST | /auth/register | Register a user |
| POST | /auth/login | Authenticate a user |
| POST | /auth/refresh | Refresh access token |
| POST | /auth/logout | End a session |
| GET | /auth/me | Get authenticated user profile |

### 4.1 Registration

POST /auth/register

Request:

    {
      "name": "Example User",
      "email": "user@example.com",
      "password": "StrongPassword"
    }

Expected response:

    {
      "message": "Registration successful"
    }

Passwords must never be stored in plaintext.

### 4.2 Login

POST /auth/login

Request:

    {
      "email": "user@example.com",
      "password": "StrongPassword"
    }

Expected response:

    {
      "accessToken": "<access-token>",
      "refreshToken": "<refresh-token>",
      "tokenType": "Bearer",
      "expiresIn": 900
    }

Token values above are illustrative placeholders.

## 5. Account APIs

| Method | Endpoint | Purpose |
|---|---|---|
| GET | /accounts | List accounts |
| POST | /accounts | Create account |
| GET | /accounts/{id} | Get account |
| PUT | /accounts/{id} | Update account |
| DELETE | /accounts/{id} | Delete account |

Every account operation must validate ownership.

## 6. Category APIs

| Method | Endpoint | Purpose |
|---|---|---|
| GET | /categories | List categories |
| POST | /categories | Create category |
| PUT | /categories/{id} | Update category |
| DELETE | /categories/{id} | Delete category |

The API should distinguish user-created categories from system categories.

## 7. Transaction APIs

| Method | Endpoint | Purpose |
|---|---|---|
| GET | /transactions | List transactions |
| POST | /transactions | Create transaction |
| GET | /transactions/{id} | Get transaction |
| PUT | /transactions/{id} | Update transaction |
| DELETE | /transactions/{id} | Delete transaction |

### 7.1 Create Transaction

POST /transactions

Request:

    {
      "accountId": "account-uuid",
      "categoryId": "category-uuid",
      "type": "EXPENSE",
      "amountMinor": 12500,
      "currency": "INR",
      "description": "Grocery shopping",
      "transactionDate": "2026-12-08"
    }

The amount representation is proposed as integer minor units.
The final currency and rounding rules must be defined before implementation.

The authenticated user must be derived from the access token, not from
an untrusted owner ID in the request.

### 7.2 Transaction Filters

GET /transactions

Proposed query parameters:

- from
- to
- accountId
- categoryId
- type
- page
- size
- updatedSince

## 8. Budget APIs

| Method | Endpoint | Purpose |
|---|---|---|
| GET | /budgets | List budgets |
| POST | /budgets | Create budget |
| GET | /budgets/{id} | Get budget |
| PUT | /budgets/{id} | Update budget |
| DELETE | /budgets/{id} | Delete budget |

## 9. Recurring Transaction APIs

| Method | Endpoint | Purpose |
|---|---|---|
| GET | /recurring-transactions | List recurring entries |
| POST | /recurring-transactions | Create recurring entry |
| PUT | /recurring-transactions/{id} | Update recurring entry |
| DELETE | /recurring-transactions/{id} | Delete recurring entry |

## 10. Loan APIs

| Method | Endpoint | Purpose |
|---|---|---|
| GET | /loans | List loans |
| POST | /loans | Create loan |
| GET | /loans/{id} | Get loan |
| PUT | /loans/{id} | Update loan |
| DELETE | /loans/{id} | Delete loan |

### Loan Repayment APIs

| Method | Endpoint | Purpose |
|---|---|---|
| GET | /loans/{id}/repayments | List repayments |
| POST | /loans/{id}/repayments | Add repayment |
| DELETE | /loans/{id}/repayments/{repaymentId} | Delete repayment |

## 11. Financial Goal APIs

| Method | Endpoint | Purpose |
|---|---|---|
| GET | /goals | List goals |
| POST | /goals | Create goal |
| GET | /goals/{id} | Get goal |
| PUT | /goals/{id} | Update goal |
| DELETE | /goals/{id} | Delete goal |

## 12. Investment APIs

| Method | Endpoint | Purpose |
|---|---|---|
| GET | /investments | List investments |
| POST | /investments | Create investment |
| GET | /investments/{id} | Get investment |
| PUT | /investments/{id} | Update investment |
| DELETE | /investments/{id} | Delete investment |

## 13. Synchronization APIs

The following endpoints are proposed for multi-device synchronization.

| Method | Endpoint | Purpose |
|---|---|---|
| POST | /sync/push | Upload local changes |
| GET | /sync/pull | Download server changes |
| GET | /sync/status | Retrieve sync status |
| POST | /sync/acknowledge | Acknowledge processed changes |

### 13.1 Push Changes

POST /sync/push

Proposed request:

    {
      "deviceId": "device-uuid",
      "operations": [
        {
          "operationId": "operation-uuid",
          "entityType": "TRANSACTION",
          "entityId": "transaction-uuid",
          "operation": "CREATE",
          "baseRevision": null,
          "payload": {}
        }
      ]
    }

The server should:

1. Authenticate the user.
2. Validate device registration.
3. Validate ownership and relationships.
4. Check operation idempotency.
5. Validate revisions.
6. Apply valid operations.
7. Return operation results.

### 13.2 Pull Changes

GET /sync/pull?cursor={cursor}

Proposed response:

    {
      "changes": [],
      "nextCursor": "next-cursor-value",
      "hasMore": false
    }

The cursor is an opaque synchronization checkpoint.

## 14. Device APIs

| Method | Endpoint | Purpose |
|---|---|---|
| GET | /devices | List registered devices |
| POST | /devices | Register device |
| DELETE | /devices/{id} | Revoke device |

Device registration must be associated with the authenticated user.

## 15. Attachment APIs

| Method | Endpoint | Purpose |
|---|---|---|
| POST | /attachments/upload-url | Request authorized upload |
| GET | /attachments/{id}/download-url | Request authorized download |
| DELETE | /attachments/{id} | Delete attachment |

Private storage and short-lived authorized URLs are recommended.

## 16. Standard Error Response

Proposed response:

    {
      "timestamp": "2026-12-08T10:00:00Z",
      "status": 400,
      "code": "VALIDATION_ERROR",
      "message": "Request validation failed",
      "path": "/api/v1/transactions"
    }

## 17. HTTP Status Codes

| Status | Meaning |
|---|---|
| 200 | Request successful |
| 201 | Resource created |
| 204 | Successful request with no response body |
| 400 | Invalid request |
| 401 | Authentication required |
| 403 | Access forbidden |
| 404 | Resource not found |
| 409 | Conflict or revision mismatch |
| 422 | Validation failure |
| 429 | Rate limit exceeded |
| 500 | Internal server error |

## 18. API Security Requirements

- Require authentication for protected routes.
- Validate access token signature and expiration.
- Enforce user ownership on all financial resources.
- Validate request payloads.
- Apply rate limits to sensitive endpoints.
- Never expose internal database credentials.
- Avoid logging passwords or tokens.
- Use idempotency for synchronization operations.

## 19. API Implementation Sequence

1. Authentication endpoints.
2. Device registration.
3. Account endpoints.
4. Category endpoints.
5. Transaction endpoints.
6. Budget endpoints.
7. Loan and repayment endpoints.
8. Financial goal endpoints.
9. Investment endpoints.
10. Synchronization push and pull.
11. Attachment operations.
12. Integration and authorization tests.

## 20. Important Note

This document is an API design proposal.

Endpoints, payloads, response structures, and status codes must be reviewed
and finalized before backend implementation.
