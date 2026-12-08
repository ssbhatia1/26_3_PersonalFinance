# Project Structure Documentation

| Metadata | Details |
|---|---|
| **Document ID** | STR-001 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Repository** | `26_3_PersonalFinance` (Branch: `trupti`) |
| **Architecture** | Local-First Flutter Client (Riverpod + SQLite) |
| **Backend Status** | **No backend repository or Spring Boot service exists** |
| **Visual Diagrams** | [PROJECT_STRUCTURE.mmd](diagrams/PROJECT_STRUCTURE.mmd) · [PROJECT_STRUCTURE.svg](diagrams/PROJECT_STRUCTURE.svg) |

---

## 1. Repository Scope Summary

Static inspection of `26_3_PersonalFinance` confirms a **single-client Flutter/Dart codebase** backed by local **SQLite** (`sqflite` and `sqflite_common_ffi`) and `SharedPreferences`:

- **Dart application files (`lib/`)**: **109 files**
- **Automated test files (`test/`)**: **20 files** (124 static `test()` / `testWidgets()` declarations)
- **Platform runner folders**: `android/`, `ios/`, `linux/`, `macos/`, `windows/`, `web/` *(Note: `web/` is not compatible with the current `dart:io` + FFI SQLite implementation)*
- **Separate `lib/services/` folder**: **None** — business/cryptographic/file operations reside inside `lib/data/repositories/`, `lib/core/security/`, and `lib/core/utils/`.
- **Backend / Sync API**: **None present** in this repository.

---

## 2. Visual Project Structure Overview

![Project Structure Diagram](diagrams/PROJECT_STRUCTURE.svg)

```mermaid
flowchart LR
    classDef app fill:#EFF6FF,stroke:#2563EB,stroke-width:1.5px,color:#1E3A8A
    classDef db fill:#ECFDF5,stroke:#10B981,stroke-width:1.5px,color:#065F46
    classDef test fill:#F5F3FF,stroke:#7C3AED,stroke-width:1.5px,color:#4C1D95
    classDef cfg fill:#FFF7ED,stroke:#EA580C,stroke-width:1.5px,color:#9A3412
    classDef planned fill:#F8FAFC,stroke:#64748B,stroke-dasharray:5 5,color:#334155

    Root["26_3_PersonalFinance (Root)"]:::cfg
    Root --> Config["Config & CI (.github, pubspec.yaml)"]:::cfg
    Root --> Assets["assets/images/ (4 Brand Logos)"]:::cfg
    Root --> Docs["docs/ & Root Markdown"]:::cfg
    Root --> Platforms["Platforms (android, ios, linux, macos, windows, web)"]:::cfg
    Root --> Lib["lib/ (109 Dart Files)"]:::app
    Root --> Tests["test/ (20 Test Files)"]:::test
    Root -.-> FutureBE["Backend Service (NOT PRESENT - Planned)"]:::planned

    Lib --> Main["main.dart"]:::app
    Lib --> UI["ui/ (52 Files)"]:::app
    Lib --> Prov["providers/ (15 Files)"]:::app
    Lib --> Core["core/ (13 Files)"]:::app
    Lib --> Data["data/ (28 Files)"]:::app
    Data --> Models["data/models/ (17 Models)"]:::app
    Data --> Repos["data/repositories/ (11 Repositories)"]:::db
    Core --> CoreDB["core/database/ (3 Files)"]:::db
    CoreDB --> SQLite[("SQLite v9 (17 Tables)")]:::db
```

---

## 3. Complete Annotated Directory Tree

```text
26_3_PersonalFinance/
├── .github/
│   └── workflows/
│       ├── release.yml                  # Manual/tag/release multi-platform build & GitHub Release workflow
│       └── validate.yml                 # Manual (workflow_dispatch) dart analyze --fatal-warnings check
├── .vscode/
│   └── settings.json                    # Editor CMake warning suppression
├── .gitignore                           # Ignores build/, .dart_tool/, *.db, *.sqlite*, keys/symbols
├── .metadata                            # Flutter project tracking metadata
├── analysis_options.yaml                # flutter_lints rules and diagnostic ignores
├── pubspec.yaml                         # Package manifest (personal_finance v1.0.0+1, Dart ^3.12.2)
├── pubspec.lock                         # Resolved dependency lockfile
├── README.md                            # Default Flutter starter README
├── prd.md                               # Product Requirements Document
├── features.md                          # Module-wise feature status catalog
├── run.md                               # Developer environment setup, test & run guide
├── implementation_plan.md               # Historical Reports Breakdown implementation plan
├── walkthrough.md                       # Historical change walkthrough
│
├── assets/
│   └── images/
│       ├── app_logo.jpg
│       ├── app_logo.png
│       ├── app_logo_clean.png
│       └── app_logo_emblem.png
│
├── lib/                                 # 109 Dart application source files
│   ├── main.dart                        # Entry point, SQLite init, PersonalFinanceApp, AppEntryGate
│   ├── core/                            # Shared infrastructure, DB engine, security, utils, UI shell
│   │   ├── constants/
│   │   │   ├── app_colors.dart          # Semantic brand & financial color palette
│   │   │   └── app_theme.dart           # Light & Dark Material ThemeData definitions
│   │   ├── database/
│   │   │   ├── app_database.dart        # SQLite singleton, desktop FFI, portable pathing, migrations, cleanup
│   │   │   ├── database_tables.dart     # DDL for 17 SQLite tables and 20 indexes
│   │   │   └── seed_data.dart           # Default 19 categories + demo user seeder
│   │   ├── security/
│   │   │   └── crypto_utils.dart        # Salt generation, SHA-256 hashing, tokens, reference masking
│   │   ├── utils/
│   │   │   ├── currency_formatter.dart  # Standard & compact (L/Cr, K/M/B) currency formatting
│   │   │   ├── date_formatter.dart      # Date/time display helpers
│   │   │   ├── file_launcher.dart       # OS-native attachment opener (Windows/macOS/Linux)
│   │   │   └── pdf_exporter.dart        # Multi-page A4 financial report PDF generator
│   │   └── widgets/
│   │       ├── app_logo.dart            # Brand logo widget
│   │       ├── responsive_scaffold.dart # Adaptive NavigationRail (desktop >=900px) / NavigationBar (mobile)
│   │       └── tracer_chart.dart        # Shared sparkline/tracer chart helper
│   ├── data/
│   │   ├── models/                      # 17 immutable domain/persistence models (toMap/fromMap)
│   │   │   ├── account.dart
│   │   │   ├── account_adjustment.dart
│   │   │   ├── attachment.dart
│   │   │   ├── audit_log.dart
│   │   │   ├── budget.dart
│   │   │   ├── budget_strategy.dart
│   │   │   ├── category.dart
│   │   │   ├── financial_goal.dart
│   │   │   ├── investment.dart
│   │   │   ├── loan.dart
│   │   │   ├── loan_repayment.dart
│   │   │   ├── payment_record.dart
│   │   │   ├── recurring_transaction.dart
│   │   │   ├── report.dart
│   │   │   ├── transaction.dart
│   │   │   ├── user.dart
│   │   │   └── user_session.dart
│   │   └── repositories/                # 11 SQLite-backed repositories (data access & domain rules)
│   │       ├── account_repository.dart
│   │       ├── attachment_repository.dart
│   │       ├── auth_repository.dart
│   │       ├── budget_repository.dart
│   │       ├── category_repository.dart
│   │       ├── goal_repository.dart
│   │       ├── investment_repository.dart
│   │       ├── loan_repository.dart
│   │       ├── recurring_repository.dart
│   │       ├── settings_repository.dart
│   │       └── transaction_repository.dart
│   ├── providers/                       # 15 Riverpod state notifiers & DI providers
│   │   ├── account_detail_provider.dart
│   │   ├── account_provider.dart
│   │   ├── attachment_provider.dart
│   │   ├── auth_provider.dart
│   │   ├── budget_provider.dart
│   │   ├── category_provider.dart
│   │   ├── database_provider.dart       # Central Riverpod DI registry for AppDatabase & repositories
│   │   ├── goal_provider.dart
│   │   ├── investment_provider.dart
│   │   ├── loan_provider.dart
│   │   ├── onboarding_provider.dart
│   │   ├── recurring_provider.dart
│   │   ├── reminder_provider.dart
│   │   ├── settings_provider.dart
│   │   └── transaction_provider.dart
│   └── ui/                              # 52 feature screens, modal dialogs, and chart widgets
│       ├── accounts/                    # 5 files (list, detail 4-tab view, form, adjustment, delete)
│       ├── auth/                        # 1 file (login, register, forgot/reset password, backup restore)
│       ├── budgets/                     # 6 files (main screen, detail, form, card/history/strategy widgets)
│       ├── dashboard/                   # 16 files (main overview + 15 KPI/fl_chart visualization widgets)
│       ├── goals/                       # 2 files (goals screen + form dialog)
│       ├── investments/                 # 2 files (investments screen + form dialog)
│       ├── loans/                       # 4 files (loans screen, form, repayment, history dialogs)
│       ├── onboarding/                  # 1 file (5-step tutorial + reminder prompt)
│       ├── recurring/                   # 4 files (recurring screen, schedule form, flexible/edit payment dialogs)
│       ├── reports/                     # 2 files (5-tab reports cockpit + runway estimation chart)
│       ├── settings/                    # 5 files (settings, profile/password, categories, export, preview)
│       ├── splash/                      # 1 file (animated adaptive splash screen)
│       └── transactions/                # 3 files (ledger screen, tabbed entry form, attachment preview)
│
├── test/                                # 20 Dart unit, repository, security & widget test files
│   ├── account_adjustment_test.dart
│   ├── account_management_test.dart
│   ├── accounting_engine_test.dart
│   ├── app_logo_widget_test.dart
│   ├── attachment_test.dart
│   ├── auth_security_test.dart
│   ├── budget_test.dart
│   ├── budget_widget_test.dart
│   ├── clear_all_data_test.dart
│   ├── dashboard_minimal_test.dart
│   ├── data_export_test.dart
│   ├── goal_repository_test.dart
│   ├── investment_test.dart
│   ├── models_test.dart
│   ├── reports_actual_data_test.dart
│   ├── reports_runway_test.dart
│   ├── reports_screen_test.dart
│   ├── scheduled_recurring_test.dart
│   ├── tutorial_test.dart
│   └── widget_test.dart
│
├── android/                             # Android Gradle project (com.personalfinance.personal_finance)
├── ios/                                 # iOS Xcode project & Swift AppDelegate/SceneDelegate
├── linux/                               # Linux GTK runner & packaging/build_deb.sh
├── macos/                               # macOS Xcode runner & packaging/build_dmg.sh
├── windows/                             # Windows C++ runner & installer/setup.iss (Inno Setup)
├── web/                                 # Flutter Web shell (SQLite/dart:io adapter NOT implemented)
│
└── docs/                                # Canonical deliverables (01-16), structure/git guides, diagrams, & reference docs
```

---

## 4. Logical Group Responsibilities

| Group | Actual Path(s) | Responsibility |
|---|---|---|
| **Root Project** | `/` | Hosts package manifests, lint config, GitHub Actions workflows, and root product documentation. |
| **Flutter Application Entry** | `lib/main.dart` | Initializes Flutter bindings, opens SQLite, triggers `cleanUntokenizedData()`, configures `ProviderScope`, and mounts `AppEntryGate`. |
| **Core Modules** | `lib/core/constants/`, `lib/core/utils/`, `lib/core/widgets/`, `lib/core/security/` | Theme colors/typography, currency/date formatting, PDF generation, OS file launching, SHA-256 hashing/tokenization, and shared responsive navigation scaffold. |
| **Database Layer** | `lib/core/database/` | `AppDatabase` manages SQLite initialization, desktop FFI (`sqflite_common_ffi`), portable folder detection, schema DDL (`database_tables.dart`), and seed categories/demo user (`seed_data.dart`). |
| **Models** | `lib/data/models/` | 17 immutable value classes providing SQLite map serialization (`toMap`/`fromMap`) and computed domain logic (e.g., `Budget.alertLevel`, `Loan.calculatedEmi`, `Investment.cagrPercentage`, `RunwayMetrics.compute`). |
| **Providers** | `lib/providers/` | 15 Riverpod v3 files injecting repositories (`database_provider.dart`) and coordinating reactive UI state across modules. |
| **Repositories** | `lib/data/repositories/` | 11 repository classes executing parameterized SQL/transactions, balance delta math, audit logging, file attachment management, and JSON/CSV backup/import. |
| **Services** | *(No `lib/services/` directory)* | Service responsibilities (auth/session, PDF export, crypto, attachment IO) are distributed across `lib/data/repositories/`, `lib/core/security/`, and `lib/core/utils/`. |
| **Screens & Widgets** | `lib/ui/` | 13 feature UI modules containing full screens, modal bottom sheets, form dialogs, and 15+ `fl_chart` analytics cards. |
| **Assets** | `assets/images/` | 4 application brand logo image files declared in `pubspec.yaml`. |
| **Tests** | `test/` | 20 automated Dart test files covering accounting rules, auth/crypto, budgets, goals, investments, recurring payments, exports, reports, and UI smoke/widget tests. |
| **Platform Folders** | `android/`, `ios/`, `linux/`, `macos/`, `windows/`, `web/` | Native platform runners plus Windows Inno Setup (`setup.iss`), Linux `.deb` (`build_deb.sh`), and macOS `.dmg` (`build_dmg.sh`) packaging scripts. |
| **Configuration & CI** | `pubspec.yaml`, `pubspec.lock`, `analysis_options.yaml`, `.github/workflows/` | Dependency resolution, Dart analyzer rules, manual static analysis workflow (`validate.yml`), and multi-platform release workflow (`release.yml`). |
| **Documentation** | `docs/`, `prd.md`, `features.md`, `run.md` | Full architecture, technical design, database, security, QA, deployment, backup, user manual, release notes, handover, and Git workflow docs. |

---

## 5. Related Documents

- [Project Architecture Overview](PROJECT_ARCHITECTURE.md)
- [Git Branching Strategy](GIT_BRANCHING_STRATEGY.md)
- [System Architecture Document](01_System_Architecture_Document.md)
- [Technical Design Document](02_Technical_Design_Document.md)
