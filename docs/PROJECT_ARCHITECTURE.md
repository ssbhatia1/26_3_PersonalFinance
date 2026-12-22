# Project Architecture Documentation

| Metadata | Details |
|---|---|
| **Document ID** | ARC-002 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Repository** | `26_3_PersonalFinance` (Branch: `trupti`) |
| **Architecture Style** | Local-First Flutter + Spring Boot/PostgreSQL Sync |
| **Remote Backend** | Partially Implemented (auth/profile/device/audit APIs and PostgreSQL schema; financial sync handlers/client coordinator are missing) |
| **Visual Diagrams** | [APPLICATION_ARCHITECTURE.mmd](diagrams/APPLICATION_ARCHITECTURE.mmd) · [APPLICATION_ARCHITECTURE.svg](diagrams/APPLICATION_ARCHITECTURE.svg) |

---

## 1. Architecture Overview

`personal_finance` (`1.0.0+1`) is an offline-first personal finance application built in **Flutter/Dart** using **Riverpod v3** (`flutter_riverpod`) for state management and **SQLite** (`sqflite` / `sqflite_common_ffi`) for on-device relational persistence. The required connected mode synchronizes local data with a **Spring Boot** backend and **PostgreSQL**; sync is not yet functional end to end.

- All financial workflows—accounts, transactions, transfers, budgets, recurring payments, loans, investments, goals, reports, and CSV/JSON/PDF exports—execute locally without internet connectivity.
- The repository includes backend authentication/profile/device/audit APIs and PostgreSQL schemas. Financial sync APIs and the Flutter sync client remain unimplemented; see [Offline Synchronization](06_Offline_Synchronization_Documentation.md) for the required integration work.

### Color Legend Used Across Visuals

- **Blue**: Flutter UI, Riverpod state management, and domain models
- **Green**: SQLite database, repositories, and local device persistence
- **Purple**: Automated test suite (`test/`)
- **Orange**: Configuration, CI/CD workflows, security utilities, and platform runners
- **Dashed Gray**: Planned future components (`NOT IMPLEMENTED`)

---

## 2. Visual 1 — Flutter Project Structure

For the complete directory tree and module mapping, see [PROJECT_STRUCTURE.md](PROJECT_STRUCTURE.md) and [PROJECT_STRUCTURE.svg](diagrams/PROJECT_STRUCTURE.svg).

![Flutter Project Structure Diagram](diagrams/PROJECT_STRUCTURE.svg)

---

## 3. Visual 2 — Application Layer Architecture

![Application Layer Architecture Diagram](diagrams/APPLICATION_ARCHITECTURE.svg)

```mermaid
flowchart TD
    classDef app fill:#EFF6FF,stroke:#2563EB,stroke-width:1.5px,color:#1E3A8A
    classDef db fill:#ECFDF5,stroke:#10B981,stroke-width:1.5px,color:#065F46
    classDef cfg fill:#FFF7ED,stroke:#EA580C,stroke-width:1.5px,color:#9A3412
    classDef planned fill:#F8FAFC,stroke:#64748B,stroke-dasharray:5 5,color:#334155

    Entry["lib/main.dart -> AppEntryGate"]:::cfg --> UI["Presentation Layer (lib/ui/ - 52 Files)"]:::app
    UI --> State["State Layer (lib/providers/ - 15 Riverpod Files)"]:::app
    State --> Repos["Repository Layer (lib/data/repositories/ - 11 Files)"]:::db
    Repos --> Models["Domain Models (lib/data/models/ - 17 Files)"]:::app
    Repos --> AppDB["AppDatabase & DatabaseTables (lib/core/database/)"]:::db
    AppDB --> SQLite[("SQLite v11 (21 Tables, including sync account links and outbox/state)")]:::db
    Repos --> Prefs[("SharedPreferences (Session Token)")]:::db
    Repos --> FS[("Local File System (Attachments, CSV, JSON, PDF)")]:::db
    Repos -.->|"REQUIRED, NOT IMPLEMENTED"| FutureSync["Sync Coordinator → Backend API → PostgreSQL"]:::planned
```

---

## 4. Visual 3 — Database Architecture

The local database (`personal_finance_app.db`, schema version `9`) is managed by `AppDatabase` (`lib/core/database/app_database.dart`) and `DatabaseTables` (`lib/core/database/database_tables.dart`).

```mermaid
flowchart LR
    classDef db fill:#ECFDF5,stroke:#10B981,stroke-width:1.5px,color:#065F46
    classDef cfg fill:#FFF7ED,stroke:#EA580C,stroke-width:1.5px,color:#9A3412

    AppInit["AppDatabase.database"]:::cfg --> PlatformCheck{"Desktop OS (Win/Linux/Mac)?"}:::cfg
    PlatformCheck -- "Yes" --> FFI["sqfliteFfiInit() + databaseFactoryFfi"]:::db
    PlatformCheck -- "No (Mobile)" --> Native["sqflite native openDatabase()"]:::db
    FFI --> PathRes["_getDatabasePath(): Portable (.portable / data/) or Documents"]:::db
    Native --> PathRes
    PathRes --> Config["onConfigure: PRAGMA foreign_keys = ON"]:::cfg
    Config --> Schema["21 Tables + Indexes + SeedData"]:::db

    subgraph Domains["SQLite Tables by Functional Domain"]
        ID["Identity: users, user_sessions, sensitive_tokens"]:::db
        CoreLedg["Ledger: accounts, categories, transactions, account_adjustments, attachments"]:::db
        Planning["Planning: budgets, recurring_transactions, payment_records, financial_goals"]:::db
        Portfolio["Obligations & Assets: loans, loan_repayments, investments"]:::db
        Sys["System: audit_logs, settings"]:::db
        Sync["Synchronization: devices, sync_outbox, sync_state"]:::db
    end

    Schema --> Domains
```

Key database facts verified in source:
- **Foreign Keys**: Enabled in normal disk `openDatabase` via `onConfigure`, omitted in `AppDatabase.inMemory()` for tests, and temporarily toggled `OFF` during `SettingsRepository.importBackupJson()`.
- **Startup Lifecycle**: `onCreate`, `onUpgrade`, and `onOpen` all execute `_upgradeSchema()`, `_createTables()`, and `cleanUntokenizedData()`; `onUpgrade` and `onOpen` also execute `_ensureDemoUser()`.
- **Encryption Status**: Plaintext SQLite (`sqlcipher_flutter_libs` is not installed).

---

## 5. Visual 4 — Riverpod and Repository Data Flow

```mermaid
sequenceDiagram
    participant Widget as Flutter Widget (lib/ui/)
    participant Notifier as Riverpod Notifier (lib/providers/)
    participant DI as database_provider.dart
    participant Repo as Repository (lib/data/repositories/)
    participant DB as AppDatabase (SQLite)

    Widget->>Notifier: User Action (e.g. createTransaction / adjustBalance)
    Notifier->>DI: ref.read(transactionRepositoryProvider)
    DI-->>Notifier: TransactionRepository(AppDatabase.instance)
    Notifier->>Repo: createTransaction(tx)
    Repo->>Repo: _validateTransaction(tx)
    Repo->>DB: db.transaction() -> Update accounts + Sync goals + Insert tx + Insert audit_logs
    DB-->>Repo: Commit OK
    Repo-->>Notifier: Return TransactionModel
    Notifier->>Notifier: ref.invalidate(allTransactionsProvider) & reload Account/Goal/Budget states
    Notifier-->>Widget: Emit updated state -> Rebuild UI
```

### Cross-Provider Reactivity Highlights

- `authProvider` triggers `_syncUserFinancialData(user)` on login/restore and `_resetFinancialData()` on logout across `accountProvider`, `transactionProvider`, `recurringProvider`, `budgetProvider`, `loanProvider`, `goalProvider`, and `investmentProvider`.
- `budgetProvider` uses `ref.listen(transactionProvider, ...)` to automatically recompute budget utilization when transactions change.
- `TransactionNotifier` explicitly refreshes `accountProvider` and `goalProvider` after every create, update, or delete.

---

## 6. Visual 5 — Platform Support Structure

```mermaid
flowchart TD
    classDef app fill:#EFF6FF,stroke:#2563EB,stroke-width:1.5px,color:#1E3A8A
    classDef db fill:#ECFDF5,stroke:#10B981,stroke-width:1.5px,color:#065F46
    classDef cfg fill:#FFF7ED,stroke:#EA580C,stroke-width:1.5px,color:#9A3412
    classDef blocked fill:#FEF2F2,stroke:#DC2626,stroke-dasharray:5 5,color:#991B1B

    Shared["Shared Flutter/Dart Codebase (lib/)"]:::app

    Shared --> Win["windows/ -> C++ Runner + Inno Setup (setup.iss) + Portable ZIP"]:::cfg
    Shared --> Lin["linux/ -> GTK Runner + build_deb.sh (.deb & .zip/.tar.gz)"]:::cfg
    Shared --> Mac["macos/ -> Xcode Runner + build_dmg.sh (.dmg & .zip)"]:::cfg
    Shared --> And["android/ -> Gradle Kotlin Runner (.apk - Debug Signed in gradle)"]:::cfg
    Shared --> iOS["ios/ -> Xcode Swift Runner (.ipa - Unsigned in CI)"]:::cfg
    Shared --> Web["web/ -> HTML/Manifest Shell (Incompatible with dart:io SQLite)"]:::blocked

    Win --> DesktopDB["sqflite_common_ffi + Portable/Documents DB"]:::db
    Lin --> DesktopDB
    Mac --> DesktopDB
    And --> MobileDB["sqflite Native SQLite + Documents DB"]:::db
    iOS --> MobileDB
```

| Platform | Runner Exists | CI Build Job (`release.yml`) | SQLite Adapter | Current Readiness |
|---|---|---|---|---|
| Windows (`x64`) | Yes | `build-windows` (`.exe` + `.zip`) | `sqflite_common_ffi` | `NEEDS VERIFICATION` |
| Linux (`x64`) | Yes | `build-linux` (`.deb` + `.zip`/`.tar.gz`) | `sqflite_common_ffi` | `NEEDS VERIFICATION` |
| macOS | Yes | `build-macos` (`.dmg` + `.zip`) | `sqflite_common_ffi` | `NEEDS VERIFICATION` (unsigned) |
| Android | Yes | `build-android` (`.apk`) | `sqflite` | `NEEDS VERIFICATION` (debug signing in `build.gradle.kts`) |
| iOS | Yes | `build-ios` (`.ipa`) | `sqflite` | `NEEDS VERIFICATION` (`--no-codesign`) |
| Web | Yes | None | None (`dart:io` incompatible) | `NOT IMPLEMENTED` |

---

## 7. Related Documents

- [Project Structure Documentation](PROJECT_STRUCTURE.md)
- [Git Branching Strategy](GIT_BRANCHING_STRATEGY.md)
- [01 - System Architecture Document](01_System_Architecture_Document.md)
- [03 - Database Documentation & ER Diagram](03_Database_Documentation_ER_Diagram.md)
- [09 - Production Deployment Guide](09_Production_Deployment_Guide.md)
