# 01 - System Architecture Document

| Metadata | Details |
|---|---|
| **Document ID** | ARCH-001 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Version** | 1.0 |
| **Document Status** | Complete (Static Inspection) |
| **Review Status** | Pending Stakeholder Review |
| **Repository Branch** | `trupti` |
| **Architecture Paradigm** | Local-First Flutter Application (Riverpod + SQLite) |

---

## 1. Purpose and Scope

This document defines the canonical system architecture of the **Personal Finance Management System** (`personal_finance`, declared version `1.0.0+1` in `pubspec.yaml`). It separates:

1. **Current Verified Architecture**: Inspected directly from the Flutter/Dart source tree (`lib/`), platform configurations, and dependencies.
2. **Planned Future Architecture**: Optional multi-device synchronization capabilities preserved as roadmap design without claiming implementation.

### Implementation Status Convention

Throughout this documentation suite, the following status labels are used consistently:

| Status | Meaning |
|---|---|
| `IMPLEMENTED` | Source code and wiring exist in the repository. |
| `PARTIALLY IMPLEMENTED` | Core code exists, but gaps, omissions, or incomplete wiring remain. |
| `PLANNED` | Documented target capability for future development; not present in source. |
| `NOT IMPLEMENTED` | Required or documented capability absent from the inspected source code. |
| `NEEDS VERIFICATION` | Source exists, but build, runtime, or test execution was not verified in this environment. |
| `NOT APPLICABLE` | Does not apply to the current local-first architecture. |

---

## 2. Architecture Overview

The application is a **local-first, offline-capable personal finance ledger** built in Flutter and Dart. All financial workflows—account management, income/expense/transfer ledger entries, budgets, recurring schedules, loans and repayments, investments, financial goals, reports, and JSON/CSV/PDF exports—operate directly against an on-device **SQLite** database (`personal_finance_app.db`).

Static inspection of `pubspec.yaml` and `lib/` confirms **zero network clients, zero backend endpoints, zero cloud SDKs, and zero third-party banking integrations**.

---

## 3. Core Architectural Principles

1. **Local-First Operational Store**: SQLite (`AppDatabase`) is the single source of truth on the device.
2. **Zero Mandatory Connectivity**: All implemented financial workflows operate offline without internet access.
3. **Layered Separation**: UI widgets (`lib/ui/`) interact with Riverpod notifiers/providers (`lib/providers/`), which delegate persistence and accounting math to repositories (`lib/data/repositories/`).
4. **Accounting Consistency**: Balance-mutating transaction operations (`createTransaction`, `updateTransaction`, `deleteTransaction`) execute inside SQLite transactions (`db.transaction`) with reversal and audit logging.
5. **Optional Future Sync**: Any future multi-device synchronization must remain opt-in, preserve offline operation, prevent duplicate writes, and enforce strict user isolation.
6. **Evidence-Based Claims**: No external service, runtime test pass, or platform support is claimed without direct evidence.

---

## 4. Layered Architecture

```mermaid
flowchart TD
    User["User (Mobile / Desktop)"] --> UI["Presentation Layer (lib/ui/, lib/core/widgets/)"]
    UI --> Providers["State Management Layer (lib/providers/ - Riverpod Notifier & FutureProvider)"]
    Providers --> Repos["Repository Layer (lib/data/repositories/)"]
    Repos --> Models["Domain & Data Models (lib/data/models/)"]
    Repos --> CoreDB["Database Manager (lib/core/database/AppDatabase)"]
    CoreDB --> SQLite[("Local SQLite (sqflite / sqflite_common_ffi)")]
    Repos --> FS["Local File System (Attachments, JSON Backup, CSV, PDF)"]
    AuthRepo["AuthRepository"] --> Prefs["SharedPreferences (app_session_token)"]
    Repos --> Crypto["Core Security Helpers (lib/core/security/CryptoUtils)"]
```

### Layer Responsibilities and Status

| Layer | Directory / Key Files | Responsibility | Status |
|---|---|---|---|
| **Entry & Bootstrap** | `lib/main.dart`, `lib/ui/splash/splash_screen.dart` | Initializes Flutter bindings, opens SQLite, runs `cleanUntokenizedData()`, wraps app in `ProviderScope`, routes via `AppEntryGate`. | `IMPLEMENTED` |
| **Presentation (UI)** | `lib/ui/*`, `lib/core/widgets/responsive_scaffold.dart`, `lib/core/constants/*` | Responsive mobile (`NavigationBar`) and desktop (`NavigationRail`, width >= 900px) views, forms, dialogs, `fl_chart` visualizations. | `IMPLEMENTED` |
| **State Management** | `lib/providers/*.dart` (15 files) | Riverpod `NotifierProvider`, `Provider`, and `FutureProvider` state containers coordinating UI refreshes and cross-module reloads. | `IMPLEMENTED` |
| **Repository Layer** | `lib/data/repositories/*.dart` (11 files) | SQLite queries, accounting delta logic, recurring execution, loan repayment splitting, attachment file management, CSV/JSON backup & restore. | `IMPLEMENTED` |
| **Models** | `lib/data/models/*.dart` (17 files) | Immutable Dart data classes with `toMap()`/`fromMap()` serialization and computed domain helpers. | `IMPLEMENTED` |
| **Core Infrastructure** | `lib/core/database/*`, `lib/core/security/*`, `lib/core/utils/*` | SQLite lifecycle, table DDL, seed data, SHA-256 hashing/tokenization, PDF export, currency/date formatting, OS file launcher. | `IMPLEMENTED` |
| **Sync & Outbox Engine** | None in `lib/` | Offline mutation queue, revision tracking, connectivity listener, push/pull coordinator. | `NOT IMPLEMENTED` / `PLANNED` |
| **Backend & Cloud API** | None in repository | Remote REST API, JWT/OAuth identity provider, PostgreSQL store, private object storage. | `NOT IMPLEMENTED` / `PLANNED` |

---

## 5. Technology Stack

### Verified Dependencies (`pubspec.yaml` and `pubspec.lock`)

| Category | Technology / Package | Declared Constraint | Actual Usage in `lib/` | Status |
|---|---|---|---|---|
| **Framework** | Flutter SDK | SDK | Cross-platform UI framework | `IMPLEMENTED` |
| **Language** | Dart SDK | `^3.12.2` | Application and test language | `IMPLEMENTED` |
| **State Management** | `flutter_riverpod` | `^3.4.3` | `NotifierProvider`, `Provider`, `FutureProvider`, `ProviderScope` | `IMPLEMENTED` |
| **Local Database** | `sqflite` | `^2.4.3` | SQLite access on mobile and shared API | `IMPLEMENTED` |
| **Desktop SQLite** | `sqflite_common_ffi` | `^2.4.2+1` | FFI SQLite initialization on Windows, Linux, macOS | `IMPLEMENTED` |
| **Storage Paths** | `path_provider`, `path` | `^2.1.6`, `^1.9.1` | Documents/downloads paths and cross-platform path joining | `IMPLEMENTED` |
| **Charts** | `fl_chart` | `^1.2.0` | Line, bar, area, and pie/donut charts in Dashboard, Accounts, Goals, Investments, Reports | `IMPLEMENTED` |
| **Formatting** | `intl` | `^0.20.3` | Currency and date formatting | `IMPLEMENTED` |
| **Identifiers** | `uuid` | `^4.6.0` | UUID v4 generation for entities and audit logs | `IMPLEMENTED` |
| **Cryptography** | `crypto` | `^3.0.7` | Multi-round SHA-256 password hashing, attachment SHA-256 checksums, tokenization hashes | `IMPLEMENTED` |
| **Preferences** | `shared_preferences` | `^2.5.5` | Stores `app_session_token` for local session restoration | `IMPLEMENTED` |
| **Data Export** | `csv`, `pdf` | `^8.0.0`, `^3.11.1` | CSV transaction export/import and multi-page A4 PDF statement generation | `IMPLEMENTED` |
| **File Handling** | `file_picker` | `^12.2.0` | Picking attachments, CSV/JSON files, and save-file dialogs | `IMPLEMENTED` |
| **Linting & Tests** | `flutter_lints`, `flutter_test` | `^6.0.0`, SDK | Static analysis rules and unit/widget test suite | `NEEDS VERIFICATION` |

### Absent / Unverified Technologies (Compared to PRD/Feature Claims)

- **HTTP / Network Client**: No `http`, `dio`, or `dart:io` HTTP client usage exists.
- **Database Encryption (`sqlcipher_flutter_libs`)**: Not in `pubspec.yaml`; database is unencrypted plaintext SQLite.
- **Biometric / PIN (`local_auth`)**: Not in `pubspec.yaml`; no biometric or PIN lock exists in `lib/`.
- **Local Notifications (`flutter_local_notifications`) / Background Scheduler (`workmanager`)**: Not in `pubspec.yaml`; `ReminderNotifier` only saves preference flags in the `settings` table without OS-level notification scheduling.
- **Web SQLite Adapter**: `AppDatabase` imports `dart:io` and uses `sqflite_common_ffi`; Web compatibility is `NOT IMPLEMENTED` / unverified.

---

## 6. Component Responsibilities and Runtime Data Flow

### Startup & Navigation Gate (`lib/main.dart`)

1. `main()` awaits `AppDatabase.instance.database` and `AppDatabase.instance.cleanUntokenizedData()`.
2. `PersonalFinanceApp` watches `settingsProvider` for `themeMode` (default `ThemeMode.light`) and renders `AppEntryGate`.
3. `AppEntryGate` evaluates:
   - `!_splashCompleted` -> `SplashScreen` (default 2500ms animation while `onboardingProvider` and `authProvider` initialize)
   - `!onboardingState.hasSeenTutorial` -> `TutorialScreen`
   - `!authState.isAuthenticated` -> `AuthScreen` (Login / Register / Forgot Password / Reset Password / Load Backup)
   - Authenticated -> `ResponsiveScaffold` (10 modules: Dashboard, Accounts, Transactions, Budgets, Investments, Recurring, Loans & Debt, Goals, Reports, Settings)

### Local Persistence & Storage Topology

On desktop (Windows, Linux, macOS), `AppDatabase._getDatabasePath()` supports **portable mode** (storing `personal_finance_app.db` in the executable directory or `data/` subfolder when portable markers exist or when not running from system directories like `Program Files`, `/usr`, `/bin`, `/opt`), migrating from `getApplicationDocumentsDirectory()` if present. On mobile or system-installed desktop builds, it defaults to `getApplicationDocumentsDirectory()/personal_finance_app.db`.

Attachments are copied via `AttachmentRepository.copyAndSaveAttachment()` into `<dbDir>/attachments/transactions/<transactionId>/`.

---

## 7. Future Architecture Direction (Multi-Device Sync) — `PLANNED`

To satisfy the product architecture requirement for **optional same-user multi-device synchronization** while preserving local-first behavior:

```mermaid
flowchart LR
    subgraph Device["Client Device (Offline-First)"]
        UI2["Flutter UI"] --> Repo2["Repositories"]
        Repo2 --> LocalDB[("Local SQLite + sync_outbox")]
        SyncCoord["Sync Coordinator (PLANNED)"] <--> LocalDB
    end
    subgraph Cloud["Optional Cloud Backend (PLANNED)"]
        API["HTTPS REST API"] --> AuthSvc["Auth & Device Service"]
        API --> SyncSvc["Idempotent Sync Service"]
        SyncSvc --> CloudDB[("PostgreSQL (Owner-Isolated)")]
        API --> ObjStore[("Private Object Storage (Attachments)")]
    end
    SyncCoord <-->|"HTTPS + Bearer JWT"| API
```

Key architectural constraints for future implementation (refer to [06_Offline_Synchronization_Documentation.md](06_Offline_Synchronization_Documentation.md) and [04_API_Documentation_OpenAPI.md](04_API_Documentation_OpenAPI.md)):

- **Local SQLite stays operational**: Reads and writes always commit locally first; sync runs asynchronously.
- **Transactional Outbox**: Record mutations and outbox queue entries must commit in the same SQLite transaction.
- **Idempotency & Conflict Safety**: Operations carry `operation_id` UUIDs and `server_revision` checks; financial records use tombstones (`deleted_at`) rather than hard deletes.
- **Attachment Portability**: Local file paths must be paired with private object storage upload/download keys.

---

## 8. Architectural Limitations and Risks

| ID | Risk / Limitation | Evidence | Impact | Status |
|---|---|---|---|---|
| **AUD-01** | Destructive startup cleanup | `lib/main.dart`, `AppDatabase.cleanUntokenizedData()` | Permanently deletes accounts lacking `account_token` and cascades deletion to transactions, loans, investments, and adjustments on every database open. | `IMPLEMENTED` (Risk) |
| **AUD-02** | Inconsistent multi-user isolation | `database_tables.dart`, `BudgetRepository`, `TransactionRepository.getAccountFlowSummary`, `ReportsScreen` | `budgets` table lacks `user_id`; several report and recurring queries omit `userId` filtering. | `PARTIALLY IMPLEMENTED` |
| **AUD-03** | Floating-point monetary storage | All models and SQLite `REAL` columns | `double` arithmetic can introduce rounding drift in balances, totals, and sync reconciliation. | `IMPLEMENTED` (Risk) |
| **AUD-04** | Unencrypted local SQLite & plain JSON backup | `AppDatabase`, `SettingsRepository.exportFullBackupJson()` | Financial ledger and `users` table (`password_hash`, `salt`, `reset_token`) are stored/exported unencrypted. | `IMPLEMENTED` (Risk) |
| **AUD-05** | Web & notification gaps | `AppDatabase` (`dart:io`), `pubspec.yaml`, `ReminderNotifier` | Web target is incompatible with current `dart:io`/FFI DB code; daily reminders have no OS scheduler. | `NOT IMPLEMENTED` |
| **AUD-06** | Unverified runtime execution | Local workspace lacks Flutter/Dart CLI | `flutter analyze` and `flutter test` could not be executed in this audit environment. | `NEEDS VERIFICATION` |

---

## 9. Related Documents

- [02 - Technical Design Document](02_Technical_Design_Document.md)
- [03 - Database Documentation & ER Diagram](03_Database_Documentation_ER_Diagram.md)
- [04 - API Documentation](04_API_Documentation_OpenAPI.md)
- [06 - Offline Synchronization Documentation](06_Offline_Synchronization_Documentation.md)
- [07 - Security & RBAC Documentation](07_Security_RBAC_Documentation.md)
- Reference: [01_Repository_Analysis.md](01_Repository_Analysis.md), [03_System_Architecture.md](03_System_Architecture.md)
