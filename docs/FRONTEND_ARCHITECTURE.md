# Frontend Architecture Documentation (Flutter + Riverpod + SQLite)

| Metadata | Details |
|---|---|
| **Document ID** | FE-ARC-001 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Workspace** | `frontend/` |
| **Version** | `1.0.0+1` (`frontend/pubspec.yaml`) |
| **Architecture** | Feature-Based Modular Flutter Architecture (Local-First) |
| **Repository Branch** | `trupti` |

---

## 1. Architecture Overview

The Flutter client (`frontend/`) is structured around **15 cohesive feature modules** plus shared `app/`, `core/`, and `shared/` layers. It operates **100% locally** using SQLite (`AppDatabase` v9) and Riverpod v3 (`flutter_riverpod: ^3.4.3`), requiring no internet connectivity or backend API.

```mermaid
flowchart TD
    classDef app fill:#EFF6FF,stroke:#2563EB,stroke-width:1.5px,color:#1E3A8A
    classDef db fill:#ECFDF5,stroke:#10B981,stroke-width:1.5px,color:#065F46
    classDef cfg fill:#FFF7ED,stroke:#EA580C,stroke-width:1.5px,color:#9A3412

    Main["frontend/lib/main.dart"]:::cfg --> App["app/ (app.dart + theme/)"]:::app
    App --> Features["features/ (15 Feature Modules: presentation/ & data/)"]:::app
    Features --> Shared["shared/ (database_provider.dart DI, AuditLog)"]:::app
    Features --> Core["core/ (database/, services/, utils/, widgets/)"]:::db
    Shared --> Core
    Core --> SQLite[("personal_finance_app.db (SQLite v11, 21 Tables)")]:::db
```

---

## 2. Layer Responsibilities

| Layer | Path (`frontend/lib/...`) | Responsibility |
|---|---|---|
| **Bootstrap** | `main.dart` | Initializes Flutter bindings, opens SQLite via `AppDatabase.instance`, runs `cleanUntokenizedData()`, wraps app in `ProviderScope`, and exports `app/app.dart`. |
| **App Shell & Theme** | `app/app.dart`, `app/theme/` | `PersonalFinanceApp`, `AppEntryGate` (Splash -> Tutorial -> Auth -> Home), `AppColors`, `AppTheme` (Light/Dark). |
| **Core** | `core/database/`, `core/services/`, `core/utils/`, `core/widgets/` | `AppDatabase`, `DatabaseTables`, `SeedData`, `CryptoUtils`, `CurrencyFormatter`, `DateFormatter`, `FileLauncher`, `PdfExporter`, `AppLogo`, `ResponsiveScaffold`, `TracerChart`. |
| **Shared** | `shared/models/`, `shared/providers/` | Cross-feature `AuditLog` model and `database_provider.dart` (central Riverpod dependency injection for `AppDatabase` and all 11 repositories). |
| **Features (15)** | `features/<feature>/` | Self-contained `data/` (models & repositories) and `presentation/` (Riverpod providers, screens, widgets). Unnecessary empty `domain/` or `datasources/` folders are intentionally omitted until needed. |

---

## 3. Feature Modules Inventory (`frontend/lib/features/`)

| # | Feature Module | `data/models` | `data/repositories` | `presentation/providers` | `presentation/screens` & `widgets` |
|---:|---|---|---|---|---|
| 1 | `authentication` | `user.dart`, `user_session.dart` | `auth_repository.dart` | `auth_provider.dart`, `onboarding_provider.dart` | `auth_screen.dart`, `splash_screen.dart`, `tutorial_screen.dart` |
| 2 | `profile` | — | *(uses `auth_repository`)* | *(uses `auth_provider`)* | `profile_settings_screen.dart` |
| 3 | `dashboard` | — | *(aggregates accounts, tx, budgets, investments, goals)* | — | `dashboard_screen.dart` + 15 chart/KPI widgets |
| 4 | `accounts` | `account.dart`, `account_adjustment.dart` | `account_repository.dart` | `account_provider.dart`, `account_detail_provider.dart` | `accounts_screen.dart`, `account_detail_screen.dart`, 3 dialogs |
| 5 | `transactions` | `transaction.dart` | `transaction_repository.dart` | `transaction_provider.dart` | `transactions_screen.dart`, `transaction_form_screen.dart` |
| 6 | `categories` | `category.dart` | `category_repository.dart` | `category_provider.dart` | `categories_screen.dart` |
| 7 | `budgets` | `budget.dart`, `budget_strategy.dart` | `budget_repository.dart` | `budget_provider.dart` | `budgets_screen.dart`, `budget_detail_screen.dart`, 4 widgets |
| 8 | `recurring_transactions` | `recurring_transaction.dart`, `payment_record.dart` | `recurring_repository.dart` | `recurring_provider.dart` | `recurring_screen.dart`, 3 dialogs |
| 9 | `loans` | `loan.dart`, `loan_repayment.dart` | `loan_repository.dart` | `loan_provider.dart` | `loans_screen.dart`, 3 dialogs |
| 10 | `financial_goals` | `financial_goal.dart` | `goal_repository.dart` | `goal_provider.dart` | `goals_screen.dart`, `goal_form_dialog.dart` |
| 11 | `investments` | `investment.dart` | `investment_repository.dart` | `investment_provider.dart` | `investments_screen.dart`, `investment_form_dialog.dart` |
| 12 | `reports` | `report.dart` | *(queries `TransactionRepository`)* | — | `reports_screen.dart`, `runway_estimation_chart.dart` |
| 13 | `attachments` | `attachment.dart` | `attachment_repository.dart` | `attachment_provider.dart` | `attachment_preview_dialog.dart` |
| 14 | `backup_restore` | — | *(uses `settings_repository`)* | *(uses `settings_provider`)* | `export_data_dialog.dart`, `report_file_preview_dialog.dart` |
| 15 | `settings` | — | `settings_repository.dart` | `settings_provider.dart`, `reminder_provider.dart` | `settings_screen.dart` |

---

## 4. Local-First & Future Sync Readiness

- **Current**: All repositories read/write directly to `AppDatabase` (`SQLite`).
- **Future Integration Point**: When optional cloud synchronization is added, a `core/network/` client and `features/synchronization/` module (outbox + sync coordinator) can be introduced without altering existing offline UI screens or SQLite persistence.

---

## 5. Related Documents

- [Project Structure](PROJECT_STRUCTURE.md)
- [Backend Architecture](BACKEND_ARCHITECTURE.md)
- [Migration Report](MIGRATION_REPORT.md)
- [02 - Technical Design Document](02_Technical_Design_Document.md)
