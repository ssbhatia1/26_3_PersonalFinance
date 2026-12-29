# SQLite-to-PostgreSQL Sync API Contract (Draft)

| Metadata | Details |
|---|---|
| **API base** | `/api/v1` |
| **Scope** | First vertical slice: categories, accounts, and transactions |
| **Status** | First-slice endpoints and PostgreSQL change-capture tests are implemented; full Flutter/PostgreSQL end-to-end verification remains required |
| **Selected behavior** | Local-first writes, explicit backend-account linking, sync when authenticated and online |

This contract builds on the existing SQLite v11 outbox/state and account-link tables, backend authentication APIs, PostgreSQL Flyway schema, and standard response envelopes in [API v1](API_V1.md). It is a proposal for the first working sync slice, not evidence that sync currently works.

## 1. Identity and ownership

- Local authentication remains available offline. A user explicitly signs into or registers a backend account to link it to a local profile.
- Do not auto-link by matching email, and never send the local password to the backend.
- Store backend access/refresh tokens using platform secure storage. Keep the local-profile-to-backend-user mapping locally and explicitly.
- Requests require `Authorization: Bearer <accessToken>`. The backend derives the remote owner from the authenticated principal; request bodies must not select or override `owner_id`.
- `X-Device-Id` identifies the device registered by the existing backend authentication flow. The SQLite outbox's `owner_id` remains the local profile ID and is not sent as the server owner.
- Linking requires explicit user confirmation before existing local financial data is uploaded. Initial upload order is categories, accounts, then transactions.

## 2. Money and entity payloads

- Synced monetary values use integer minor units with an ISO 4217 `currencyCode`, matching the PostgreSQL schema (`BIGINT` minor-unit columns).
- Convert SQLite decimal amounts at the API boundary using the currency's fraction digits. Use deterministic half-up rounding; before upload, show and record every value that changed and require user confirmation. Do not silently discard precision. Existing accounts and records need a reviewed conversion/backfill path.
- Use the existing stable entity IDs. Server uniqueness and parent references must be owner-scoped so separate users can use the same local IDs safely. Review the current PostgreSQL global primary-key constraints before implementing multi-owner sync.
- Preserve existing transaction dates as calendar dates when no timezone was stored; do not invent a UTC instant. A UTC timestamp may be sent only when the local record contains an explicit UTC instant.
- The SQLite outbox stores a versioned local snapshot, not the wire payload: decimal amounts are strings (`openingBalanceDecimal`, `amountDecimal`), and the transaction's calendar date is `localDate`. The sync client converts this snapshot to the wire schema only after the conversion review is confirmed. Delete snapshots contain the entity ID and become server tombstones; deleting a never-synced local row does not enqueue a tombstone.
- Payload version `1` for the first slice:

```json
{
  "category": {
    "id": "category-uuid",
    "name": "Groceries",
    "type": "expense",
    "icon": "shopping_cart",
    "color": "0xFF4CAF50",
    "parentId": null
  },
  "account": {
    "id": "account-uuid",
    "name": "Main account",
    "type": "Bank Account",
    "currencyCode": "INR",
    "openingBalanceMinor": 125000,
    "status": "active"
  },
  "transaction": {
    "id": "transaction-uuid",
    "type": "expense",
    "sourceAccountId": "account-uuid",
    "destinationAccountId": null,
    "categoryId": "category-uuid",
    "amountMinor": 2500,
    "currencyCode": "INR",
    "occurredAtUtc": "2026-12-10T12:00:00Z",
    "localDate": "2026-12-10",
    "timeZoneId": "Asia/Kolkata",
    "description": "Groceries"
  }
}
```

The payload example illustrates field names, not a complete required-field list. Entity validation must follow the matching PostgreSQL table constraints and preserve transaction semantics. Account balances are projections: transaction application must update the server-side balance atomically, rather than trusting a client-supplied current balance.

## 3. Push local changes

`POST /api/v1/sync/push`

Headers:

```text
Authorization: Bearer <accessToken>
X-Device-Id: <registered-device-id>
Content-Type: application/json
```

Request:

```json
{
  "operations": [
    {
      "idempotencyKey": "operation-uuid",
      "entityType": "transaction",
      "entityId": "transaction-uuid",
      "operation": "create",
      "baseRevision": 0,
      "payloadVersion": 1,
      "payload": {
        "id": "transaction-uuid",
        "type": "expense",
        "sourceAccountId": "account-uuid",
        "destinationAccountId": null,
        "categoryId": "category-uuid",
        "amountMinor": 2500,
        "currencyCode": "INR",
        "occurredAtUtc": "2026-12-10T12:00:00Z",
        "localDate": "2026-12-10",
        "timeZoneId": "Asia/Kolkata"
      }
    }
  ]
}
```

Supported `operation` values are `create`, `update`, and `delete`. A delete is a tombstone; it must not physically remove synchronized financial history. `baseRevision` is `0` for a new entity and the last known server revision for an update/delete.

Response `data` contains a result for each submitted operation:

```json
{
  "results": [
    {
      "idempotencyKey": "operation-uuid",
      "status": "applied",
      "serverRevision": 42
    }
  ]
}
```

Per-operation statuses are `applied`, `duplicate`, `conflict`, or `rejected`. The response contains one result for each submitted operation. Each operation is processed in its own database transaction: a rejected operation does not roll back successful neighboring operations. A `rejected` result includes a stable `errorCode` and a non-sensitive `errorMessage`; only `applied` and `duplicate` are acknowledged by the client. Replaying an idempotency key with the same payload returns the original result; reusing it with a different payload returns `409 IDEMPOTENCY_KEY_REUSE`. A stale `baseRevision` returns `conflict` with the current revision; the client then pulls and resolves that entity before retrying. Each operation applies its entity mutation, balance effects, receipt, and change-log entry atomically.

The server locks an existing entity row while checking and advancing its revision. Concurrent creates are additionally protected by the existing database uniqueness constraints. Clients must retain and safely retry operations whose response was lost; the receipt makes an already-persisted operation return `duplicate`.

## 4. Pull remote changes

`GET /api/v1/sync/pull?cursor=0&limit=100`

- Cursor is an owner-scoped monotonic server revision. The initial cursor is `0`.
- `limit` defaults to `100` and is capped at `200`.
- Changes are returned oldest-first. `upsert` includes a versioned payload; `tombstone` includes no payload.
- Account, category, and transaction REST create/update/delete mutations publish the same feed entries as sync push. Each change row, entity revision, owner cursor advance, and entity mutation commit in the same database transaction. Internal transaction creation through the transaction service uses this same capture point.
- The cursor advances only after the client applies a page successfully to SQLite.

Response `data`:

```json
{
  "changes": [
    {
      "serverRevision": 42,
      "entityType": "transaction",
      "entityId": "transaction-uuid",
      "operation": "upsert",
      "payloadVersion": 1,
      "payload": {},
      "occurredAtUtc": "2026-12-10T12:00:00Z"
    }
  ],
  "nextCursor": 42,
  "hasMore": false
}
```

## 5. Required behavior and implementation gates

- Push operations in dependency order and bounded batches; preserve per-entity ordering.
- Return per-operation results so successful operations can be acknowledged independently; each operation's entity, balance, receipt, audit, and change-log effects remain transactionally atomic.
- Verify owner, active device, entity relationships, and currency on every server operation. Never trust a client-supplied owner ID.
- Use `sync_receipts`, `sync_change_log`, and `owner_sync_cursors` for idempotency, ordered pull, and revision allocation.
- Retry transient network/`5xx` failures without losing outbox data. Pause for authentication on `401`. Surface conflicts and permanent validation failures.
- Apply each pull page and its new cursor in one SQLite transaction. Do not enqueue pulled changes as new local mutations.
- First-slice acceptance test: create an account and transaction offline, link the backend account, push once, retry without duplication, pull on a second local database, and verify owner isolation and balances.

## 6. Open implementation review items

1. Implement and verify the ISO 4217 currency fraction-digit source used by conversion.
2. Exact required fields and enum mappings for the three first-slice entity payloads.
3. Migration from global PostgreSQL entity primary keys to the selected owner-scoped composite identity, while preserving existing records.
# Profile update queue boundary

Profile fields use the authenticated `/api/v1/users/me` API and are not part of the financial sync push feed. The Flutter client resolves the local user through `sync_account_links`, verifies the stored backend session owner and returned profile ID, then sends updates. When network/server failures are retryable, only the latest full name, email, and username snapshot is coalesced under a local-owner-specific SQLite settings key and retried before the next normal sync run. Authentication failures and conflicts remain recoverable locally and are not silently applied to another identity. Password changes are online-only and never enter any retry queue.
