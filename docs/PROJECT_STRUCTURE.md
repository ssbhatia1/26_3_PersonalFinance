# Project Structure Documentation (Full-Stack Modular Layout)

| Metadata | Details |
|---|---|
| **Document ID** | STR-001 |
| **Project** | Personal Finance Management System (`26_3_PersonalFinance`) |
| **Current Branch** | `trupti` |
| **Architecture** | Modular Full-Stack: Local-First Flutter Client (`frontend/`) + Spring Boot Sync Scaffold (`backend/`) |
| **Visual Diagrams** | [PROJECT_STRUCTURE.mmd](diagrams/PROJECT_STRUCTURE.mmd) · [PROJECT_STRUCTURE.svg](diagrams/PROJECT_STRUCTURE.svg) |

---

## 1. Repository Root Structure

```text
26_3_PersonalFinance/
├── frontend/                     # Flutter client (feature-based Riverpod + local SQLite)
├── backend/                      # Spring Boot 3.3.4 / Java 21 sync scaffold (Maven)
├── docs/                         # Architecture, DB, API, security, QA, Git & migration docs
├── scripts/                      # Developer validation scripts (validate_all.ps1)
├── .github/workflows/            # CI/CD pipelines (validate.yml, release.yml)
├── .gitignore                    # Ignores Flutter build artifacts, Maven target/, secrets & *.db files
├── README.md                     # Full-stack repository overview & commands
├── prd.md                        # Product Requirements Document
├── features.md                   # Feature implementation status directory
├── run.md                        # Developer setup & run guide
├── implementation_plan.md        # Historical feature plan
└── walkthrough.md                # Historical implementation walkthrough
```

---

## 2. Visual Project Structure Overview

![Project Structure Diagram](diagrams/PROJECT_STRUCTURE.svg)

---

## 3. Frontend Structure (`frontend/`)

- **Manifests & Config**: `pubspec.yaml`, `pubspec.lock`, `analysis_options.yaml`, `.metadata`, `README.md`
- **Assets (`frontend/assets/images/`)**: 4 brand logo files
- **Platform Runners**: `android/`, `ios/`, `linux/`, `macos/`, `windows/`, `web/`
- **Tests (`frontend/test/`)**: 20 automated Dart test files (124 static declarations)
- **Application Source (`frontend/lib/` — 110 Dart files)**:

```text
frontend/lib/
├── main.dart                     # Bootstrap, SQLite init & cleanUntokenizedData()
├── app/
│   ├── app.dart                  # PersonalFinanceApp & AppEntryGate
│   └── theme/                    # app_colors.dart, app_theme.dart
├── core/
│   ├── database/                 # app_database.dart, database_tables.dart, seed_data.dart
│   ├── services/                 # crypto_utils.dart
│   ├── utils/                    # currency_formatter, date_formatter, file_launcher, pdf_exporter
│   └── widgets/                  # app_logo, responsive_scaffold, tracer_chart
├── shared/
│   ├── models/                   # audit_log.dart
│   └── providers/                # database_provider.dart (DI registry)
└── features/                     # 15 modular feature packages (data/ + presentation/)
    ├── authentication/
    ├── profile/
    ├── dashboard/
    ├── accounts/
    ├── transactions/
    ├── categories/
    ├── budgets/
    ├── recurring_transactions/
    ├── loans/
    ├── financial_goals/
    ├── investments/
    ├── reports/
    ├── attachments/
    ├── backup_restore/
    └── settings/
```

---

## 4. Backend Structure (`backend/`)

- **Build & Docs**: `pom.xml` (Spring Boot `3.3.4`, Java `21`), `README.md`
- **Source (`backend/src/main/java/com/personalfinance/`)**:
  - `PersonalFinanceApplication.java`
  - `common/` (`audit/`, `config/`, `exception/`, `response/`, `security/`, `util/`)
  - `features/` (15 modular packages: `authentication`, `users`, `dashboard`, `accounts`, `transactions`, `categories`, `budgets`, `recurringtransactions`, `loans`, `financialgoals`, `investments`, `reports`, `attachments`, `backup`, `synchronization`)
- **Resources (`backend/src/main/resources/`)**: `application.yml`, `application-dev.yml`, `application-prod.yml`, `db/migration/README.md`
- **Tests (`backend/src/test/java/com/personalfinance/`)**: `common/ApiResponseTest.java`, `features/package-info.java`

---

## 5. Related Documents

- [Frontend Architecture](FRONTEND_ARCHITECTURE.md)
- [Backend Architecture](BACKEND_ARCHITECTURE.md)
- [Migration Report](MIGRATION_REPORT.md)
- [Git Branching Strategy](GIT_BRANCHING_STRATEGY.md)
