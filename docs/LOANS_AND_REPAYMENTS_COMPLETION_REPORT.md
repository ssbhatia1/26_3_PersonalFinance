# Loans and Loan Repayments: Implementation and Verification

**Assessment date:** 2026-12-17  
**Scope:** Existing Flutter/SQLite and Spring Boot/PostgreSQL loan workflows  
**Status:** Core loan and repayment flows improved and locally tested; full acceptance criteria are not yet met.

## Existing implementation found

- Flutter already had a loan list, create/edit form, repayment dialog, Riverpod provider, SQLite loan and repayment tables, and an estimated reducing-balance EMI calculation.
- Spring already exposed authenticated loan CRUD and summary endpoints, repayment CRUD and summary endpoints, owner-scoped services, loan/account locking, ledger transaction integration, and repayment idempotency receipts.
- Existing PostgreSQL Flyway schema already contained loan and repayment tables. No Flyway migration was needed; V1 and V2 were not modified.
- Existing repayment writes were transactional on the backend. Flutter's earlier writes were split across separate database transactions, so loan balance, account balance, and repayment history could diverge on failure.

## Changes made

- Made Flutter loan creation and optional disbursement a single SQLite transaction. Borrowed loans post income; lent loans post expense. Account balance changes go through the existing transaction repository.
- Made Flutter repayment, its ledger transaction, outstanding-principal update, and repayment history insertion atomic. A repayment posts one full-amount transaction; the entered interest portion is recorded separately and only principal reduces outstanding principal.
- Added stable repayment idempotency keys in the UI and SQLite storage. A replay with the same payload is a no-op; reusing the key for different details is rejected.
- Added SQLite V13 with an optional idempotency key column and a partial unique index. Existing repayment rows remain intact.
- Rejected overpayment, negative/non-finite values, currency mismatch, and payment accounts that do not share the loan account's owner. Deletion is refused after repayment or disbursement history exists.
- Restricted loan edits to metadata rather than ledger-managed account, type, principal, and balance. Corrected the edit form to call the update method. Added form-level saving/error handling and delete confirmation.
- Added optional backend disbursement posting through the existing `TransactionService`, inside the loan creation transaction. The request field is optional, preserving existing clients' no-disbursement behavior.
- Backend loan updates cannot reopen a closed loan and cannot change loan type after financial transactions exist. Deletion refuses loans with repayment or disbursement history.
- Fixed backend repayment idempotency to recheck the receipt after acquiring the loan lock, covering concurrent same-key requests that both missed the initial lookup.

## Current behavior and boundaries

### Calculations

- Backend loan and repayment amounts use integer minor units and account currency. The local loan repository rounds to the currency's configured minor-unit precision before applying ledger amounts, but the existing SQLite loan tables store major-unit values as SQLite numeric/REAL fields. This does not establish decimal-safe storage for every local loan value.
- The Flutter model estimates fixed monthly reducing-balance EMI using the standard formula; zero interest uses principal divided by term. A user-entered EMI takes precedence. This estimate is not a generated amortization schedule and is not used to silently recalculate historical repayments.
- Repayment principal is `total payment - entered interest`. Only principal reduces outstanding principal; interest affects the account ledger total and is retained in repayment history.
- Flat-interest, interest-only, variable-rate recalculation, and final-installment amortization are not implemented as distinct calculation modes.

### Schedules and status

- The current UI can optionally create a generic monthly recurring transaction using the EMI amount. It is not a loan-linked installment schedule: generated occurrences do not create loan repayment rows or reduce loan principal. Consequently, reliable upcoming/paid/missed/overdue installment tracking and automatic loan closure from a schedule are not implemented. Treat this recurring option as a generic transaction reminder/posting, not as a validated loan amortization schedule.
- Loan overdue currently derives from maturity date and outstanding principal, rather than missed installment dates.
- Account-balance changes are routed through the existing transaction service/repository and tested locally for loan disbursement and repayment directions.

### APIs and ownership

- Existing endpoints remain under `/api/v1/loans` and `/api/v1/loans/{loanId}/repayments`; creation of repayments requires `X-Idempotency-Key`.
- Backend ownership comes from the authenticated principal and owner-scoped account/loan lookups. Clients do not submit the owner as authority.
- PostgreSQL API behavior, actual database rollback, HTTP authorization, and cross-user access were not verified in this run because Testcontainers could not find Docker and no approved disposable PostgreSQL test database was available. Mock-based service tests are not PostgreSQL evidence.
- Flutter loans currently persist locally; end-to-end loan synchronization to the backend was not verified. Do not assume SQLite and PostgreSQL loan records synchronize or reconcile automatically.

## Verification results

| Check | Result |
|---|---|
| `flutter test --no-pub --concurrency=1 test/loan_repository_test.dart` | Passed: 4 tests, 0 failures. Covered borrowed/lent disbursement balance direction, one-transaction repayment, principal/interest accounting, same-key replay, changed-payload rejection, closure, overpayment rollback, and safe delete refusal. |
| `dart format --output=none --set-exit-if-changed` on the edited loan, transaction, sync, database, and test Dart files | Passed: no formatting changes required. |
| `mvn -f backend/pom.xml '-Dtest=LoanServiceTest,LoanRepaymentServiceTest,LoanApiIntegrationTest,LoanRepaymentApiIntegrationTest' clean test` | Build success. 13 tests reported: 8 passed, 0 failed/errors, 5 PostgreSQL/Testcontainers API tests skipped because Docker was unavailable. A clean compile of 268 production and 30 test source files completed. |
| `flutter analyze` | Blocked: produced no output and remained running for about one minute; interrupted. No analyzer result is claimed. |
| PostgreSQL-backed tests | Not run successfully; five Testcontainers tests were skipped. No development database was used for destructive test setup. |
| App restart persistence / interactive Flutter UI / true concurrent database requests | Not verified in this run. |

## Files changed for this task

- Backend: `CreateLoanRequest.java`, `LoanRepaymentRepository.java`, `LoanService.java`, `TransactionRepository.java`, `LoanServiceTest.java`.
- Flutter: `app_database.dart`, `database_migrations.dart`, `sync_outbox_repository.dart`, `loan_repository.dart`, `loan_provider.dart`, `loans_screen.dart`, `loan_form_dialog.dart`, `loan_repayment_dialog.dart`, `transaction_repository.dart`.
- Added `frontend/test/loan_repository_test.dart`.

These files already contained unrelated user changes before or during this task. The workspace has many other modified and untracked files outside this task; they were left in place. No commit or push was performed.

## Readiness assessment

The core local loan creation, disbursement, repayment, ledger balance effect, idempotent retry, and safe deletion flows are **functionally implemented and locally tested**. Backend service changes compile and focused service tests pass. The module is **not yet verified end to end** and is not production-ready: PostgreSQL API tests, local restart checks, app-level/offline UI checks, concurrent execution verification, and analyzer results remain unavailable. A true loan-linked installment schedule and complete cross-device loan synchronization are also outstanding.
