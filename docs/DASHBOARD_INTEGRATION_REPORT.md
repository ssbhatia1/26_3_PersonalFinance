# Dashboard Integration Report

**Assessment date:** 2026-12-17  
**Status:** Local-first dashboard remains available and now has an optional authenticated backend snapshot. Full acceptance is not met because PostgreSQL API tests and live end-to-end comparison could not run.

## Existing implementation inspected

- Flutter `DashboardScreen` assembled its main dashboard from local account, transaction, budget, investment, loan, goal, and recurring providers. Refresh actions called each provider independently. There was no dashboard-specific backend client or dashboard API request.
- The backend already had authenticated `/api/v1/dashboard` and `/api/v1/dashboard/summary` snapshot routes, plus `/accounts`, `/income-expenses`, and `/recent-transactions` routes. Ownership is derived from `CurrentUserContext`, not a client-supplied owner ID.
- Backend response DTOs return account balances, income/expense totals, category spending, monthly trends, budgets, loans, investment and goal summaries, and recent transaction records. Monetary summaries use minor units and are grouped by currency where applicable.
- Existing backend SQL excluded soft-deleted records and incomplete transactions; it separated currencies and excluded transfers from cash flow. It originally omitted refund and reversal types from income/expense aggregation.

## Implemented in this task

- Added a date-range dashboard endpoint helper to the authenticated `BackendSyncClient`. It uses the existing session-backed access token, device header, and refresh-token retry behavior.
- Added a Riverpod family provider keyed by local owner and selected date range. It reads the secure backend session for that owner, does not submit owner IDs, and lets Riverpod cache results for that key until invalidation.
- Added an optional dashboard snapshot panel. It displays backend income, expenses, net flow, and account balance totals by currency; it reports unlinked, empty, and backend-unavailable states, with retry. Remote failure does not block or replace the SQLite dashboard.
- The snapshot refreshes from pull-to-refresh, toolbar refresh, retry, and date-range changes. An older range's response remains tied to its own provider key and cannot overwrite a newer range.
- Local dashboard totals are filtered to accounts matching the selected display currency (there is no exchange-rate service). Income/refund and expense/reversal are treated as inflows/outflows respectively; transfer transactions remain excluded from those totals. Local chart inputs now exclude non-completed transactions and are scoped to the selected account currency.
- Backend aggregate and category queries now treat refunds as inflow and reversals as outflow; transfer and adjustment types remain excluded. Queries keep owner, completed status, soft-delete, currency grouping, and local-date filters.
- Extended the PostgreSQL API integration fixture to assert refund/reversal totals and counts in addition to income, expense and transfer exclusion.

## API and response behavior

Flutter calls `GET /api/v1/dashboard?startDate=YYYY-MM-DD&endDate=YYYY-MM-DD` with the existing bearer authentication and `X-Device-Id`. Dates are sent as date-only values, and backend comparisons use the transaction's persisted `local_date` inclusively.

The server returns the existing `ApiResponse` envelope. The client unwraps `data`. Key fields include:

- `accounts.balancesByCurrency[]`: currency code and total account balance in minor units.
- `incomeExpenses.byCurrency[]`: income, expense, net cash flow and counts per currency.
- `incomeExpenses.categorySpending[]` and `monthlyTrend[]`: currency-tagged totals.
- `budgets`, `loans`, `investments`, `financialGoals`, and `transactions` summaries from existing services.
- `netWorthAvailable`: current backend response explicitly reports net worth unavailable because account type and linked asset/liability data cannot safely establish a non-overlapping value.

The Flutter panel deliberately labels this a backend snapshot: unsynchronized SQLite changes may not yet be represented remotely. It does not overwrite local metrics with stale or partial remote values.

## Financial semantics and limits

- Backend income is `income + refund`; backend expense is `expense + reversal`. Transfers and adjustments are not included in these flow totals. Only completed, non-soft-deleted transactions within the inclusive local date range are aggregated.
- Account balances are shown separately by currency. The implementation does not combine currencies or apply an exchange rate.
- The Flutter settings store a display symbol, not a complete currency conversion policy. Dashboard maps supported symbols (₹, $, €, £, ¥) to common currency codes; unsupported symbol/code mapping yields zero matching local account totals rather than an unsafe conversion. That mapping and zero-display behavior needs further product review.
- Backend investment summary and goal summary use existing feature services; no market-price or exchange-rate provider is introduced. Upcoming recurring transactions and loan-linked upcoming installments are not part of the current backend summary DTO.
- Budget records in the existing local model do not carry currency consistently. The existing local budget card still uses provider totals; multi-currency budget aggregation cannot be asserted safe without schema/model currency data. Remote budget data is present in the backend snapshot DTO but is not presented in the new panel.
- The backend's net worth remains explicitly unavailable. Existing local account net-worth semantics may overlap account-held investments and loans; the dashboard does not claim remote/local net-worth parity.

## Verification

| Check | Result |
|---|---|
| `flutter test --no-pub --concurrency=1 test/dashboard_backend_client_test.dart test/dashboard_minimal_test.dart` | Passed 3 tests after fixing a narrow-screen overflow in the optional remote panel. Covers endpoint path/date filters, empty dashboard state, and 360x640 layout. This successful run preceded the final currency-filtered metric/chart changes; a subsequent rerun stalled before output, so those last changes are not fully reverified by Flutter tests. |
| `mvn -f backend/pom.xml '-Dtest=DashboardServiceTest,DashboardApiIntegrationTest' clean test` | Build success; clean compilation of 268 main and 30 test Java sources; 3 service tests passed; 2 PostgreSQL Testcontainers API tests skipped because Docker was unavailable. |
| `dart format ...` on dashboard files | Command stalled without output and was interrupted. No formatting success is claimed. Flutter test compilation succeeded for the tested files. |
| PostgreSQL live API and database parity | Not verified. The integration tests require Docker/Testcontainers; no approved disposable PostgreSQL target was available. |
| Full sync/online/offline acceptance scenario and restart persistence | Not run. |
| `flutter analyze` | Not run to completion; earlier Flutter analyzer invocation in this workspace stalled without output. |

## Remaining blockers

1. Run the dashboard PostgreSQL API tests against Docker/Testcontainers or an approved disposable PostgreSQL database. This must verify authentication, owner isolation, date boundaries, soft deletion, currency separation, refunds/reversals, and seeded database values.
2. Run authenticated Flutter-to-backend requests in an environment that allows HTTP, including expired-token refresh, offline fallback, remote failure, and date changes. The unit test validates URI construction; it does not validate a live HTTP round trip.
3. Add deterministic SQLite/PostgreSQL parity fixtures for the same transactions and compare exact per-currency totals.
4. Decide how to represent base currency/display currency separately. Current setting is a symbol, and no exchange conversion exists.
5. Persist currency for local budgets or keep local budget totals explicitly single-currency before showing an aggregate across multiple currencies.
6. Reconcile the existing local net-worth model's potential double-counting before claiming net-worth accuracy. Backend continues to flag net worth unavailable.
7. Run full Flutter analysis and required dashboard/provider lifecycle tests when the Flutter toolchain is responsive.

No Flyway V1 or V2 migration was changed. No commit or push was made; pre-existing uncommitted work was preserved.
