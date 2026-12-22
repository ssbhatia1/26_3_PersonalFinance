# Feature Boundaries

**Status:** Proposed ownership map. Existing files are not moved by this document.

## 1. Frontend Feature Ownership

| Feature | Owns | Public workflows/data | Avoid |
|---|---|---|---|
| `authentication` | Local identity, credential verification, session lifecycle, password recovery policy | Sign in/out, register, restore session, current user | Financial record ownership rules duplicated in UI |
| `profile` | User-editable profile presentation/workflow | Update profile | Owning credential/session persistence |
| `accounts` | Account metadata, balance view, adjustment history, account lifecycle | Create/update/archive account, get scoped account, adjustment request | Updating balances independently of ledger rules |
| `transactions` | Ledger entries, transaction validation, balance deltas, reversal, transaction audit | Record/edit/reverse/query transaction | Direct database access from screens |
| `categories` | Category definitions and transaction classification metadata | CRUD/list categories | Owning transaction totals |
| `budgets` | Budget definitions, periods, progress and strategy calculations | Create/update/query budget progress | Reading another user's ledger without scoped query |
| `recurring_transactions` | Schedule definitions, due policy, payment execution state | Create/advance/skip/fail/undo schedule | Running from an OS scheduler without idempotency |
| `loans` | Loan terms, repayment allocation, outstanding balance | Record/reverse repayment | Partial updates across account/transaction/repayment data |
| `investments` | Investment instrument data and valuation/return calculations | Create/update/query investment | Treating unlike currencies as additive |
| `financial_goals` | Goal targets, progress, linked-account policy | Create/update/contribute/withdraw goal | Independently mutating linked account balance |
| `reports` | Read-only derived views and aggregations | Scoped report queries | Ledger writes or fake/demo fallback data |
| `attachments` | File metadata, app-managed file storage, integrity verification | Attach/open/remove/verify file | Assuming a device-specific path will survive backup/restore |
| `backup_restore` | Versioned backup format, export/import orchestration, validation | User-requested export/restore | Credential export, disabling FK constraints, silent partial restore |
| `settings` | App preferences and presentation choices | Read/update supported settings | Secret/session/financial source-of-truth data |
| `dashboard` | Read-only aggregation/presentation of current financial state | Dashboard summary query | Reimplementing ledger calculations differently from reports |
| `synchronization` (future) | Outbox, transport, acknowledgement, conflict/revision policy | Sync local changes, pull updates | Replacing local-first writes with remote calls |

Feature directory names should remain as currently used unless an explicitly approved migration renames them.

## 2. Cross-Feature Workflow Ownership

| Workflow | Coordinator | Required invariant |
|---|---|---|
| Income/expense/transfer lifecycle | Transactions application/domain workflow | Ledger row, balances, linked progress, and audit event are atomic and reversible |
| Loan repayment | Loans workflow coordinated with transaction/account mutations | Loan outstanding, payment record, transaction, account balance, and audit state commit together |
| Recurring execution | Recurring workflow delegates a single idempotent ledger operation | A schedule period cannot generate duplicate ledger entries on retries |
| Goal linked to account | Goals defines contribution semantics; ledger workflow performs money movement | Goal progress cannot diverge from account/ledger state |
| Backup/restore | Backup/restore coordinates data-layer repositories/import service | Validate format/references before commit; restore is all-or-nothing |
| Dashboard/report aggregation | Dashboard/reports query scoped repositories/read models | Transfers are excluded from income/expense totals; currencies are not summed without conversion |
| Sync outbox delivery | Synchronization coordinator | Outbox and local mutation commit atomically; server apply is idempotent |

Cross-feature coordination must not be implemented as unrelated repository calls that each commit separately when one business action spans them.

## 3. Backend Module Ownership

| Backend feature | Responsibility |
|---|---|
| `authentication` / `users` | Account identity, credential/token lifecycle, profile APIs |
| `accounts` | Owner-scoped synchronized account metadata and revisions |
| `transactions` | Owner-scoped ledger writes, idempotency, revision checks |
| `categories` | Category metadata |
| `budgets` | Budget definitions/progress policy as server feature scope is agreed |
| `recurringtransactions` | Schedule definitions and sync state; local execution remains client-side unless separately designed |
| `loans` | Loan and repayment synchronized entities |
| `financialgoals` | Goal data and revisions |
| `investments` | Investment data and revisions |
| `attachments` | Authorized attachment metadata and transfer endpoints |
| `backup` | Secure user-requested backup/export contract, if approved |
| `synchronization` | Sync batch, idempotency, server revision, tombstone, and conflict protocol |

The backend remains optional. A module is not considered implemented until it has a concrete endpoint/use case, ownership checks, persistence/migration, and tests.

## 4. Shared and Common Code

- Flutter `shared/` contains only stable cross-feature UI/value types.
- Flutter `core/` contains platform/database infrastructure and generic utilities.
- Backend `common/` contains stable response primitives and truly shared types.
- Backend `security/`, `configuration/`, `exception/`, and `audit/` have explicit cross-cutting ownership and should not be hidden inside a generic `common` package.
- Keep feature-specific rules in their owning feature even if another module currently calls them.

## 5. Dependency Matrix

| Caller | Allowed dependency |
|---|---|
| Presentation | Its feature domain/workflows; shared UI; app navigation |
| Feature domain | Pure domain types and carefully selected public contracts |
| Feature data | Its domain contracts; core database/platform infrastructure |
| Dashboard/reports | Read-only query contracts from required features |
| Backup/restore | Explicit repository import/export APIs or a coordinated import service |
| Synchronization | Outbox/sync contracts and data adapters; not widget code |
| Backend controller | DTOs, service, response types |
| Backend service | Domain rules, repositories, security principal, audit contract |
| Backend repository | JPA entities/database |

No layer should make an HTTP call to another feature inside the same process, and no controller should call another controller.

## 6. Structural Migration Gate

Before moving code, produce a reviewed file-by-file plan that specifies:

- Current and destination path for each file.
- Imports/provider registrations and affected tests.
- Any intentional dependency inversion or behavior change.
- Rollback approach and focused validation command.
- A limit of one cohesive feature or narrowly related cross-cutting change per step.

No files have been moved or renamed in this architecture phase. Add `domain/` selectively; do not create empty directories or abstractions just to make the tree match a diagram.
