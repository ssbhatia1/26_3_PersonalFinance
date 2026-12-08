# Personal Finance Management System (`26_3_PersonalFinance`)

A **local-first, modular, feature-based full-stack repository** consisting of a cross-platform **Flutter** client (`frontend/`) backed by on-device **SQLite**, paired with an optional **Spring Boot** backend scaffold (`backend/`) designed for future same-user multi-device synchronization.

---

## 1. Local-First Architecture Principles

- **SQLite Remains Primary**: `personal_finance_app.db` on the user's device is the operational database (`frontend/`).
- **100% Offline Core Workflows**: Accounts, transactions, transfers, budgets, recurring payments, loans, investments, goals, reports, and JSON/CSV/PDF exports work without internet access.
- **Optional Online Backend**: `backend/` (`com.personalfinance`) is a Java 21 / Spring Boot 3.3.4 **scaffold** for future opt-in multi-device sync, PostgreSQL persistence, and owner-isolated REST APIs. No financial endpoints or bank integrations are implemented in the backend yet.

---

## 2. Repository Structure

```text
26_3_PersonalFinance/
├── frontend/                     # Flutter client (Riverpod v3 + SQLite v9)
│   ├── lib/
│   │   ├── main.dart             # Bootstrap & AppDatabase initialization
│   │   ├── app/                  # PersonalFinanceApp, AppEntryGate, themes
│   │   ├── core/                 # Database, crypto services, utils, shared widgets
│   │   ├── shared/               # Shared AuditLog model & DI registry
│   │   └── features/             # 15 modular feature directories (data/ + presentation/)
│   ├── assets/                   # Brand logo assets
│   ├── test/                     # 20 automated test files (124 declared tests)
│   ├── android/, ios/, web/, windows/, macos/, linux/
│   ├── pubspec.yaml
│   └── README.md
│
├── backend/                      # Spring Boot backend scaffold (Java 21 + Maven)
│   ├── src/main/java/com/personalfinance/
│   │   ├── PersonalFinanceApplication.java
│   │   ├── common/               # Config, exception handling, responses, audit, security
│   │   └── features/             # 15 feature module scaffolds
│   ├── src/main/resources/       # application*.yml & db/migration/
│   ├── src/test/java/            # JUnit 5 scaffold tests
│   ├── pom.xml
│   └── README.md
│
├── docs/                         # Full architecture, DB, security, QA & migration docs
├── scripts/                      # Validation helper scripts (validate_all.ps1)
├── .github/workflows/            # CI/CD workflows (validate.yml, release.yml)
├── prd.md                        # Product Requirements Document
├── features.md                   # Feature implementation status directory
└── run.md                        # Developer setup & troubleshooting guide
```

---

## 3. Frontend Architecture (`frontend/`)

- **Framework**: Flutter & Dart (`^3.12.2`)
- **State Management**: Riverpod v3 (`flutter_riverpod: ^3.4.3`)
- **Local Persistence**: SQLite via `sqflite` (mobile) and `sqflite_common_ffi` (desktop), plus `SharedPreferences`
- **Feature Modules (15)**: `authentication`, `profile`, `dashboard`, `accounts`, `transactions`, `categories`, `budgets`, `recurring_transactions`, `loans`, `financial_goals`, `investments`, `reports`, `attachments`, `backup_restore`, `settings`.

See [docs/FRONTEND_ARCHITECTURE.md](docs/FRONTEND_ARCHITECTURE.md) for the complete layer breakdown and module dependency rules.

---

## 4. Backend Architecture (`backend/`)

- **Runtime**: Java 21 + Spring Boot `3.3.4` + Apache Maven
- **Starters**: Web, Security (stateless placeholder), Data JPA, Bean Validation, PostgreSQL driver
- **Design**: Feature-packaged under `com.personalfinance.features.*` with centralized `common/` cross-cutting concerns and environment-variable datasource configuration (`DB_URL`, `DB_USERNAME`, `DB_PASSWORD`).

See [docs/BACKEND_ARCHITECTURE.md](docs/BACKEND_ARCHITECTURE.md) for package responsibilities and synchronization readiness.

---

## 5. Setup, Build & Run Commands

### Frontend (Flutter)

```powershell
cd frontend
flutter pub get
dart analyze --fatal-warnings
flutter test
flutter run -d windows
```

Release builds:

```powershell
cd frontend
flutter build windows --release
flutter build apk --release
```

### Backend (Spring Boot Scaffold)

```powershell
cd backend
mvn clean compile
mvn test
```

Running the backend against a PostgreSQL instance requires exporting `DB_URL`, `DB_USERNAME`, and `DB_PASSWORD` (no default credentials are stored in source).

---

## 6. Development Workflow

- Current branch: `trupti` (primary remote trunk: `master`).
- Follow Conventional Commits (`feat:`, `fix:`, `docs:`, `ci:`, `refactor:`, `test:`).
- See [docs/GIT_BRANCHING_STRATEGY.md](docs/GIT_BRANCHING_STRATEGY.md) for PR review, CI checks, conflict resolution, and `v*` tag release automation.
- See [docs/README.md](docs/README.md) for the full documentation index and [docs/MIGRATION_REPORT.md](docs/MIGRATION_REPORT.md) for the full-stack migration record.
