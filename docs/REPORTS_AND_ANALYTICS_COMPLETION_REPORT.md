# Reports and Analytics Completion Report

**Status:** Partially implemented; local report flows and backend APIs are implemented, with PostgreSQL API execution still unverified.  
**Date:** 2026-12-16

## Existing functionality

- Flutter reports calculate locally through SQLite repositories. The actual-data Flutter report test file now passes 14/14, including a currency-filter test.
- The backend previously had no reports controller or query service. The dashboard read repository contained a few reusable aggregation patterns but was not a complete reports API.
- PostgreSQL stores money in minor units and transactions with owner, currency, local date, status, and soft-delete fields.

## Implemented in this checkpoint

Added authenticated, owner-scoped REST endpoints:

- `GET /api/v1/reports/cash-flow?startDate=YYYY-MM-DD&endDate=YYYY-MM-DD`
- `GET /api/v1/reports/categories?type=income|expense&startDate=YYYY-MM-DD&endDate=YYYY-MM-DD[&accountId=...]`
- `GET /api/v1/reports/monthly?startDate=YYYY-MM-DD&endDate=YYYY-MM-DD`
- `GET /api/v1/reports/accounts?startDate=YYYY-MM-DD&endDate=YYYY-MM-DD`
- `GET /api/v1/reports/budgets?startDate=YYYY-MM-DD&endDate=YYYY-MM-DD`
- `GET /api/v1/reports/loans?startDate=YYYY-MM-DD&endDate=YYYY-MM-DD`
- `GET /api/v1/reports/investments`
- `GET /api/v1/reports/goals?startDate=YYYY-MM-DD&endDate=YYYY-MM-DD`

Aggregation stays in PostgreSQL; it does not load whole transaction histories. Totals are returned in minor units and grouped by currency. Cash flow/category/monthly queries exclude deleted and non-completed records. Transfers are excluded from income/expense/net cash flow and shown as separate account inflows/outflows. Category filters accept income or expense only. Date ranges are inclusive and reversed ranges are rejected.

Budget actuals sum completed, non-deleted expense transactions in the overlap of the selected report period and each budget's own dates, applying the budget's category/account/overall scope. Loan summaries use recorded repayment splits and report loan principal/outstanding separately; repayment aggregation is pre-grouped per loan to avoid multiplying loan balances by repayment rows. Investment summaries use the stored invested and current values and label the difference as value change (no market-price lookup is performed). Goal summaries include goals whose target dates fall in the selected period; progress is the stored current/target amount, and remaining amount is clamped at zero. All summaries remain grouped by currency.

An optional category-report `accountId` must belong to the authenticated owner and must not be soft-deleted. These are PostgreSQL-only report APIs at present; the Flutter Reports screen remains SQLite-backed and does not yet call them.

The Flutter report screen remains local-first and now sends the authenticated local owner and selected currency through its SQLite queries. It includes a currency selector to keep unlike account currencies out of the same displayed totals, adds a current-quarter period, calculates trend rows using the selected date boundaries, and coalesces concurrent refresh requests. Transaction history shown to charts is restricted to the selected report range; the first transaction date is obtained with a SQLite `MIN(date)` query instead of loading history only to calculate that date. This does not connect Flutter to the new online endpoints.

The selected currency filter applies to transaction-derived report data. Some summary cards still use aggregate account state across currencies, and investment summaries without a linked currency cannot be safely separated; those cards must not be interpreted as converted totals. This remains a multi-currency UI limitation.

## Files added

- `backend/src/main/java/com/personalfinance/features/reports/controller/ReportsController.java`
- `backend/src/main/java/com/personalfinance/features/reports/service/ReportsService.java`
- `backend/src/main/java/com/personalfinance/features/reports/dto/ReportResponses.java`
- `backend/src/test/java/com/personalfinance/features/reports/ReportsServiceTest.java`
- `backend/src/test/java/com/personalfinance/features/reports/ReportsApiPostgresIntegrationTest.java`
- `backend/src/main/resources/db/migration/V4__reports_local_date_index.sql`
- `frontend/lib/features/reports/presentation/screens/reports_screen.dart`
- `frontend/lib/features/transactions/data/repositories/transaction_repository.dart`
- `frontend/test/reports_actual_data_test.dart`
- `frontend/test/reports_screen_test.dart`

## Verification

- `mvn -f backend/pom.xml '-Dtest=ReportsServiceTest,ReportsApiPostgresIntegrationTest' test`: **6 discovered, 4 passed, 0 failed, 0 errors, 2 skipped; BUILD SUCCESS**. The 2 skipped tests are the Testcontainers PostgreSQL API tests; Docker is unavailable.
- `flutter test --no-pub --concurrency=1 test/reports_actual_data_test.dart`: **14/14 passed**.
- `flutter test --no-pub --concurrency=1 test/reports_screen_test.dart`: **6/6 passed**.
- `flutter analyze --no-pub` and targeted analysis did not complete: Dart/Flutter tooling remained silent and was interrupted. Static analysis is unverified.
- No live PostgreSQL report endpoint test has run. The existing local PostgreSQL connection check and rolled-back DDL check do not validate report queries.
- `V4__reports_local_date_index.sql` is newly added and has not been applied to a database. V1 and V2 were not modified.
- `psql` is unavailable in the current shell. The project's local development database was not used for report test data because it is not a disposable test database.
- No Flutter screen currently consumes these endpoints; the Flutter Reports screen remains local-first/SQLite-backed.

## Remaining work

- Run the Testcontainers API tests against an available Docker/PostgreSQL environment, covering all endpoints and SQL behavior. The test class is present and compiles but its tests were skipped.
- Run Flutter static analysis to completion when the Dart tooling issue is resolved.
- Wire optional online reports into Flutter without making offline reports depend on backend access.
- Make report summary cards currency-consistent; currently certain account/investment summaries can aggregate unlike currencies.
- Compare API aggregates with equivalent SQLite records using deterministic fixture data.

This module is not complete and this report does not claim production readiness.
