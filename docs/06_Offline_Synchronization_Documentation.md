# 06 - Offline Synchronization Documentation

| Metadata | Details |
|---|---|
| **Document ID** | SYNC-006 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Version** | 1.0 |
| **Document Status** | Complete (Static Inspection + Target Sync Architecture) |
| **Review Status** | Pending Stakeholder Review |
| **Current Sync Engine Status** | `NOT IMPLEMENTED` (Required integration deliverable) |
| **Offline-First Local Persistence** | `IMPLEMENTED` (SQLite) |

---

## 1. Current Offline Architecture & Local Persistence Behavior (`IMPLEMENTED`)

Today, `personal_finance` operates strictly as a **single-device, offline-only SQLite application**:

- **Operational Store**: All reads and writes execute synchronously against local SQLite (`personal_finance_app.db`) via `AppDatabase` and the 11 domain repositories.
- **No Network Dependency**: Core workflows (accounts, transactions, transfers, budgets, recurring rules, loans, goals, investments, reports, exports) do not require internet access and make zero network calls.
- **Desktop Portable Mode**: On desktop platforms, `AppDatabase._getDatabasePath()` supports storing the database alongside the executable (`.portable` / `data/` folder) or in `getApplicationDocumentsDirectory()`.
- **Current Manual Portability**: Users can only move data between devices manually using `.json` backup export/import (`SettingsRepository.exportFullBackupJson` / `importBackupJson`) or `.csv` export/import.

---

## 2. Current Synchronization Implementation Status

| Synchronization Component | Current Repository Evidence | Status |
|---|---|---|
| Local SQLite operational persistence | `AppDatabase`, `DatabaseTables`, repositories | `IMPLEMENTED` |
| Manual JSON backup export/import | `SettingsRepository`, `SettingsScreen`, `AuthScreen` | `IMPLEMENTED` |
| SQLite v10 `devices`, `sync_outbox`, and `sync_state` tables; v11 adds account-link metadata and outbox base revisions | `DatabaseMigrations.applyV10` / `applyV11`; migration and repository tests pass | `PARTIAL` (account/transaction writes enqueue atomically after explicit linking; initial-link backfill and network sync are not connected) |
| Outbox insertion in financial repository mutation transactions | No feature repository currently writes `sync_outbox` | `NOT IMPLEMENTED` |
| Local/server revision tracking | `sync_state` table exists; no sync coordinator updates it | `IMPLEMENTED` (schema only) |
| `SyncCoordinator` & connectivity monitor | Not present in `lib/` | `NOT IMPLEMENTED` |
| Device registration & cursor checkpoints | Not present in `lib/` | `NOT IMPLEMENTED` |
| PostgreSQL sync schema and receipts/change-log tables | Flyway V1/V2 migrations | `IMPLEMENTED` (schema only) |
| Remote sync handlers (`/sync/push`, `/sync/pull`) | No controller/service in backend synchronization module | `NOT IMPLEMENTED` |

> [!NOTE]
> The Dashboard refresh tooltip (`"Synchronize Data"` in `dashboard_screen.dart` L157) and `features.md` references to `"Riverpod multi-provider synchronization"` refer solely to **reloading in-memory Riverpod providers from local SQLite**, not network synchronization.

---

## 3. Required Multi-Device Synchronization Architecture (Not Yet Implemented)

To deliver same-user multi-device synchronization while preserving 100% offline capability:

```mermaid
sequenceDiagram
    participant UI as Flutter UI
    participant Repo as Repository
    participant DB as Local SQLite + sync_outbox
    participant Coord as Sync Coordinator (Required)
    participant API as Backend Sync API (Required)

    UI->>Repo: Create / Update / Soft-Delete Financial Entity
    Repo->>DB: BEGIN TRANSACTION
    Repo->>DB: Mutate entity + Insert sync_outbox row (operation_id UUID)
    Repo->>DB: COMMIT (Local UI updates immediately)

    Note over Coord,API: Asynchronous when network connectivity is available and the user is authenticated
    Coord->>DB: Fetch pending sync_outbox rows
    Coord->>API: POST /api/v1/sync/push (deviceId, operations[])
    API->>API: Verify JWT + Owner + Idempotency (operation_id) + Base Revision
    API-->>Coord: Operation ACKs (new server_revision) or Conflict Status
    Coord->>DB: Mark synced / update local server_revision
    Coord->>API: GET /api/v1/sync/pull?cursor=last_cursor
    API-->>Coord: Remote changes[] + nextCursor
    Coord->>DB: Apply non-conflicting remote changes + update cursor
```

### Design Requirements for Connected Sync

1. **Offline Availability**: Users must be able to continue using the app purely locally while offline or when backend service is unavailable.
2. **SQLite First**: Every user action must persist locally first and never block on network availability.
3. **UUID Primary Keys**: Most local entities already use UUID v4 (`uuid` package), which supports collision-free client-side ID generation across devices.
4. **Explicit Identity Link**: Local SQLite authentication and backend authentication are separate. A user must explicitly sign into and link a backend account to a local profile; do not auto-link by email or send the local password to the backend.
5. **Owner Mapping**: Keep local `owner_id` values for SQLite partitioning and use the authenticated backend identity as the server owner. Store the mapping explicitly and never trust a client-supplied remote owner ID to authorize server writes.
6. **Token Handling**: Keep access/refresh tokens in platform secure storage. Do not place tokens in SQLite sync payloads, outbox records, exports, or logs.

---

## 4. Transactional Outbox & Duplicate Prevention (Required)

To guarantee offline changes are never lost and never duplicated upon retry:

- **Transactional Outbox (`sync_outbox`)**: Every mutating repository method must insert an outbox entry (`id`, `entity_type`, `entity_id`, `operation`, `base_revision`, `payload`, `created_at`, `retry_count`, `status`, `last_error`) inside the **same `db.transaction`** as the financial record mutation.
- **Idempotency Keys**: Each outbox entry carries a unique UUID `operation_id`. The backend must store processed `(user_id, operation_id)` keys so retried `POST /sync/push` requests return the original result without re-applying account balance changes.
- **Tombstone Deletions**: Hard SQL `DELETE` statements (such as `cleanUntokenizedData` or `deleteGoal` / `deleteCategory` / `deleteLoan`) must be converted to soft deletes (`is_deleted = 1`, `deleted_at` timestamp) so deletions propagate to other devices instead of being resurrected by stale devices.

---

## 5. Conflict Resolution Strategy (Required)

Blind "last-write-wins" is unsafe for financial ledgers where balances and transactions interact.

| Entity / Scenario | Recommended Resolution Strategy |
|---|---|
| **Appended Transactions** | Immutable ledger entries identified by UUID generally merge cleanly without conflict unless edited offline on two devices simultaneously. |
| **Concurrent Edit to Same Transaction / Account** | Optimistic concurrency using `server_revision`. When `base_revision != current_server_revision`, reject the stale push (`HTTP 409`), pull the latest server version, and surface a conflict resolution prompt or compensating adjustment. |
| **Account Balances** | Do not sync raw overwritten `current_balance` blindly; derive or reconcile balances consistently against canonical minor-unit transactions and explicit `account_adjustments`. |
| **Loans & Repayments** | Sync immutable `loan_repayments` records rather than overwriting `outstanding_balance` independently on two devices. |

---

## 6. Retry, Failure Handling & Connectivity Restoration (Required)

1. **Connectivity Restoration Workflow**:
   - Connectivity listener triggers `SyncCoordinator.syncNow()` when network returns (or on app resume / manual sync).
   - **Push Phase**: Drain `sync_outbox` in chronological order in bounded batches.
   - **Pull Phase**: Fetch server revisions since `last_sync_cursor` until `hasMore == false`.
   - **UI Refresh**: Invalidate Riverpod providers only after local SQLite transaction commits.
2. **Retry Policy**:
   - **Transient failures** (timeouts, `5xx`, offline): Exponential backoff with jitter; increment `retry_count`; keep status `pending`.
   - **Permanent/validation failures** (`400`, `422`) or **conflicts** (`409`): Mark status `failed` or `conflict`, record `last_error`, halt head-of-line mutation for that entity, and notify user without blocking unrelated entities.
   - **Auth failures** (`401`): Refresh access token; if refresh fails, pause sync and prompt re-authentication without deleting local offline data.

---

## 7. Pre-Sync Data Integrity & Security Prerequisites

Before implementing online synchronization, the current codebase requires resolving the following blocking gaps (see [03_Database_Documentation_ER_Diagram.md](03_Database_Documentation_ER_Diagram.md) and [07_Security_RBAC_Documentation.md](07_Security_RBAC_Documentation.md)):

1. **Canonical Money Precision (`AUD-03`, `AUD-16`)**: Convert `REAL` (`double`) amounts to integer minor units or fixed-precision decimals.
2. **Universal User Ownership (`AUD-02`, `AUD-15`)**: Add `user_id` to `transactions`, `budgets`, `categories` (custom), `financial_goals`, `investments`, `loans`, `loan_repayments`, `recurring_transactions`, `payment_records`, `account_adjustments`, and `attachments`.
3. **Attachment Portability (`AUD-18`)**: Replace local-only `file_path` reliance with SHA-256 content addressing + private authenticated object storage upload/download URLs.
4. **Stop Destructive Startup Cleanup (`AUD-01`, `AUD-13`)**: Remove `cleanUntokenizedData()` from `onOpen` so offline/migrated records are never unexpectedly purged.

---

## 8. Related Documents

- [01 - System Architecture Document](01_System_Architecture_Document.md)
- [03 - Database Documentation & ER Diagram](03_Database_Documentation_ER_Diagram.md)
- [04 - API Documentation](04_API_Documentation_OpenAPI.md)
- [07 - Security & RBAC Documentation](07_Security_RBAC_Documentation.md)
- Reference: [02_Requirements_and_Gap_Analysis.md](02_Requirements_and_Gap_Analysis.md), [03_System_Architecture.md](03_System_Architecture.md)
