# Phase 0 — Complete Repository Audit & 50-Module Gap Report

**Repository**: `C:\Users\trupt\26_3_PersonalFinance` (Branch: `trupti`)
**Stack**: Flutter + Dart + Riverpod + SQLite (`sqflite` v20) | Java 21 + Spring Boot + Spring Security + PostgreSQL + Flyway (`V1`–`V12`)

## 1. Architectural Inventory
- **Frontend (`frontend/lib/`)**:
  - `core/database/`: `AppDatabase`, `DatabaseTables`, `DatabaseMigrations` (v1–v20), `SeedData`.
  - `core/utils/`: `CurrencyAmount` (0/2/3-decimal minor-unit contract), `CurrencyFormatter`, `CurrencyMetricsCalculator`, `DateFormatter`, `PdfExporter`.
  - `core/sync/`: `BackendSessionStorage`, `BackendSyncClient`, `SyncConnectivityMonitor`, `SyncCoordinator`, `SyncOutboxRepository`.
  - `features/` (28 feature packages): `accounts`, `ai_assistant`, `attachments`, `authentication`, `automation_rules`, `backup_restore`, `budgets`, `categories`, `commitments`, `dashboard`, `debt_planner`, `financial_calendar`, `financial_goals`, `financial_notes`, `household`, `investments`, `loans`, `multi_currency`, `notifications`, `profile`, `receipt_ocr`, `recurring_transactions`, `reports`, `settings`, `support_services`, `synchronization`, `tax_planning`, `transactions`.
- **Backend (`backend/src/main/java/com/personalfinance/`)**:
  - `common/`: `SecurityConfig`, `JwtSecurityProperties`, `CurrentUserContext`, `GlobalExceptionHandler`, `ApiResponse`, `ApiErrorResponse`, `RestCreateIdempotencyService`, `CorrelationIdFilter`, `CurrencyMoney`.
  - `features/` (27 feature packages): `accounts`, `assistant`, `attachments`, `audit`, `authentication`, `automation`, `backup`, `budgets`, `categories`, `commitments`, `currencies`, `dashboard`, `debtplanner`, `financialgoals`, `household`, `investments`, `loans`, `notifications`, `receiptocr`, `recurringtransactions`, `reports`, `scheduling`, `support`, `synchronization`, `taxplanning`, `transactions`, `users`.
  - `db/migration/`: Flyway `V1` through `V12`.

## 2. 50-Module Gap Summary by Execution Phase

| Phase | Modules Covered | Current Baseline & Remaining Development Gaps |
|---|---|---|
| **Phase 1: Architecture, Financial Engine, Currency & Data Foundations** | `#46` Multi-Currency + Core Money/Config | Frontend `CurrencyAmount`/`CurrencyFormatter`/`CurrencyMetricsCalculator` and `exchange_rates` (v20 / V11) exist. Backend needed shared `CurrencyMoney` contract, `application-staging.yml`, and graceful shutdown config. Live external FX feed & cross-currency transfer conversion remain external-provider/policy gated. |
| **Phase 2: Core Financial Workflows & Accounts** | `#2` Accounts, `#3` Transactions, `#4` Income, `#5` Expenses, `#6` Categories, `#7` Budgets, `#17` Transfers | Core CRUD, canonical ledger, category-type guards, and atomic balance deltas exist. Gaps: SQLite legacy `REAL` -> minor-unit alignment, Budget dashboard selected-currency UX & recurrence boundaries, and cross-module PostgreSQL integration parity. |
| **Phase 3: Loans, Savings, Investments, Bills & Planning** | `#8` Recurring, `#9` Loans, `#10` Repayments, `#11` Goals, `#12` Investments, `#13` Net Worth, `#15` Bills, `#16` Debt | Core CRUD & repayment idempotency exist. Gaps: unified Net Worth API/snapshot contract, recurring single-authority sync, bill reminder scheduling UX, and investment valuation provenance disclosure. |
| **Phase 4: Profile, Settings, Calendar, Notes & UX** | `#1` Dashboard, `#14` Calendar, `#23` Profile, `#24` Settings, `#25` Theme, `#26` Search/Filter, `#27` History, `#28` Notifications, `#29` Notes | Calendar (#14) & Notes (#29) are verified locally. Gaps: Dashboard remote-snapshot freshness UX, Search/History pagination parity, Settings/Theme backend sync where applicable, and push/email notification provider adapters. |
| **Phase 5: Reports, Export, Backup, Restore & Data Management** | `#18` Attachments, `#19` Reports, `#20` Export, `#21` Local Backup/Restore, `#30` Data Management, `#32` Encrypted Cloud Backup | Attachments upload/download, Reports APIs, and Encrypted Cloud Backup exist. Gaps: full Data Export/Restore attachment portability, transactional restore rollback coverage, and Data Management retention/deletion controls. |
| **Phase 6: Offline Operations & Multi-Device Sync** | `#22` Offline Finance, `#31` Multi-Device Sync | Outbox (`sync_outbox`), checkpoints (`sync_account_links`), conflicts (`sync_conflicts`), and push/pull exist for core entities. Gaps: extending sync coverage or explicit local-only policy for remaining entities (budgets, loans, goals, investments, notes) and two-device convergence verification. |
| **Phase 7: AI, OCR, Categorization, Analytics & Forecasting** | `#33` Adv Analytics, `#34` Adv Reports, `#35` Forecasting, `#36` AI Assistant, `#37` Smart Categorization, `#38` Receipt OCR, `#39` Statement Import, `#40` Budget Intelligence, `#41` Smart Alerts, `#42` Adv Investment Analytics, `#43` Goal Optimization | `#36` (Gemini), `#38` (OCR interface), and `#49` are built. Gaps: `#33`, `#34`, `#35`, `#37`, `#39`, `#40`, `#41`, `#42`, `#43` require full deterministic frontend+backend+DB implementation; `#38` requires OCR provider credentials if live OCR is enabled. |
| **Phase 8: Household, Automation, Commitments & Support** | `#44` Debt Optimization, `#45` Tax Planning, `#47` Household, `#48` Automation, `#49` Commitments, `#50` Support | All 6 have backend+frontend foundations. Gaps: frontend-to-backend API wiring & parity for `#44`/`#45`/`#47`/`#48`, household authorization enforcement across all routes, and live helpdesk/entitlement boundaries for `#50`. |
| **Phase 9: Cross-Module Integration & Production Readiness** | All 50 modules | Actuator readiness/liveness, startup config validation, reverse-proxy/HTTPS deployment config, and end-to-end cross-module integration. |
| **Phase 10: Development Handover & Feature Freeze** | Handover & Tracker | Final tracker update, development handover report, and handoff to the formal testing phase. |

## Phase 1 Development Handover — 2026-12-29

### Completed in this phase
- Preserved the existing SQLite major-unit `REAL` compatibility model and added a shared local minor-unit conversion contract for 0/2/3-decimal currencies.
- Added overflow protection for local minor-unit conversion.
- Kept exchange-rate provenance (`owner`, source, effective timestamp) in SQLite v20 and PostgreSQL V11.
- Aligned stale exchange-rate behavior across Flutter and Spring: a rate becomes stale at exactly the configured maximum age.
- Added focused boundary tests for stale-rate handling.

### Actual implementation state
- Frontend: `CurrencyAmount`, currency grouping, explicit conversion, exchange-rate CRUD, and stale-rate controls.
- Backend: `CurrencyMoney`, `MultiCurrencyService`, exchange-rate entity/repository/controller, and V11 persistence.
- Database: SQLite `exchange_rates` v20 and PostgreSQL `exchange_rates` V11 use owner-scoped provenance and uniqueness.
- Cross-module: mixed-currency account totals remain grouped by ISO currency and are never silently summed.

### External/provider and remaining Phase 1 requirements
- Live exchange-rate feeds are not connected; no external provider credentials are claimed.
- Cross-currency transfers remain blocked by transaction/account currency validation unless an explicit recorded conversion policy is implemented.
- Legacy SQLite `REAL` values remain compatible major-unit data; canonical integer-minor storage migration is not yet complete.
- PostgreSQL/Flyway runtime verification remains pending in the environment.

### Validation
- `flutter test --concurrency=1 test\module46_multi_currency_test.dart`: 5 passed.
- `mvn -q '-Dtest=MultiCurrencyServiceTest' test`: passed.
- Full Flutter testing and formal testing remain pending.
