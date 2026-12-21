# TASK 3: Complete Loans and Loan Repayments – Personal Finance Management System

## TASK 4: Dashboard Live Backend Integration — 2026-12-17

| Area | Status | Evidence / remaining work |
|---|---|---|
| Local-first Flutter dashboard | Existing and preserved | Main dashboard still derives from SQLite-backed providers; remote request is optional and failure does not block local use. |
| Authenticated remote snapshot | Implemented; URI/widget tested | Riverpod date-range provider uses secure linked session and existing token refresh client; currencies remain separate. No live backend request test was possible. |
| Currency and flow semantics | Improved; partially verified | Local scope filters account currencies; backend includes refunds as inflow and reversals as outflow; transfers excluded. Multi-currency budget semantics and net worth remain unresolved. |
| Backend dashboard service | Compiled and service-tested | Clean Maven build; `DashboardServiceTest` 3/3 passed. |
| PostgreSQL API/owner isolation | Unverified | Dashboard Testcontainers API tests skipped (2) because Docker was unavailable. |
| Flutter targeted tests | Passed | Backend endpoint/date URI and dashboard empty/narrow-layout tests: 3 passed. |
| Full analyzer and end-to-end parity | Blocked/pending | Flutter analyzer stalled; no live PostgreSQL comparison or restart/sync scenario was run. |

Full status and blockers: [DASHBOARD_INTEGRATION_REPORT.md](DASHBOARD_INTEGRATION_REPORT.md).

## Implementation progress — 2026-12-17

| Area | Status | Evidence / remaining work |
|---|---|---|
| Flutter SQLite loan/disbursement/repayment transactions | Implemented and focused-tested | `loan_repository_test.dart`: 4/4 passed, including balance direction, rollback, and idempotency. |
| Flutter loan form and repayment flow | Improved; not UI-tested | Edit uses update path, inputs guarded, submit guarded, delete confirmation added. Flutter widget/integration tests and app restart validation remain. |
| SQLite idempotency migration | Implemented | Added V13 nullable repayment key and partial unique index; existing rows preserved. |
| Backend loan/disbursement services | Implemented; service-tested | Clean Maven run compiled 268 production and 30 test sources; `LoanServiceTest` and `LoanRepaymentServiceTest` passed 8/8. |
| Backend API/PostgreSQL | Unverified | 5 Testcontainers API tests skipped because Docker was unavailable. Do not treat service tests as PostgreSQL verification. |
| Monthly EMI schedule and overdue installments | Partial | Existing generic recurring transaction option is not linked to loan repayment records and does not amortize principal. |
| Loan sync / cross-device reconciliation | Unverified / pending | This task did not establish end-to-end loan synchronization. |
| Static analysis | Blocked | `flutter analyze` hung without output and was interrupted. |

Full evidence and limitations: [LOANS_AND_REPAYMENTS_COMPLETION_REPORT.md](LOANS_AND_REPAYMENTS_COMPLETION_REPORT.md).

No commit or push was performed. Existing unrelated working changes were preserved.

**Project:** Personal Finance Management System  
**Branch:** trupti  
**Priority:** Critical  
**Scope:** Flutter + SQLite + Spring Boot + PostgreSQL

Act as a senior financial software engineer and full-stack developer. Your responsibility is to complete and verify the existing Loans and Loan Repayments module to production-grade standards.

## 1. Inspect Existing Implementation First

Inspect the existing:

- Loan entities and database tables.
- Loan repayment entities and tables.
- Flutter loan screens, providers and repositories.
- SQLite loan schema and migrations.
- Spring Boot loan controllers, services and repositories.
- PostgreSQL Flyway migrations.
- Account balance update mechanisms.
- Transaction and payment-record integration.
- Existing unit and integration tests.
- Synchronization compatibility and limitations.

Existing loan models, repositories, services, controllers and unit tests reportedly exist.

Do not recreate existing functionality. Identify actual implementation gaps first.

## 2. Complete Loan Management

Verify and implement:

- Create loan.
- View loan details.
- Update loan details.
- Delete or archive loan safely.
- Loan status management.
- Loan disbursement tracking.
- Principal amount.
- Outstanding principal.
- Interest rate.
- Loan start date.
- Maturity date.
- Repayment frequency.
- Loan tenure.
- Lender or borrower information.
- Loan notes and history.

Support both:
- Money borrowed by the user.
- Money lent to another person.

Ensure the application clearly distinguishes liabilities from receivables.

## 3. Complete Repayment Calculations

Implement and verify the applicable repayment calculation methods:

- Fixed instalments.
- EMI calculations for reducing-balance loans.
- Flat-interest loans, if supported.
- Interest-only repayments, if supported.
- Partial repayments.
- Early repayments.
- Full loan closure.

For EMI calculations, use the standard reducing-balance formula:

EMI = P × r × (1 + r)^n / ((1 + r)^n − 1)

Where:
- P = principal.
- r = periodic interest rate.
- n = number of instalments.

Handle zero-interest loans separately.

Requirements:

- Use decimal-safe monetary arithmetic.
- Define a consistent rounding policy.
- Avoid floating-point calculation errors.
- Calculate interest and principal components separately.
- Handle payment dates and overdue instalments.
- Prevent negative outstanding balances.
- Handle the final instalment rounding adjustment.

Document every calculation rule.

Do not silently change existing loan contracts or historical repayment records.

## 4. Account Balance and Transaction Integration

This is a critical requirement.

Verify the effect of every loan operation on account balances.

Examples:

**Borrowing money:**
- Loan disbursement increases the user's available account balance.
- Outstanding liability increases.

**Lending money:**
- Money lent decreases the user's available account balance.
- Outstanding receivable increases.

**Repayment of borrowed money:**
- Payment decreases the user's account balance.
- Outstanding liability decreases.
- Interest and principal components are recorded correctly.

**Receiving repayment of lent money:**
- Account balance increases.
- Outstanding receivable decreases.

Requirements:

- Integrate with the existing transaction system.
- Avoid duplicate transaction creation.
- Maintain correct account balances.
- Use database transactions for related financial updates.
- Roll back all related changes if any operation fails.
- Prevent double balance updates during retries.
- Preserve the existing financial transaction history.

Do not assume all loan operations have identical balance effects.

## 5. Repayment Schedule Management

Implement or complete:

- Automatic repayment schedule generation.
- Upcoming repayment display.
- Paid instalments.
- Pending instalments.
- Overdue instalments.
- Missed payment tracking.
- Partial repayment handling.
- Early repayment handling.
- Loan closure.
- Repayment history.

Ensure schedule generation is deterministic and does not generate duplicate instalments.

Use the existing recurring transaction and scheduler architecture where appropriate, without introducing duplicate scheduling mechanisms.

## 6. Flutter UI Integration

Complete the loan workflows in Flutter.

Screens should support:

- Loan list.
- Loan creation.
- Loan details.
- Loan editing.
- Repayment schedule.
- Record repayment.
- Repayment history.
- Outstanding balance.
- Interest breakdown.
- Upcoming payments.
- Overdue payments.
- Loan closure.

Requirements:

- Use Riverpod consistently.
- Use existing design conventions.
- Add loading, empty, error and retry states.
- Validate user input.
- Refresh relevant account and dashboard data after financial changes.
- Ensure the UI works offline through SQLite.
- Do not use hardcoded demo financial values.

## 7. SQLite and PostgreSQL Consistency

The project is local-first.

Verify loan functionality using both:

**SQLite**
- Loan creation and updates.
- Repayment recording.
- Schedule generation.
- Balance effects.
- Offline persistence.
- Application restart recovery.
- Transaction rollback.

**PostgreSQL**
- Loan CRUD APIs.
- Repayment APIs.
- Owner isolation.
- Loan calculation persistence.
- Repayment history.
- Atomic balance updates.
- Idempotency.
- Referential integrity.

Use matching deterministic datasets to compare financial calculations across both databases.

Do not treat H2 or mocked repositories as proof of PostgreSQL compatibility.

If Docker is unavailable, use an approved disposable PostgreSQL test environment. Do not modify or delete existing development data.

## 8. Security and Data Validation

Verify:

- Authenticated user ownership.
- Owner-scoped loan queries.
- Owner-scoped account access.
- Invalid loan amounts.
- Invalid interest rates.
- Invalid repayment dates.
- Invalid loan status transitions.
- Duplicate repayment requests.
- Unauthorized loan access.
- Cross-user data isolation.
- Safe soft deletion or archival.

Never accept an arbitrary owner ID from the client as the authority for ownership.

## 9. Automated Testing

### Flutter Tests

Cover:

- Loan CRUD.
- EMI calculation.
- Zero-interest calculation.
- Interest calculation.
- Repayment schedule generation.
- Partial repayments.
- Early repayment.
- Loan closure.
- Account balance effects.
- Duplicate repayment prevention.
- Offline persistence.
- Invalid input.
- Application restart recovery.

### Backend Tests

Cover:

- Loan service calculations.
- Loan APIs.
- Repayment APIs.
- Ownership enforcement.
- Transaction rollback.
- Atomic account balance updates.
- Concurrent repayment requests.
- Idempotency.
- PostgreSQL persistence.

### End-to-End Acceptance Scenario

1. Create a loan using SQLite.
2. Verify its principal and outstanding balance.
3. Generate the repayment schedule.
4. Record a partial repayment.
5. Verify principal, interest and outstanding balance.
6. Verify the linked account balance.
7. Restart the application.
8. Confirm the loan and repayment history persist.
9. Repeat the equivalent scenario against PostgreSQL.
10. Compare the financial results.
11. Submit the same repayment request twice and confirm it is not applied twice.
12. Verify unauthorized users cannot access the loan.

## 10. Documentation

Create or update:

`docs/LOANS_AND_REPAYMENTS_COMPLETION_REPORT.md`

Document:

- Existing implementation.
- New functionality.
- Loan types and calculation methods.
- EMI and interest calculation rules.
- Account balance effects.
- Repayment schedule behavior.
- API endpoints.
- SQLite verification.
- PostgreSQL verification.
- Test results.
- Known limitations.

Update:

`docs/MASTER_IMPLEMENTATION_PROGRESS.md`

Only mark features complete when actual test evidence supports the claim.

## 11. Strict Project Safety Rules

- Preserve all existing uncommitted changes.
- Do not reset, revert or discard work.
- Do not modify Flyway V1 or V2.
- Create new migrations only when necessary.
- Keep `ddl-auto: validate`.
- Never use `ddl-auto:create` or `ddl-auto:update`.
- Do not hardcode credentials.
- Do not fabricate test results.
- Do not skip tests to force success.
- Do not introduce bank integrations.
- Preserve local-first architecture.
- Do not commit or push.
- Avoid unrelated refactoring.

## 12. Final Acceptance Criteria

The module is complete only when:

1. Loan creation and management work.
2. Repayment calculations are financially accurate.
3. Account balance effects are correct and atomic.
4. Repayment retries cannot duplicate financial effects.
5. Repayment schedules work correctly.
6. Flutter workflows work offline.
7. Backend APIs work with PostgreSQL.
8. SQLite and PostgreSQL calculations match.
9. Ownership and security tests pass.
10. Documentation reflects verified evidence.

Start by inspecting the current implementation. Implement missing functionality incrementally, run focused tests, and provide a detailed evidence-based completion report.

Do not start unrelated modules until this task is complete or its remaining blockers are documented.
