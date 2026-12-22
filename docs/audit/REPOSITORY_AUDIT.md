# Repository Audit

**Audit date:** 2026-12-09
**Branch:** `trupti`
**HEAD:** `afe5bbb` — `chore: organize modular frontend backend project structure`
**Working tree at audit start/end:** clean

## 1. Git and Repository

- Git history inspected for 12 recent commits and all local/remote branch pointers.
- `master` points to `c1fa16a`; `trupti` is one local branch ahead of the visible remote trunk with 3 commits:
  - `18dd7fc` documentation/run guide
  - `4306988` complete documentation and structure
  - `afe5bbb` modular frontend/backend organization
- No source, schema, dependency, or Git-history changes were made during the audit.
- Running `flutter pub get` changed generated package-resolution state only; no tracked application source was changed.

## 2. Application Structure

### Frontend

- Flutter/Dart cross-platform application in `frontend/`.
- Riverpod v3 feature providers, repositories, models, presentation screens, and widgets.
- SQLite primary storage using `sqflite`/`sqflite_common_ffi` and `SharedPreferences` for session/settings.
- Feature modules:
  - authentication, profile, dashboard, accounts, transactions, categories
  - budgets, recurring_transactions, loans, financial_goals, investments
  - reports, attachments, backup_restore, settings
- Platform folders exist for Android, iOS, web, Windows, Linux, and macOS.

### Backend

- Java 21 / Spring Boot 3.3.4 / Maven application in `backend/`.
- Dependencies include Web, Security, JPA, Validation, PostgreSQL, and test support.
- Java package folders exist for 15 feature areas, but most feature packages contain only `package-info.java` placeholder files.
- PostgreSQL is configured only through environment variables and JPA `ddl-auto=validate`.
- No migration SQL or JPA entity/repository/controller implementation exists for financial APIs.

## 3. Architecture

The frontend follows a mostly feature-oriented MVVM/repository pattern:

- `View/Screens/Widgets -> Riverpod Notifiers -> Repositories -> AppDatabase`
- Shared Riverpod repository providers are registered in `shared/providers/database_provider.dart`.
- Database bootstrap and migration behavior is centralized in `AppDatabase`.

This is functional for a local-only app, but it is not yet a strict architecture:

- Some presentation/report code bypasses notifiers and performs repository/database queries directly.
- Multi-user isolation is inconsistent across repositories and reports.
- Cross-feature operations are embedded in repositories rather than a shared accounting service.
- The backend package layout does not currently align to working frontend feature behavior.

## 4. Implemented Frontend Features

- Splash, tutorial, local registration/login, profile editing, 30-day session restoration.
- Responsive dashboard and accounting KPIs.
- Account CRUD, soft deletion, account adjustment, account detail views.
- Income, expense, transfer, and adjustment transaction persistence with balance updates.
- Categories and default category seed data.
- Budgets, spending progress, budget history, and strategy helpers.
- Recurring schedules, due catch-up, flexible payments, skip/fail/undo.
- Loans, principal/interest repayment records, and repayment history.
- Investments, expected return, P/L, maturity, and CAGR calculations.
- Financial goals and account-linked synchronization.
- Reports, charts, CSV export/import, JSON backup/restore, and PDF statement export.
- Attachments with local file storage and SHA-256 checksums.
- Theming and mobile/desktop navigation.

## 5. SQLite Database

- Logical database version: 9.
- 17 application tables plus 20 documented index definitions.
- Foreign keys are enabled on the production database path.
- Migrations are cumulative `_upgradeSchema()` calls rather than discrete, versioned migration scripts.
- Tables include users, sessions, accounts, categories, transactions, budgets, recurring transactions, loans, loan repayments, goals, audit logs, settings, sensitive tokens, attachments, payment records, investments, and account adjustments.

## 6. Authentication and Security

- 30-day local session is stored in `SharedPreferences` and mirrored in SQLite.
- Passwords use a salted custom 1000-round SHA-256 routine.
- Demo credentials `demouser` / `demo123` are ensured on database open.
- Password-reset codes are generated locally and exposed by the UI.
- The SQLite database is not encrypted.
- PIN, biometric lock, inactivity timeout, and secure backup encryption are absent.

## 7. Backup and Offline Behavior

- Core workflows are local/offline.
- JSON and CSV export/import are implemented.
- PDF statement export is implemented.
- Physical attachment files are not included in JSON backups.
- JSON restore is transactional at the SQLite transaction level but disables foreign-key enforcement while importing.
- Restore does not clear/reconcile the destination database and uses replacement/insertion semantics.
- No sync-outbox implementation exists in the frontend.

## 8. API, Synchronization, and Cloud

- No implemented Spring REST financial endpoints.
- No PostgreSQL entities or JPA repositories.
- No synchronization client/service in Flutter.
- Backend security is a placeholder permitting `/api/v1/auth/**` and otherwise requiring authentication, but no authentication mechanism is implemented.

## 9. Tests and CI/CD

- 20 Flutter test files and 124 static `test()`/`testWidgets()` declarations.
- Flutter static analysis: 11 warnings; 11 issues found; exit status 2 with `--fatal-warnings`.
- Backend Maven test: 3 tests, 0 failures, 0 errors.
- Flutter suite was executed; an expanded run was still active and later stopped, with 111 tests passing and 10 failures observed at 36 seconds.
- No coverage, benchmark, or migration execution evidence was produced.
- `.github/workflows/validate.yml` does not run Flutter tests.
- `.github/workflows/release.yml` defines multi-platform release packaging.
- Android signing configuration is not production signing; the audit environment does not verify platform builds.

## 10. Prioritized Roadmap

1. Stabilize data integrity: remove startup destructive cleanup, add FK constraints/CHECK constraints, and fix transaction, loan, and recurring atomicity.
2. Fix backup/restore: preserve real relationships, do not export credentials, bundle attachments or document loss, and restore atomically with integrity checks.
3. Replace weak authentication/security defaults: remove demo credentials, use PBKDF2/scrypt/Argon2, hash session tokens, remove UI reset-code exposure, and implement PIN/biometric policy.
4. Complete user isolation and add integer minor-unit money representation.
5. Repair failing Flutter tests and add migration, restore, isolation, and double-counting coverage.
6. Add tests to CI and establish migration/build baselines for every supported platform.
7. Implement only then optional backend synchronization, beginning with API contracts and PostgreSQL schema.
8. Add OS notifications and background recurring processing.
9. Implement reconciliation and remaining PRD features after core integrity is verified.
