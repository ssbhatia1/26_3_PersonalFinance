# Personal Finance — Frontend (Flutter)

Local-first cross-platform Flutter client for the **Personal Finance Management System**, organized using a modular **feature-based architecture** with Riverpod v3 and local SQLite persistence (`sqflite` / `sqflite_common_ffi`).

---

## Architecture Layout (`lib/`)

```text
lib/
├── main.dart                         # Application entry point & AppDatabase bootstrap
├── app/
│   ├── app.dart                      # PersonalFinanceApp & AppEntryGate
│   └── theme/                        # AppColors & Light/Dark Material themes
├── core/
│   ├── database/                     # AppDatabase (SQLite v9), DatabaseTables (17 tables), SeedData
│   ├── services/                     # CryptoUtils (SHA-256 hashing & surrogate tokenization)
│   ├── utils/                        # CurrencyFormatter, DateFormatter, FileLauncher, PdfExporter
│   └── widgets/                      # AppLogo, ResponsiveScaffold, TracerChart
├── shared/
│   ├── models/                       # AuditLog
│   └── providers/                    # database_provider.dart (central DI registry)
└── features/
    ├── authentication/               # Auth, sessions, splash & onboarding tutorial
    ├── profile/                      # User profile & password management
    ├── dashboard/                    # Executive financial cockpit & 15 chart widgets
    ├── accounts/                     # 15 account types, balance adjustments & soft delete
    ├── transactions/                 # Income, expense & transfer ledger engine
    ├── categories/                   # Category CRUD
    ├── budgets/                      # Period/category budgets, history & budget strategies
    ├── recurring_transactions/       # Recurring schedules & flexible payment records
    ├── loans/                        # Borrowed/lent loans & principal/interest repayments
    ├── financial_goals/              # Savings goals & linked account sync
    ├── investments/                  # Portfolio tracking (FD, RD, MF, Stocks, Bonds)
    ├── reports/                      # 5-tab analytics cockpit & runway estimation
    ├── attachments/                  # Local file attachments & preview dialog
    ├── backup_restore/               # JSON/CSV/PDF export & preview dialogs
    └── settings/                     # Settings repository, currency/theme, daily reminder preference
```

---

## Local-First Principle

- SQLite (`personal_finance_app.db`) is the primary operational store on the device.
- All financial workflows operate offline without requiring a backend connection.
- Future synchronization with `../backend/` is strictly optional and opt-in.

---

## Commands (Run Inside `frontend/`)

```powershell
# Resolve dependencies
flutter pub get

# Static analysis
dart analyze --fatal-warnings

# Run automated tests (20 files, 124 tests)
flutter test

# Run locally on Windows desktop
flutter run -d windows
```
