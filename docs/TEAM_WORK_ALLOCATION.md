# Three-Member Parallel Work Allocation

| Metadata | Details |
|---|---|
| **Project** | Personal Finance Management System |
| **Team size** | 3 members |
| **Work model** | Parallel feature development with contract-first integration |
| **Data architecture** | SQLite is the local operational store; PostgreSQL sync is required for the connected mode and accessed only through backend APIs |

## 1. Goal and Current State

The team must deliver a working Flutter + SQLite client and a working Spring Boot + PostgreSQL backend connected by local-first synchronization. SQLite remains the source of immediate local writes and must work offline. When connectivity is available, queued changes must synchronize with PostgreSQL through the backend API; the Flutter app must never connect directly to PostgreSQL. A local-only user workflow remains available if the backend is unreachable.

The repository already has SQLite v11 `devices`, `sync_outbox`, `sync_state`, and `sync_account_links` tables, PostgreSQL financial/sync schemas, and backend authentication, profile, device-management, and audit APIs. Account and transaction repositories now enqueue owner-linked snapshots atomically with local writes, but category and other feature mutations, initial-link backfill, the Flutter sync coordinator/client, and backend financial/sync handlers remain unimplemented. The two databases are not yet working together end-to-end. See [API v1](api/API_V1.md) and [Offline Synchronization](06_Offline_Synchronization_Documentation.md) for current status and design constraints.

## 2. Ownership and Workstreams

| Member | Primary ownership | Suggested scope and deliverables |
|---|---|---|
| **1 — Flutter local core and ledger** | `frontend/lib/core/`, `frontend/lib/shared/`, sync client infrastructure, plus `features/authentication/`, `features/profile/`, `features/accounts/`, `features/transactions/`, `features/categories/`, and `features/attachments/` | Own SQLite schema/migrations, a shared transactional outbox API, sync state, authenticated HTTP client/coordinator, retry behavior, local-first persistence, and core repository/provider wiring. Keep local workflows functional offline; sync on connectivity and app resume. |
| **2 — Flutter finance features** | `frontend/lib/features/budgets/`, `dashboard/`, `reports/`, `loans/`, `recurring_transactions/`, `financial_goals/`, `investments/`, `backup_restore/`, and `settings/` | Own feature UI/state/business logic. For every owned data mutation, use Member 1's shared repository/outbox contract so the local write and sync operation commit atomically. Do not edit shared schema/core files without coordinating with Member 1. |
| **3 — Backend and PostgreSQL** | `backend/` and backend API contract documentation | Own Spring Boot APIs, PostgreSQL entities/repositories/migrations, backend validation and security, and backend tests. Preserve existing auth/profile/device/audit APIs. Implement financial sync push/pull handlers with owner isolation, idempotency, revisions, and PostgreSQL integration tests. |

### Shared ownership boundaries

- Member 1 is the final reviewer for SQLite schema, sync outbox contract, and local database migration changes.
- Member 2 owns its feature modules, but requests shared database/outbox changes from Member 1 through a small proposal or PR; feature writes must call the shared outbox API in the same SQLite transaction.
- Member 3 owns PostgreSQL schema and server-side API behavior. Keep the two schemas aligned by explicit field mappings; they do not have to be identical.
- No member should modify another member's owned area without coordinating first. Changes to shared contracts require review from both affected owners.

## 3. Start in Parallel

Agree on these interfaces early, then let all three workstreams proceed independently. End-to-end SQLite-to-PostgreSQL sync is a release requirement, not a future-only proposal:

1. **Entity contract:** stable UUID identifiers, required fields, timestamps, deletion representation, and ownership rules for each entity.
2. **Money contract:** agree how amounts and currencies are represented and validated across SQLite, API payloads, and PostgreSQL. Do not assume floating-point values are safe for synchronization.
3. **API contract:** document endpoint paths, request/response shapes, authentication, pagination/batch limits, idempotency, and conflict responses before client integration.
4. **Identity-link contract:** preserve local authentication; require an explicit sign-in/link action to associate a local profile with a backend account. Never auto-link by matching email or send the local password to the backend. Store backend tokens in secure storage and keep local-owner to remote-owner mapping explicit.
5. **Sync contract:** define push/pull order, retry rules, conflict handling, and how remote changes are applied locally. SQLite remains the source for immediate offline writes; backend sync runs for a linked profile when authenticated and reachable.
6. **Test fixtures:** agree on representative accounts, transactions, currencies, and sync cases. Member 2 can use local fixtures; Member 3 can use backend integration fixtures; neither needs to wait for the other implementation.

Use the implemented routes and envelopes in [API v1](api/API_V1.md) as the current backend baseline. Treat financial CRUD and sync routes as unavailable until documented and implemented.

## 4. Integration Milestones

| Milestone | Member 1 | Member 2 | Member 3 | Exit check |
|---|---|---|---|---|
| **A. Contract and setup** | Document local entity/schema needs and migration approach. | Confirm feature requirements and identify shared-data needs. | Confirm PostgreSQL/API mappings and publish proposed contracts. | Shared fields, money rules, ownership, and API boundaries are reviewed. |
| **B. Independent implementation** | Implement outbox repository/client/coordinator against the shared sync contract. | Implement features against SQLite and enqueue mutations through the shared outbox API. | Implement PostgreSQL services/controllers against versioned API contracts. | Each workstream builds and tests against fixtures/contracts without blocking on the others. |
| **C. Contract integration** | Connect push/pull, retries, sync state, and local application of remote changes. | Verify every owned mutation is atomic with outbox insertion and remains correct offline. | Complete and test financial sync endpoints and migrations. | API contract tests and local outbox tests pass; no direct database coupling. |
| **D. End-to-end verification** | Verify offline writes eventually sync and server changes apply safely. | Verify finance workflows before/after sync and handle conflict states. | Verify authorization, idempotency, owner isolation, revisions, and PostgreSQL persistence. | End-to-end SQLite → API → PostgreSQL → API → SQLite tests pass, including retries/conflicts and offline operation. |

## 5. Branches, Reviews, and Communication

- Create short-lived branches from the team's agreed integration branch, one work item per branch (for example `feature/sqlite-outbox`, `feature/budget-reports`, `feature/transaction-sync-api`).
- Keep PRs focused and identify affected owner(s), API/schema changes, and tests run.
- Require review from the owning member for that area. Database migrations and financial transaction behavior should receive an additional cross-review.
- Rebase/merge the integration branch regularly; do not let long-running branches accumulate unrelated changes.
- Hold a brief daily sync to surface contract changes and blockers. Publish decisions in this document or the relevant API/sync document rather than relying on chat alone.
- Never commit database files, credentials, or plaintext financial backups.

## 6. Validation Checklist

Run the relevant checks from each project directory before requesting review:

```powershell
# frontend/
dart analyze --fatal-warnings
flutter test

# backend/
mvn test
```

For integration PRs, additionally verify:

- The Flutter app can create, read, update, and report on financial data while offline.
- With a configured backend and authenticated user, local mutations reach PostgreSQL and remote changes are applied back into SQLite.
- The client communicates with the backend over the documented API only; it has no PostgreSQL connection details.
- Backend records and responses are scoped to the authenticated user.
- Retried sync operations do not duplicate transactions or balance effects.
- Conflicts and network failures do not discard local data.
- SQLite migration and PostgreSQL migration tests cover upgrades from the supported starting schema.

## 7. Related Documentation

- [Git Branching Strategy](GIT_BRANCHING_STRATEGY.md)
- [Frontend Architecture](FRONTEND_ARCHITECTURE.md)
- [Backend Architecture](BACKEND_ARCHITECTURE.md)
- [API v1](api/API_V1.md)
- [Offline Synchronization](06_Offline_Synchronization_Documentation.md)
