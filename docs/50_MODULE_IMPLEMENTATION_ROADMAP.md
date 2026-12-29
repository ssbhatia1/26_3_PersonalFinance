# Personal Finance — 50-Module Implementation Roadmap

**Audit basis:** [50-module implementation checklist](50_MODULE_IMPLEMENTATION_CHECKLIST.md), source tree observed 2026-12-25.
**Execution constraint:** implement and verify exactly one incomplete module at a time. No paid entitlement or pricing restriction is authorized by this roadmap.

## Roadmap principles

1. Preserve the catalog names/numbers and current dirty worktree.
2. Treat the four `IMPLEMENTED` modules (14, 25, 27, 29) as maintained capabilities, not candidates for duplicate rewrites. Address regressions only when evidence requires it.
3. Address Module 44’s `IMPLEMENTED — TEST GAP` before closing its roadmap item; do not rebuild its planner.
4. A screen, repository, entity, migration, API route, or passing unit test alone does not close a module. Close only against the checklist’s exit criteria and the current module’s approved scope.
5. For each module, complete its contract, relevant SQLite migration/data compatibility, relevant PostgreSQL/Flyway/API work, Flutter work, tests, security review and verification before starting the next module.
6. If a module is local-only by design, document that boundary instead of inventing a backend. If a backend exists, prove its ownership/authorization and client contract rather than inferring integration.
7. Never claim a cloud, bank, AI, OCR or live-market integration until an actual provider is configured and tested. Do not add paid gates until an explicit product decision is approved.

## Verification gate before feature work

This is repository/test-environment work, not a module implementation phase:

- Repair or update the stale export regression fixtures that expect 11 entities against SQLite schema v16 and that cast a nullable attachment checksum. Do not alter the expected behavior merely to make tests green; establish the intended v16 export contract first.
- Configure Flutter tests to use isolated/in-memory databases. The current full-suite run opened `personal_finance_app.db` beneath the Flutter SDK executable directory; that is not a safe repeatable test target.
- Confirm integration tests use only the dedicated `personal_finance_test` database/schema and preserve other schemas; do not run migrations against a developer or production DB.
- Establish a current, complete Flutter test/analyze baseline and PostgreSQL integration baseline. Current audit evidence is: backend selected service/controller suite 83/83 passed; Flutter full suite incomplete with 120 pass/2 failures before interruption; the new Module 44/45/47/48/50 focused run 14 pass/6 failures. These are not a full-suite pass.

## Dependency-aware sequential order

`IMPLEMENTED` modules are not in the implementation queue. The initial ordering exception is documented: Module 1 is the lowest-numbered incomplete module, but its remaining acceptance depends on stable account, category, transaction and money semantics. Therefore Module 2 is the first implementation target; Module 1 is revisited after those inputs and its other displayed modules are verified.

| Sequence | Module | Priority | Prerequisites / reason for order | One-module exit before proceeding |
|---:|---|---|---|---|
| 1 | **2 — Account Management** | P0 | First hard dependency for ledger ownership, balances and later dashboard/transactions. Define the minimum money contract needed by account operations. | Local/API behavior, owner checks, adjustments, status/delete and retries reconcile; current service/Flutter tests pass. |
| 2 | **6 — Category Management** | P0 | Transaction references need stable category ownership/deletion semantics. | Category CRUD, owner scoping, referenced deletes, hierarchy (if in scope) and retry behavior agree locally/remotely. |
| 3 | **3 — Transaction Management** | P0 | Canonical source for income, expense, transfers, reports and sync. | Balance effects, correction/deletion/status and idempotent replay are atomic and tested. |
| 4 | **46 — Multi-Currency Management** | P0 | Cross-cutting money/exponent contract must be frozen before downstream calculations. | ISO code/exponent, rounding, storage conversion and no-rate behavior are explicit and tested across currencies. |
| 5 | **4 — Income Management** | P1 | Reuses canonical transaction data after #3/#6; define distinct income rules without a second ledger. | Income validation, account effect, categorization and downstream aggregation are covered. |
| 6 | **5 — Expense Management** | P1 | Depends on transaction/category/budget semantics. | Expense lifecycle and budget/report impact are consistent for completed/pending/deleted records. |
| 7 | **17 — Transfer Management** | P1 | Depends on account/transaction and currency policy. | Both account effects, fees/rates policy, rollback and replay reconcile. |
| 8 | **7 — Budget Management** | P1 | Depends on stable transactions, categories and currency grouping. | Legacy resolution, periodic boundaries, owner/account/currency filters and local/backend parity pass. |
| 9 | **8 — Recurring Transactions** | P1 | Needs transaction idempotency and explicit local/server execution authority. | One occurrence produces at most one ledger entry with retries, catch-up and DST behavior tested. |
| 10 | **9 — Loan Management** | P1 | Depends on account and money contracts. | Interest/balance assumptions and account effects are documented and ownership-safe. |
| 11 | **10 — Loan Repayment Management** | P1 | Depends on #3/#9; compound mutations require stronger atomicity/idempotency. | Repayment history, linked transaction and principal updates remain atomic under replay/failure. |
| 12 | **15 — Bill Management** | P1 | Build on recurring occurrence identity and notifications rather than duplicate schedule data. | Bill status/reminder/payment workflow is distinct where needed and never duplicates a recurring item. |
| 13 | **16 — Debt Management** | P1 | Clarify debt scope over loans/repayments before adding debt classes. | Included debt types are explicit and totals reconcile per currency. |
| 14 | **44 — Debt Optimization Planner** | P1 | Loan and money contracts now stable; source feature exists. Do not rebuild. | Run authenticated isolated-PostgreSQL API tests and retain shared Dart/Java fixtures, ownership and non-mutation proof. |
| 15 | **11 — Savings Goals** | P1 | Define how goals relate to accounts/transactions before any linked contribution behavior. | Manual/derived progress, lifecycle, precision and transaction edits are deterministic. |
| 16 | **12 — Investment Portfolio Tracking** | P1 | Depends on account and currency; label manual valuation as such. | Valuation source/time and return/maturity formula are explicit and tested. |
| 17 | **13 — Net Worth Management** | P1 | Depends on verified accounts, liabilities, investments and currency semantics. | Asset/liability scope, as-of date and grouping reproduce from canonical inputs. |
| 18 | **1 — Dashboard** | P1 | Delayed from numeric order because it aggregates #2/#3/#7/#11/#12 and must show known source freshness. | Local/remote metrics reconcile by currency and stale/error/offline UX is tested. |
| 19 | **18 — Transaction Attachments** | P1 | Ledger ownership stable; decide remote blob lifecycle before client integration. | Local/API round trip, size/type/hash, owner authorization, offline behavior and orphan cleanup pass. |
| 20 | **19 — Basic Financial Reports** | P1 | Depends on stable ledger/status/currency contracts. | Documented formulas, filters/timezone and per-currency local/backend fixtures match. |
| 21 | **39 — Statement Import and Reconciliation** | P1 | Depends on transaction/transfer/import dedupe and account ownership. | Staging, preview, duplicate handling, balance reconciliation and rollback are complete. |
| 22 | **20 — Data Export** | P1 | Needs a finalized data inventory and attachment contract. | Versioned export includes all supported records or reports exclusions; secrets excluded; round-trip tests pass. |
| 23 | **21 — Local Backup and Restore** | P1 | Depends on export completeness and attachment atomicity. | Validation precedes mutation; failed restore preserves DB/files; snapshot protection and legacy compatibility are tested. |
| 24 | **22 — Offline Finance Management** | P1 | Requires a per-workflow offline/network dependency inventory. | Core ledger flows work and persist through restart without connectivity; queued remote work is explicit. |
| 25 | **23 — Profile Management** | P1 | Identity and local/cloud ownership boundaries must be clear before multi-user features. | Profile/session lifecycle, local-to-cloud link, deletion and ownership transitions pass. |
| 26 | **24 — Application Settings** | P2 | Depends on profile and settings authority/migration policy. | Defaults, types, legacy values, reset/export and provider error behavior are covered. |
| 27 | **26 — Search and Filtering** | P2 | Build on complete owner-scoped query semantics. | Entity scope, sorting/paging/Unicode and owner isolation pass for every supported search target. |
| 28 | **28 — Basic Notifications** | P1 | Depends on bill/recurrence schedules and permissions. | OS permission denial, scheduling, rescheduling, dedupe and user controls work on supported platforms. |
| 29 | **30 — Data Management** | P1 | Depends on complete backup/export and identity lifecycle. | User-visible data inventory, delete/export scope, retention and attachment cleanup are safe and tested. |
| 30 | **31 — Multi-Device Synchronization** | P1 | Expand only after entity-specific mutation and ownership contracts are stable. | Each declared entity converges across two devices with conflict, tombstone, retry and offline tests. |
| 31 | **32 — Encrypted Cloud Backup** | P1, decision-gated | Local encryption exists; cloud provider, key recovery, retention and deletion policy are not implemented. | Provider receives ciphertext only; restore/ownership/retention/recovery tested; local snapshot issue resolved. |
| 32 | **33 — Advanced Analytics** | P2 | Requires stable report metrics and currency policies. | Each metric has formula, provenance, deterministic fixtures and explicit assumptions. |
| 33 | **34 — Advanced Financial Reports** | P2 | Extend #19 after export and base report semantics. | Custom/saved/comparison behavior and stable exports are verified. |
| 34 | **35 — Financial Forecasting** | P2 | Requires sound history and a forecast/uncertainty contract. | Forecasts are reproducible, assumption-labeled and distinct from actuals. |
| 35 | **40 — Advanced Budget Intelligence** | P2 | Depends on budgets, reports and currency-safe history. | Recommendations are explainable, reviewed and never silently mutate budgets. |
| 36 | **41 — Smart Spending Alerts** | P2 | Depends on accurate budgets/reports/notification controls. | Threshold/anomaly rules, dedupe, opt-out, offline and false-positive tests pass. |
| 37 | **42 — Advanced Investment Analytics** | P2, provider-gated | Requires valuation history and chosen data source if external prices are desired. | Formula/source/time, missing valuation and multi-currency behavior are explicit and tested. |
| 38 | **43 — Goal Planning and Optimization** | P2 | Depends on goal tracking and an approved forecasting assumption contract. | Non-mutating scenarios are deterministic and clearly separate projections from actual progress. |
| 39 | **45 — Tax Planning and Tax Reports** | P1, jurisdiction-gated | Foundation exists; statutory rules require explicit jurisdiction/year/source decision. | Rules are versioned and sourced; estimates are labeled; current local/backend fixtures and unsupported-jurisdiction behavior pass. |
| 40 | **47 — Household Finance Management** | P1, security-gated | Membership/share schema exists; requires sync and system-wide resource authorization. | Role matrix, invite acceptance, cross-household isolation and immediate revocation pass local/API tests. |
| 41 | **48 — Advanced Automation and Rules** | P2, safety-gated | Requires stable event, notification, recurring and idempotency contracts. | Trigger/action matrix aligns local/server; dry-run, authorization, atomicity, retries and dedupe pass. |
| 42 | **49 — Subscription and Financial Commitment Analyzer** | P2 | Derive from clean recurring occurrences after #8/#15. | Commitments are reviewable, uncertainty-labeled and never create/delete actual ledger entries autonomously. |
| 43 | **50 — Premium Support and Advanced Data Services** | P2, operations-gated | Local diagnostic drafts existed; an authenticated remote ticket workflow, agent dashboard, durable SLA processor and notification outbox are now implemented under Flyway V12. | Keep targets explicitly non-committal and notification delivery visibly unconfigured until a provider is configured. Bootstrap the first admin out of band. Run the authenticated ownership/role, attachment, lifecycle, SLA and migration suites against isolated PostgreSQL before closing; remote drafts remain server-only and offline agent actions are not queued. |
| 44 | **36 — AI Financial Assistant** | P3, decision-gated | No assistant code; requires approved provider/model, consent, privacy and action boundaries. | Grounded response, injection/data-leakage, ownership and provider-failure tests pass. |
| 45 | **37 — Smart Expense Categorization** | P3 | No classifier; choose rules/model only after data/privacy contract. | Suggestions are explainable, optional, overrideable and never silently alter transactions. |
| 46 | **38 — Receipt OCR and Extraction** | P3, provider-gated | No OCR flow; select local/cloud engine and privacy/data retention. | Extracted values remain drafts; ambiguity, poor image, currency/date and provider failures are tested. |

## Standard module execution phases

Apply these steps to one module, in order, before moving to the next:

1. **Contract and boundary:** document supported workflows, owner, money/date semantics, local-vs-server authority, compatibility and explicit exclusions.
2. **Persistence:** inspect existing SQLite and PostgreSQL representations first. If a migration is necessary, add forward-only compatible migration(s), preserve existing data, and test fresh install plus supported upgrade paths. Do not add a table just to mirror a UI model.
3. **Backend:** when applicable, implement/verify DTO validation, authenticated owner derivation, authorization, service transactionality, errors and Flyway schema. Unit tests do not substitute for isolated PostgreSQL integration tests.
4. **Flutter:** implement repository/state/UI loading, empty/error states and local/offline behavior against the contract; do not report remote support unless the client calls and handles the API.
5. **Tests:** pure business unit tests, repository/database tests, widget/provider tests, API/service tests, migration tests and cross-layer regression fixtures as applicable. For sync, include two-device/concurrency/retry/conflict cases. For financial math, independently reconcile totals and rounding.
6. **Verification and tracker:** run only tests with a confirmed isolated data target; record exact commands/results and unresolved failures. Update the existing tracker only after exit evidence is complete. Then begin exactly the next module.

## First module recommendation

Start with **Module 2 — Account Management**. Module 1 is numerically lowest among incomplete modules, but the tracker and source identify dashboard correctness as depending on account/transaction ownership, balance and currency aggregation. Module 2 is the first dependency layer; Module 6 then stabilizes transaction categories, followed by Module 3’s canonical ledger. This is the explicit dependency exception to numeric ordering, not a change to the 50-module taxonomy.

### First implementation phase: Module 2 contract and parity closure

Before coding, inventory account create/update/status/archive/delete/adjustment/reconciliation and linked transaction effects. Freeze the account amount/currency/exponent contract across SQLite and PostgreSQL; document ownership and idempotency. Then close only Module 2’s missing validation, repository/provider/UI error states, backend authorization and API behavior. Do not silently convert existing balances or rewrite unrelated transaction code.

### Resolve before starting Module 6

- Every account mutation has an explicit owner and idempotency contract.
- Account current balance and adjustment history reconcile after success, retry and rollback.
- SQLite and PostgreSQL conversion/rounding is documented; unresolved multi-currency capability remains assigned to Module 46 rather than being claimed complete here.
- Focused Flutter and backend unit/API tests pass; PostgreSQL integration uses the dedicated test database/schema and is not run against any other DB.
- Existing dirty changes are preserved and the tracker is updated only with verified Module 2 evidence.
