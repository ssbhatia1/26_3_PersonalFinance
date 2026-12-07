# Phase 1 — Repository Analysis and Project Discovery

**Project:** Personal Finance Management System  
**Repository archive inspected:** `26_3_PersonalFinance.zip`  
**Analysis scope:** Static inspection of repository files, source code, configuration, tests, and existing project documents  
**Audit mode:** Documentation-only; no application source files were modified  
**Status:** Phase 1 discovery completed from the supplied archive; runtime verification remains pending

---

## 1. Executive summary

The supplied repository is a Flutter application named `personal_finance`, designed as an offline-first personal finance ledger. The visible architecture is a single Flutter client using Riverpod for state management and SQLite for local persistence. The repository contains feature screens, data models, repositories, providers, platform runner folders, automated tests, and GitHub Actions workflows.

The source tree supports a substantial set of finance-management capabilities: accounts, transactions, budgets, loans and repayments, investments, recurring payments, financial goals, reports, attachments, authentication, profile settings, and backup/export.

This is a **static repository discovery**, not a successful build, runtime test, penetration test, or production-readiness certification. Feature descriptions and walkthrough notes contain claims that must be checked against implementation and executed tests before they are treated as verified product behavior.

### Initial architecture statement

```mermaid
flowchart TD
    U[User] --> UI[Flutter UI screens]
    UI --> P[Riverpod providers]
    P --> R[Data repositories]
    R --> DB[(Local SQLite database)]
    R --> FS[Local file system / file picker]
    UI --> C[Core utilities, theme and widgets]
    DB --> M[Data models and table definitions]
```

No backend service, REST API server, cloud database, or bank integration was identified in the inspected application source. The product documentation also describes a local-first, zero-cloud-dependency design.

---

## 2. Repository inventory

### 2.1 Repository size and major folders

The archive contains **272 non-Git files**, including:

| Area | Inventory |
|---|---:|
| Dart files under `lib/` | 109 |
| Dart test files under `test/` | 20 |
| Platform folders | Android, iOS, Linux, macOS, Web, Windows |
| GitHub Actions workflows | 2 |
| Main project documents | `features.md`, `prd.md`, `implementation_plan.md`, `walkthrough.md`, `README.md` |

The archive includes `.git` metadata. Its checked-out `HEAD` points to local branch `trupti`; local `master` and `trupti` point to the same commit in this archive. The packed refs show `origin/master`. This describes the supplied archive only; it does not independently confirm the current state of the live remote repository.

### 2.2 Source layout

| Directory | Observed responsibility |
|---|---|
| `lib/main.dart` | Flutter entry point, database initialization, app entry gate |
| `lib/core/constants/` | Colors and app theme |
| `lib/core/database/` | SQLite initialization, table definitions, seed data |
| `lib/core/security/` | Password hashing, token generation, masking/tokenization helpers |
| `lib/core/utils/` | Currency/date formatting, file launching, PDF export |
| `lib/core/widgets/` | App logo, responsive scaffold, chart helper |
| `lib/data/models/` | Finance and identity model objects |
| `lib/data/repositories/` | SQLite-backed data access and business operations |
| `lib/providers/` | Riverpod state and application orchestration |
| `lib/ui/` | Screens, dialogs, and feature widgets |
| `test/` | Unit, repository/integration-style, and widget tests |
| `.github/workflows/` | Manual validation and release automation |

### 2.3 Platform folders

The repository contains Flutter runner/configuration folders for Android, iOS, Linux, macOS, Web, and Windows. Presence of a platform folder is not proof that the complete app builds or runs on that platform.

The database code uses `sqflite` and initializes `sqflite_common_ffi` for Windows, Linux, and macOS. The database implementation also imports `dart:io` and uses platform APIs. Web compatibility is therefore **not established** by the inspected code and requires a dedicated build/runtime investigation.

---

## 3. Technology stack

### 3.1 Direct dependencies declared in `pubspec.yaml`

| Technology/package | Declared constraint | Purpose inferred from source/package role |
|---|---:|---|
| Flutter SDK | SDK dependency | UI and application framework |
| Dart SDK | `^3.12.2` | Application language/runtime |
| `flutter_riverpod` | `^3.4.3` | State management |
| `sqflite` | `^2.4.3` | SQLite database access |
| `sqflite_common_ffi` | `^2.4.2+1` | SQLite FFI for desktop |
| `path_provider` | `^2.1.6` | Platform storage directories |
| `path` | `^1.9.1` | File-system path operations |
| `fl_chart` | `^1.2.0` | Charts |
| `intl` | `^0.20.3` | Formatting/localization utilities |
| `uuid` | `^4.6.0` | Identifier generation |
| `csv` | `^8.0.0` | CSV parsing/export |
| `crypto` | `^3.0.7` | Cryptographic hash primitives |
| `file_picker` | `^12.2.0` | File selection/save workflows |
| `shared_preferences` | `^2.5.5` | Local preference/session-token persistence |
| `pdf` | `^3.11.1` | PDF generation |
| `flutter_lints` | `^6.0.0` | Static lint rules |
| `flutter_test` | SDK dependency | Flutter tests |

The lockfile resolves the principal packages to versions including Riverpod 3.4.3, sqflite 2.4.3, sqflite_common_ffi 2.4.2+1, path_provider 2.1.6, fl_chart 1.2.0, intl 0.20.3, uuid 4.6.0, csv 8.0.0, crypto 3.0.7, file_picker 12.2.0, shared_preferences 2.5.5, pdf 3.13.0, and flutter_lints 6.0.0.

**Not identified in the inspected direct dependencies:** an HTTP client, REST client generator, cloud SDK, bank aggregation SDK, biometric authentication plugin, or secure-storage plugin.

### 3.2 Configuration observations

- `pubspec.yaml` still has the default description: `A new Flutter project.`
- The Dart SDK constraint is `^3.12.2`; the developer machine's installed Flutter/Dart versions must be checked.
- `analysis_options.yaml` includes `flutter_lints/flutter.yaml`.
- The analyzer configuration suppresses selected diagnostics, including `deprecated_member_use`, `unnecessary_underscores`, and `use_build_context_synchronously`; `avoid_print` is disabled.
- `README.md` is still the default Flutter starter README and does not explain this product's architecture or setup.

---

## 4. Application startup and architecture

### 4.1 Startup flow observed in `lib/main.dart`

1. `WidgetsFlutterBinding.ensureInitialized()` is called.
2. `AppDatabase.instance.database` is awaited.
3. `AppDatabase.instance.cleanUntokenizedData()` is called.
4. The app is started inside a Riverpod `ProviderScope`.
5. `PersonalFinanceApp` configures the app title and light/dark themes.
6. `AppEntryGate` chooses the splash screen, onboarding tutorial, authentication screen, or main `ResponsiveScaffold` according to onboarding and authentication state.

### 4.2 Layering observed

The code is organized into UI, providers, repositories, models, and core infrastructure. This is a recognizable layered separation. The PRD names MVVM, but the exact formal MVVM boundaries and architecture rules have not yet been established by a complete dependency-direction review.

### 4.3 Database initialization

- Database schema version observed: **9**.
- SQLite foreign-key enforcement is enabled in the normal database `onConfigure` callback.
- Desktop FFI initialization is selected for Windows, Linux, and macOS.
- The database path resolver contains folder/portable-mode logic for desktop and uses the application documents directory as a fallback.
- The database open/create/upgrade path performs schema upgrade/table creation calls and cleanup/seed operations.
- `onOpen` also performs schema upgrade/table creation and cleanup operations.

The repeated schema calls and broad exception handling around schema statements should be reviewed during the database design and migration phase.

---

## 5. Module and code inventory

The source structure identifies the following functional areas. This is an inventory of source evidence, not a claim that every workflow is fully implemented or verified.

| Module | UI/source evidence | Data/provider evidence |
|---|---|---|
| Dashboard | `lib/ui/dashboard/` | Account, transaction, budget, investment, goal providers |
| Authentication | `lib/ui/auth/auth_screen.dart` | `auth_provider.dart`, `auth_repository.dart` |
| Onboarding and splash | `lib/ui/onboarding/`, `lib/ui/splash/` | `onboarding_provider.dart` |
| Accounts | `lib/ui/accounts/` | account model, repository, providers |
| Transactions and attachments | `lib/ui/transactions/` | transaction and attachment repositories/providers |
| Categories | `lib/ui/settings/categories_screen.dart` | category repository/provider |
| Budgets | `lib/ui/budgets/` | budget model, repository, provider |
| Loans and repayments | `lib/ui/loans/` | loan and loan repayment models/repository/provider |
| Investments | `lib/ui/investments/` | investment model/repository/provider |
| Recurring and scheduled payments | `lib/ui/recurring/` | recurring transaction and payment record models/repository/provider |
| Financial goals | `lib/ui/goals/` | goal model/repository/provider |
| Reports and analytics | `lib/ui/reports/` | report model and transaction repository queries |
| Settings and profile | `lib/ui/settings/` | settings repository/provider and auth/profile flows |
| Export and backup | settings dialogs and auth restore flow | settings repository/provider |
| Shared design system | `lib/core/constants/`, `lib/core/widgets/` | theme/settings providers |

The repository contains 17 model files, 11 repository files, and 15 provider files.

---

## 6. Database discovery

### 6.1 Entity/table inventory

The `DatabaseTables` definition declares **17 tables**:

1. `accounts`
2. `categories`
3. `transactions`
4. `budgets`
5. `recurring_transactions`
6. `loans`
7. `loan_repayments`
8. `financial_goals`
9. `audit_logs`
10. `settings`
11. `users`
12. `user_sessions`
13. `sensitive_tokens`
14. `attachments`
15. `payment_records`
16. `investments`
17. `account_adjustments`

The schema also declares indexes for transaction dates/accounts/types/categories, account types/users/tokens, user email/username, sessions, attachments, payment records, investments, and account adjustments.

### 6.2 Important schema observations

- `accounts` has a `user_id` foreign key to `users`.
- `transactions` references source/destination accounts and categories; the table definition does not contain a `user_id` column.
- Several other financial tables relate to accounts/categories/loans, rather than directly carrying a user ownership column.
- `users` stores email, username, full name, password hash, salt, reset token, reset-token expiry, and timestamps.
- `user_sessions` stores a session token, user ID, creation time, and expiry.
- `attachments` stores a local file path and metadata.
- The schema is created through SQL statements in `database_tables.dart`; incremental alterations and auxiliary table creation also appear in `app_database.dart`.

The complete column-by-column data dictionary, constraints, and ER diagram belong in Phase 3 and require a systematic schema review.

---

## 7. Authentication and security discovery

### 7.1 Implemented mechanisms visible in source

- Local registration and login using username/email and password.
- Password salt and hash fields in the users table.
- Session-token generation and local session persistence.
- Session restoration checks token presence and expiry.
- Logout deletes the current token from the session table and local preferences.
- Password reset token generation and expiry handling.
- Profile update and password-change repository operations.
- Account reference masking/tokenization helpers.
- SQLite foreign-key enforcement in the normal open path.

### 7.2 Security findings requiring priority review

| ID | Finding | Initial severity | Evidence and required follow-up |
|---|---|---|---|
| SEC-P1-01 | Password hashing uses a custom repeated SHA-256 construction with a default of 1,000 iterations. | High | `CryptoUtils.hashPassword`. Review migration to a password-specific KDF such as Argon2id, scrypt, or PBKDF2 with an appropriate work factor and constant-time verification. |
| SEC-P1-02 | Session token is stored in `SharedPreferences` and also stored as the token value in SQLite. | High | `AuthRepository`. Review secure platform storage, token exposure, session revocation, and device compromise assumptions. |
| SEC-P1-03 | Password-reset code is generated locally and returned from `requestPasswordReset`; provider/UI state exposes the returned code. | High | `AuthRepository`, `auth_provider`, `auth_screen`. This is not an independently verified email/SMS identity recovery flow. Clarify intended threat model and production behavior. |
| SEC-P1-04 | Full JSON backup includes user records. User rows include password hashes, salts, and reset-token fields. | High | `SettingsRepository.exportFullBackupJson`. Backup export must be treated as highly sensitive; assess encryption, credential exclusion, file permissions, and restore validation. |
| SEC-P1-05 | Startup cleanup deletes accounts whose `account_token` is null/empty and deletes related records. | High | `main.dart` and `AppDatabase.cleanUntokenizedData`, also called during database open. Confirm this cannot erase legitimate legacy/user records; define a safe migration instead of destructive cleanup on every open. |
| SEC-P2-01 | Feature documentation claims biometric/PIN lock and auto-timeout, but no biometric plugin or biometric implementation was found in the inspected source. | Medium | `features.md`, `pubspec.yaml`, and source search. Mark as unverified/planned unless implementation evidence is supplied. |
| SEC-P2-02 | Account ownership is represented on `accounts`, but transaction and multiple related tables do not carry a direct `user_id`. | Medium | `database_tables.dart`. Review repository scoping and cross-user data isolation for every query and backup/import path. |
| SEC-P2-03 | Broad catch-and-ignore behavior exists in database schema upgrade/creation and some authentication/provider paths. | Medium | `app_database.dart`, providers/repositories. Improve observability and fail safely on schema/data integrity errors. |

Severity is an initial engineering assessment, not a completed threat model or penetration-test result.

---

## 8. Feature documentation cross-check

`features.md` lists 14 high-level feature modules. Most have corresponding UI directories, providers, repositories, or model files. However, feature claims must be classified against implementation evidence and runtime verification.

Examples:

- **Reports breakdown enhancement:** `implementation_plan.md` describes income-category and account-flow breakdowns as proposed changes. The current `transaction_repository.dart` and `reports_screen.dart` contain `getCategoryIncomeSummary` and `getAccountFlowSummary`, so source evidence indicates those code paths now exist. Their runtime correctness still requires test execution.
- **Backup/restore:** `walkthrough.md` describes full JSON backup and restore. Corresponding export/import methods and UI references are present. The backup currently includes user rows, which creates the security concern recorded above.
- **Biometric/PIN/auto-timeout:** the feature directory describes these controls, but the inspected dependency list and Dart source do not establish biometric authentication or an inactivity timeout. These must not be documented as implemented without further evidence.
- **Web support:** a Web runner folder exists, and the feature document lists Web. The current SQLite/platform implementation does not establish a working Web database adapter.

The `walkthrough.md` reports a previous `flutter analyze` result of “No issues found,” but this is a claim in a project document. It is not a fresh verification run in this audit. The walkthrough also says tests were not repeatedly executed; therefore the present test status is **not verified**.

---

## 9. Test and quality inventory

There are 20 Dart test files containing approximately **124 test/testWidgets declarations** by static source count.

Coverage areas include:

- Accounting rules and balance impacts
- Account management and adjustments
- Attachments
- Authentication and tokenization
- Budgets
- Dashboard widgets
- Data export and backup/restore
- Goals
- Investments
- Models
- Reports and runway calculations
- Recurring/scheduled payments
- Onboarding and app entry flow

**Execution status:** Not run as part of this static discovery. Test declarations do not establish that tests currently pass.

### CI/CD observations

- `.github/workflows/validate.yml` is configured for `workflow_dispatch` (manual trigger), installs Flutter dependencies, and runs `dart analyze --fatal-warnings`. No automatic push/pull-request trigger is declared in that workflow.
- `.github/workflows/release.yml` supports manual dispatch, published GitHub releases, and version tags matching `v*`. It contains packaging/build jobs for desktop and mobile targets. Workflow configuration is not evidence that a release pipeline has succeeded.

---

## 10. Documentation gaps

| Document/area | Current state | Required work |
|---|---|---|
| `README.md` | Default Flutter starter content | Replace with product-specific overview and verified setup guide |
| `features.md` | Extensive feature catalogue | Add status labels and link claims to source/tests |
| `prd.md` | Detailed product requirements and target behavior | Add requirement IDs, priorities, acceptance criteria, and implementation status |
| `implementation_plan.md` | Focused reports enhancement plan | Reconcile proposed/completed work against current source |
| `walkthrough.md` | Narrative of selected changes | Preserve as change history; independently verify claims |
| `run.md` | Not present in supplied ZIP at time of inspection | Keep the separately prepared run guide in the project root and verify its commands on the developer machine |
| Architecture | No dedicated architecture document | Produce in Phase 3 after dependency and data-flow review |
| Database design | SQL schema exists, no dedicated data dictionary | Produce complete table/column/relationship documentation |
| API documentation | No backend/API server identified | Document as not applicable to current local-only architecture, unless hidden integrations are discovered |
| Security | No dedicated security architecture or threat model | Complete threat model, data classification, control review, and risk treatment |
| QA | Test files exist, but no current execution report | Execute once in a controlled environment and preserve actual output |
| Deployment/operations | Platform workflows exist | Verify platform builds, release artifacts, signing, backup/restore, and update procedures |

---

## 11. Phase 1 risks and unresolved decisions

### Risks to resolve before claiming production readiness

1. **Data-loss risk:** startup cleanup can delete accounts lacking account tokens and dependent financial records.
2. **Credential protection risk:** custom password hashing and local session-token storage need security review.
3. **Backup confidentiality risk:** full backup JSON includes credential-related user fields.
4. **Multi-user isolation risk:** ownership filtering must be audited across all financial repositories and export/restore operations.
5. **Platform compatibility risk:** Web support is claimed in product documentation but not established by the current SQLite/platform code.
6. **Migration reliability risk:** repeated schema alteration attempts and ignored exceptions may conceal incomplete migrations.
7. **Verification gap:** the current archive does not provide fresh, independently verified build/test results.

### Decisions requiring stakeholder confirmation

- Is the product intended to support multiple local user profiles on one device, or one local user only?
- Is Web a required target, or should the supported platform scope be limited to Android/iOS/Windows/macOS/Linux?
- Is password recovery intentionally offline/local, or is an authenticated external delivery mechanism expected?
- Should backup files contain identity credentials, and if so, what encryption/password-protection policy is required?
- What is the intended data migration policy for accounts without `account_token`?
- Are biometric lock, PIN lock, and inactivity timeout required for the first release, or are they future roadmap items?
- What is the required minimum supported OS/device matrix?

---

## 12. Phase 1 completion checklist

- [x] Inspected repository archive and major folder structure.
- [x] Identified application entry point and major architecture layers.
- [x] Identified direct technology dependencies and SDK constraint.
- [x] Inventoried feature modules, models, repositories, and providers.
- [x] Identified database tables and key relationships.
- [x] Reviewed authentication/session/password-reset code paths.
- [x] Reviewed test inventory and CI/release workflow configuration.
- [x] Compared feature documentation against selected source evidence.
- [x] Recorded initial risks, gaps, and stakeholder questions.
- [ ] Verify installed Flutter/Dart versions on the developer machine.
- [ ] Run and record `flutter pub get`, `flutter analyze`, and `flutter test` in the project environment.
- [ ] Verify platform builds on the target OS/device matrix.

**Phase 1 result:** Static repository discovery is complete for the supplied archive. Runtime and platform verification remain open. Proceed to Phase 2 only after the key product-scope decisions and verification constraints are confirmed.
