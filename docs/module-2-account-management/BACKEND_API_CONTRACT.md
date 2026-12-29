# Module 2 — Account Management Backend API Contract

| Metadata | Details |
|---|---|
| **Module** | Module 2 — Account Management (Backend Owner) |
| **Base Path** | `/api/v1/accounts` |
| **Authentication** | `Authorization: Bearer <accessToken>` required on every endpoint (`401 UNAUTHENTICATED` when absent or invalid) |
| **Persistence** | PostgreSQL (`accounts`, `account_adjustments`, `audit_logs`, `idempotency_receipts`, `sync_change_log`, `owner_sync_cursors`) |
| **Sync Compatibility** | Active (`entityType = "account"`, `payloadVersion = 1` via `/api/v1/sync/{push,pull,status,acknowledge}`) |

This document defines the implemented backend contract for Antigravity (Flutter/SQLite frontend owner) and cross-device synchronization.

---

## 1. Security, Identity & Envelope Conventions

### Standard Response Envelopes
- **Success**:
  ```json
  {
    "timestamp": "2026-12-24T12:00:00Z",
    "success": true,
    "message": "Account created",
    "data": {}
  }
  ```
- **Error**:
  ```json
  {
    "timestamp": "2026-12-24T12:00:00Z",
    "status": 409,
    "code": "CONFLICT",
    "message": "Human-readable non-sensitive error message",
    "path": "/api/v1/accounts/acc-123"
  }
  ```

### Ownership & Identity Rules
- Authenticated ownership is always resolved server-side from the validated JWT principal (`CurrentUserContext.requireCurrentPrincipalName()`).
- Clients **must never** send a local SQLite user ID (for example `usr_demo_primary`) as remote authorization; request bodies do not accept an `ownerId`.
- Accessing, modifying, adjusting, reconciling, or deleting an account that does not exist, is soft-deleted (`deleted_at IS NOT NULL`), or belongs to another user consistently returns **`404 NOT_FOUND`**.

### Error Status Codes
| HTTP Status | `code` | Meaning |
|---|---|---|
| `400` | `VALIDATION_ERROR` / `INVALID_JSON` | Bean validation failure, blank/oversized fields, malformed JSON, negative `creditLimitMinor`, non-uppercase currency format |
| `401` | `UNAUTHENTICATED` | Missing, malformed, or expired Bearer JWT |
| `404` | `NOT_FOUND` | Account not found or outside caller's ownership scope |
| `409` | `CONFLICT` / `IDEMPOTENCY_KEY_REUSE` / `CONSTRAINT_VIOLATION` | Account deletion blocked by active financial history, inactive account adjustment, idempotency key reused with a different payload, or duplicate account ID |
| `422` | `INVALID_OPERATION` | Unsupported account type, unknown ISO 4217 currency code, negative/out-of-range interest rate, invalid filter/pagination parameter, or zero-delta adjustment |

---

## 2. Canonical Data Semantics

### Account Types (`type`)
Inputs are trimmed, matched case-insensitively across canonical names and supported SQLite/legacy aliases, and stored as their canonical `displayName`:

| `code` | Canonical `displayName` | Category | Liability | Accepted Aliases (case-insensitive) |
|---|---|---|---|---|
| `bank_account` | `Bank Account` | `bank` | `false` | `bank`, `bank_account`, `bank account`, `checking`, `checking_account`, `checking account` |
| `savings_account` | `Savings Account` | `bank` | `false` | `savings`, `savings_account`, `savings account` |
| `current_account` | `Current Account` | `bank` | `false` | `current`, `current_account`, `current account` |
| `salary_account` | `Salary Account` | `bank` | `false` | `salary`, `salary_account`, `salary account` |
| `cash` | `Cash` | `cash` | `false` | `cash`, `cash_wallet`, `cash wallet`, `petty_cash`, `petty cash` |
| `credit_card` | `Credit Card` | `credit` | `true` | `credit_card`, `credit card` |
| `debit_card` | `Debit Card` | `bank` | `false` | `debit_card`, `debit card` |
| `upi_digital_wallet` | `UPI / Digital Wallet` | `wallet` | `false` | `wallet`, `digital_wallet`, `digital wallet`, `upi`, `upi_digital_wallet`, `upi / digital wallet`, `upi/digital wallet`, `e_wallet`, `e-wallet` |
| `fixed_deposit` | `Fixed Deposit` | `investment` | `false` | `fixed_deposit`, `fixed deposit`, `fd` |
| `recurring_deposit` | `Recurring Deposit` | `investment` | `false` | `recurring_deposit`, `recurring deposit`, `rd` |
| `investment_account` | `Investment Account` | `investment` | `false` | `investment`, `investment_account`, `investment account`, `brokerage` |
| `loan_account` | `Loan Account` | `loan` | `true` | `loan`, `loan_account`, `loan account` |
| `money_lent` | `Money Lent` | `loan` | `false` | `money_lent`, `money lent`, `lent` |
| `money_borrowed` | `Money Borrowed` | `loan` | `true` | `money_borrowed`, `money borrowed`, `borrowed` |
| `other` | `Other` | `other` | `false` | `other` |

Unrecognized types are rejected with `422 INVALID_OPERATION`.

### Account Status (`status`)
Allowed enum values:
- `active`: Full operational use (transactions, transfers, adjustments permitted). Default on create.
- `frozen`: Temporarily locked; metadata updates allowed, new transactions and balance adjustments rejected (`409 CONFLICT`).
- `closed`: Archived/closed; preserves all historical transactions, budgets, loans, goals, investments, and adjustments while blocking new transactions and balance adjustments (`409 CONFLICT`).

### Currency & Precision
- `currencyCode`: Immutable 3-letter uppercase ISO 4217 code (`^[A-Z]{3}$`, `XXX` disallowed), validated against `java.util.Currency`. Stored as `CHAR(3)`.
- All monetary amounts (`openingBalanceMinor`, `currentBalanceMinor`, `creditLimitMinor`, and adjustment fields) use **signed 64-bit integer minor units (`BIGINT` / `long`)**.
- Frontend must convert SQLite `REAL` amounts using the currency's minor-unit exponent (`0` for `JPY`/`KRW`/`VND`, `3` for `BHD`/`JOD`/`KWD`/`OMR`/`TND`, `2` otherwise) with deterministic rounding before calling REST or Sync APIs.
- `interestRate`: `BigDecimal` constrained to `NUMERIC(9,6)` non-negative (`>= 0`, max 3 integer digits and 6 fractional digits).

### Balance Integrity Rules
1. On creation, `currentBalanceMinor` is always initialized equal to `openingBalanceMinor` (or `0` when `openingBalanceMinor` is omitted).
2. **`openingBalanceMinor`, `currentBalanceMinor`, and `currencyCode` cannot be mutated via `PUT` or `PATCH`.**
3. All balance changes after creation happen exclusively through atomic ledger transactions (`POST /api/v1/transactions`, `/api/v1/sync/push`) or audited balance adjustments (`POST /api/v1/accounts/{id}/adjustments`).
4. Invariant: `currentBalanceMinor == openingBalanceMinor + SUM(completed ledger deltas for account)`.

---

## 3. Endpoints

### `GET /api/v1/accounts/types`
Lists the 15 supported canonical account types, categories, liability flags, and accepted aliases.
- **Response (`200 OK`)**: `ApiResponse<List<AccountTypeInfo>>`

---

### `POST /api/v1/accounts`
Creates a new account for the authenticated owner.
- **Headers**:
  - `Authorization: Bearer <token>` (required)
  - `Idempotency-Key: <1..128 chars>` (optional, scoped to `(owner_id, "account_create", key)`)
- **Request JSON**:
  ```json
  {
    "name": "HDFC Savings",
    "type": "Savings Account",
    "institution": "HDFC Bank",
    "maskedReference": "XXXX-4821",
    "openingBalanceMinor": 250000,
    "currencyCode": "INR",
    "status": "active",
    "creditLimitMinor": 0,
    "interestRate": 3.500000,
    "openedAt": "2026-01-15",
    "notes": "Primary salary savings"
  }
  ```
- **Required fields**: `name`, `type`, `currencyCode`.
- **Response (`201 Created`)**:
  ```json
  {
    "timestamp": "2026-12-24T12:00:00Z",
    "success": true,
    "message": "Account created",
    "data": {
      "id": "b6d8a6dc-40d4-43c1-98a4-456d497f1011",
      "name": "HDFC Savings",
      "type": "Savings Account",
      "institution": "HDFC Bank",
      "maskedReference": "XXXX-4821",
      "openingBalanceMinor": 250000,
      "currentBalanceMinor": 250000,
      "currencyCode": "INR",
      "status": "active",
      "creditLimitMinor": 0,
      "interestRate": 3.500000,
      "openedAt": "2026-01-15",
      "notes": "Primary salary savings",
      "createdAt": "2026-12-24T12:00:00Z",
      "updatedAt": "2026-12-24T12:00:00Z"
    }
  }
  ```
- **Idempotency**: Retrying with the same `Idempotency-Key` and identical payload returns the stored `201` response once; reusing the key with a different payload returns `409 IDEMPOTENCY_KEY_REUSE`.

---

### `GET /api/v1/accounts`
Lists non-deleted accounts owned by the authenticated user.
- **Query parameters** (all optional):
  - `status`: `active` | `frozen` | `closed`
  - `type`: canonical name or accepted alias
  - `currencyCode`: 3-letter ISO 4217 code
  - `search`: case-insensitive substring match against `name` or `institution`
- **Response (`200 OK`)**: `ApiResponse<List<AccountResponse>>` ordered newest-first.

---

### `GET /api/v1/accounts/paged`
Returns a paginated page of non-deleted accounts owned by the authenticated user.
- **Query parameters**:
  - `page` (default `0`, `>= 0`)
  - `size` (default `20`, `1..100`)
  - `status`, `type`, `currencyCode`, `search` (optional filters)
- **Response (`200 OK`)**:
  ```json
  {
    "timestamp": "2026-12-24T12:00:00Z",
    "success": true,
    "message": "Accounts page loaded",
    "data": {
      "items": [],
      "page": 0,
      "size": 20,
      "totalElements": 0,
      "totalPages": 0,
      "hasNext": false
    }
  }
  ```

---

### `GET /api/v1/accounts/{id}`
Retrieves a single active/non-deleted owned account.
- **Response (`200 OK`)**: `ApiResponse<AccountResponse>` (`404 NOT_FOUND` if missing, soft-deleted, or owned by another user).

---

### `PUT /api/v1/accounts/{id}`
Updates account metadata with full replacement semantics for metadata fields (`name` and `type` required). Keeps `openingBalanceMinor`, `currentBalanceMinor`, and `currencyCode` immutable.
- **Request JSON**:
  ```json
  {
    "name": "HDFC Primary",
    "type": "Bank Account",
    "institution": "HDFC Bank",
    "maskedReference": "XXXX-4821",
    "status": "active",
    "creditLimitMinor": 0,
    "interestRate": 0.125000,
    "openedAt": "2026-01-15",
    "notes": "Updated note"
  }
  ```
- **Response (`200 OK`)**: `ApiResponse<AccountResponse>`

---

### `PATCH /api/v1/accounts/{id}`
Partially updates account metadata. Any `null` or omitted field retains its existing persisted value. Balance and currency fields are never modified even if supplied in JSON.
- **Request JSON** (all fields optional):
  ```json
  {
    "name": "Operating Bank",
    "institution": "Global Bank"
  }
  ```
- **Response (`200 OK`)**: `ApiResponse<AccountResponse>`

---

### `PATCH /api/v1/accounts/{id}/status`
Archives (`closed`), freezes (`frozen`), or reactivates (`active`) an owned account without touching historical records.
- **Request JSON**:
  ```json
  {
    "status": "closed"
  }
  ```
- **Response (`200 OK`)**: `ApiResponse<AccountResponse>`

---

### `DELETE /api/v1/accounts/{id}`
Safely soft-deletes an owned account **only when no active financial references exist**.
- **Reference Guard**: Checks active records across `transactions` (source or destination), `recurring_transactions`, `budgets`, `loans`, `loan_repayments`, `payment_records`, `financial_goals`, `investments`, `attachments`, and `account_adjustments`.
- If any active reference exists: returns **`409 CONFLICT`** directing callers to archive/close the account (`PATCH /api/v1/accounts/{id}/status` with `{"status":"closed"}`) instead of deleting financial history.
- If unreferenced: sets `deleted_at`, records audit log, and publishes a sync `tombstone`.
- **Response (`200 OK`)**: `ApiResponse<Void>` (`"Account deleted"`).

---

### `POST /api/v1/accounts/{id}/adjustments`
Reconciles an `active` account to `targetBalanceMinor` atomically in a single PostgreSQL transaction:
1. Locks the owned account (`FOR UPDATE`). Rejects non-`active` accounts (`409`) and zero-delta adjustments (`422`).
2. Computes `deltaMinor = targetBalanceMinor - currentBalanceMinor`.
3. Creates a completed ledger transaction via `TransactionService.createWithId` (`type = "adjustment"` when `deltaMinor > 0`, `"reversal"` when `deltaMinor < 0`, `paymentMethod = "adjustment"`, `referenceNumber = "acc-adj:<adjustmentId>"`), which atomically updates `accounts.current_balance_minor` and records the transaction sync change.
4. Persists an immutable `account_adjustments` audit row referencing that transaction (`new_balance_minor = previous_balance_minor + adjustment_delta_minor`).
5. Publishes the updated `account` snapshot to `sync_change_log`.
- **Headers**: Optional `Idempotency-Key` (scoped to `account_adjustment_create:{id}`).
- **Request JSON**:
  ```json
  {
    "targetBalanceMinor": 12000,
    "reason": "Bank statement reconciliation",
    "occurredAtUtc": "2026-12-20T12:00:00Z",
    "localDate": "2026-12-20",
    "timezoneId": "UTC",
    "adjustmentType": "increase"
  }
  ```
  `occurredAtUtc`, `localDate`, `timezoneId` (default `"UTC"`), and `adjustmentType` (`increase` | `decrease` | `correction`, auto-inferred from delta sign when omitted) are optional.
- **Response (`201 Created`)**: `ApiResponse<AccountAdjustmentResponse>`.

---

### `GET /api/v1/accounts/{id}/adjustments`
Lists balance adjustment history rows for an owned account, newest-first.
- **Response (`200 OK`)**: `ApiResponse<List<AccountAdjustmentResponse>>`

---

### `GET /api/v1/accounts/{id}/reconciliation`
Computes live ledger reconciliation for an owned account without modifying balances.
- **Response (`200 OK`)**:
  ```json
  {
    "timestamp": "2026-12-24T12:00:00Z",
    "success": true,
    "message": "Account reconciliation loaded",
    "data": {
      "accountId": "b6d8a6dc-40d4-43c1-98a4-456d497f1011",
      "currencyCode": "USD",
      "openingBalanceMinor": 10000,
      "storedCurrentBalanceMinor": 9000,
      "ledgerDeltaMinor": -1000,
      "expectedCurrentBalanceMinor": 9000,
      "discrepancyMinor": 0,
      "reconciled": true,
      "activeTransactionCount": 3,
      "adjustmentCount": 2
    }
  }
  ```

---

## 4. Synchronization Compatibility

- **Push (`/api/v1/sync/push`)**:
  - Supports `entityType = "account"`, `payloadVersion = 1`, `operation = "create" | "update" | "delete"`.
  - Requires active registered `X-Device-Id`.
  - `create` accepts client-generated UUID (`entityId`) and enforces `baseRevision = 0`; existing account returns `conflict` with `currentRevision`.
  - `update` and `delete` enforce optimistic concurrency against `accounts.server_revision`; stale revisions return `conflict` without overwriting newer server state.
  - Note: For `update` via sync, omitted `status`, `creditLimitMinor`, or `interestRate` safely preserve their existing persisted values on the server rather than failing validation or resetting to zero.
- **Pull (`/api/v1/sync/pull`)**:
  - All REST mutations (`POST`, `PUT`, `PATCH`, `PATCH /status`, `DELETE`, and `POST /adjustments`) emit `sync_change_log` entries (`upsert` with `AccountResponse` payload or `tombstone`) in the same PostgreSQL transaction and increment `owner_sync_cursors.latest_revision`.
- **Frontend Integration Guidance for Antigravity**:
  - Keep local SQLite as primary store offline; map the remote account ID via `sync_account_links` / `sync_state` (`entity_type = 'account'`).
  - When a local user chooses "Delete Account" for an account synced to the backend, prefer archiving (`PATCH /status` -> `closed`) when active transaction history must be retained, or delete/reverse dependent records first because the backend rejects `DELETE /accounts/{id}` (`409 CONFLICT`) whenever active references exist.
  - For balance adjustments synced cleanly across devices, prefer posting adjustment/reversal transactions with `currentBalanceMinor` updated deterministically through the ledger rather than mutating account balances in place.
