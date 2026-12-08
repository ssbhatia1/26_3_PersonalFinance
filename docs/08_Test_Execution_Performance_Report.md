# 08 - Test Execution & Performance Report

| Metadata | Details |
|---|---|
| **Document ID** | QA-008 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Version** | 1.0 |
| **Document Status** | Complete (Static Test Inventory & Environment Gap Recorded) |
| **Review Status** | Pending QA & Engineering Verification |
| **Test Execution Status** | `NEEDS VERIFICATION` (Blocked in audit environment: Flutter/Dart CLI absent) |
| **Coverage & Performance Metrics** | Not Measured (`NOT APPLICABLE` / No Evidence Available) |

---

## 1. Executive QA Summary

The repository contains **20 Dart test files** with **124 static `test()` / `testWidgets()` declarations** across models, repositories, security utilities, and UI widgets.

**Execution Evidence Statement**:
- Attempting to check the toolchain in this environment (`flutter --version; dart --version`) failed with `CommandNotFoundException` (`flutter` and `dart` are not installed or not on `PATH` in this workspace, nor present in `C:\flutter` or `C:\src\flutter`).
- Consequently, **no automated tests, static analysis (`flutter analyze`), or performance benchmarks were executed during this audit**.
- Existing claims in `walkthrough.md` (`flutter analyze` returning `No issues found!`) cannot be treated as current verified evidence.
- **No test results, pass counts, code coverage percentages, or latency metrics are fabricated or claimed.**

---

## 2. Test Framework & Configuration

| Component | Evidence | Purpose |
|---|---|---|
| `flutter_test` | `pubspec.yaml` L52–L53 | Flutter unit and widget testing framework |
| `sqflite_common_ffi` | `pubspec.yaml` L39, `AppDatabase.inMemory()` | In-memory SQLite test execution |
| `shared_preferences` mock | `SharedPreferences.setMockInitialValues({})` | Mocked preference persistence in auth tests |
| `path_provider_platform_interface` | `test/data_export_test.dart`, `test/attachment_test.dart` | Mocked temp directories for file export/attachment tests |
| CI Validation Workflow | `.github/workflows/validate.yml` | Manual (`workflow_dispatch`) job running `flutter pub get` and `dart analyze --fatal-warnings` (does **not** run `flutter test`) |

---

## 3. Complete Test File Inventory (Static Source Inspection)

Counts below reflect static `test(...)` and `testWidgets(...)` declarations inspected in `test/`.

| # | Test File | Category | Declared Tests | Primary Scope Under Test | Execution Status |
|---|---|---|---:|---|---|
| 1 | `test/accounting_engine_test.dart` | Unit / DB | 7 | Income/expense/transfer balance rules, negative amount & self-transfer rejection, delete reversal, net worth math | `NEEDS VERIFICATION` |
| 2 | `test/account_adjustment_test.dart` | Unit / DB | 2 | Balance adjustment delta logging & FK order | `NEEDS VERIFICATION` |
| 3 | `test/account_management_test.dart` | Unit / DB | 6 | Account CRUD, soft delete, transfer balance reversal on delete | `NEEDS VERIFICATION` |
| 4 | `test/app_logo_widget_test.dart` | Widget | 3 | `AppLogo` widget rendering & sizing | `NEEDS VERIFICATION` |
| 5 | `test/attachment_test.dart` | Unit / File IO | 6 | File copy, SHA-256 checksum, deletion, MIME detection | `NEEDS VERIFICATION` |
| 6 | `test/auth_security_test.dart` | Unit / Security | 19 | Salt/hash/verify, session token, reset code, tokenization, register/login/logout, demo user, token rotation | `NEEDS VERIFICATION` |
| 7 | `test/budget_test.dart` | Unit / DB | 10 | Budget creation, spending aggregation, recurring budget renewal, strategies | `NEEDS VERIFICATION` |
| 8 | `test/budget_widget_test.dart` | Widget | 2 | Budget UI widgets | `NEEDS VERIFICATION` |
| 9 | `test/clear_all_data_test.dart` | Unit / DB | 1 | `AppDatabase.clearAllData()` wipe & category re-seed | `NEEDS VERIFICATION` |
| 10 | `test/dashboard_minimal_test.dart` | Widget | 2 | Minimal dashboard rendering | `NEEDS VERIFICATION` |
| 11 | `test/data_export_test.dart` | Unit / File IO | 9 | CSV export/import, JSON backup export/restore, FK & inline attachment migration | `NEEDS VERIFICATION` |
| 12 | `test/goal_repository_test.dart` | Unit / DB | 5 | Goal CRUD, contribution/withdrawal, linked account sync | `NEEDS VERIFICATION` |
| 13 | `test/investment_test.dart` | Unit / DB | 5 | Investment CRUD, P/L, CAGR, summary totals | `NEEDS VERIFICATION` |
| 14 | `test/models_test.dart` | Unit | 10 | Model serialization (`toMap`/`fromMap`) and computed properties | `NEEDS VERIFICATION` |
| 15 | `test/reports_actual_data_test.dart` | Unit / DB | 13 | Category income/spending, account flow, monthly trends, runway | `NEEDS VERIFICATION` |
| 16 | `test/reports_runway_test.dart` | Unit | 3 | `RunwayMetrics.compute` edge cases (zero assets, zero outflow) | `NEEDS VERIFICATION` |
| 17 | `test/reports_screen_test.dart` | Widget | 5 | `ReportsScreen` tabs and empty/populated states | `NEEDS VERIFICATION` |
| 18 | `test/scheduled_recurring_test.dart` | Unit / DB | 10 | Recurring schedule calculation, due processing, flexible payment, undo/skip/fail | `NEEDS VERIFICATION` |
| 19 | `test/tutorial_test.dart` | Widget | 5 | `TutorialScreen` slides and completion state | `NEEDS VERIFICATION` |
| 20 | `test/widget_test.dart` | Widget Smoke | 1 | `PersonalFinanceApp` smoke pump with `AppDatabase.inMemory()` | `NEEDS VERIFICATION` |
| **Total** | **20 files** | — | **124** | — | **0 Verified in Current Audit** |

---

## 4. Failed, Skipped & Blocked Tests

- **Executed**: 0 / 124 (Blocked by missing `flutter` / `dart` SDK in the inspection environment).
- **Static Test-Code Risks Observed**:
  1. `AppDatabase.inMemory()` (`app_database.dart` L43–L65) does **not** set `onConfigure` with `PRAGMA foreign_keys = ON`, unlike the production `openDatabase()` path (L73–L76). Repository tests using `AppDatabase.inMemory()` therefore do **not** validate SQLite foreign-key constraints unless they manually enable them.
  2. `test/auth_security_test.dart` L251–L258 explicitly asserts that `demouser` / `demo123` login succeeds—confirming the hardcoded demo user remains active in `AppDatabase`.
  3. `.github/workflows/validate.yml` only runs `dart analyze --fatal-warnings`; it does **not** execute `flutter test`.
  4. `test/widget_test.dart` pumps `PersonalFinanceApp()` with default `minSplashDuration` (2500ms) without advancing timers past splash, meaning it only verifies initial mount, not full post-splash navigation.

---

## 5. Coverage & Performance Measurement Status

| Area | PRD Target (`prd.md` §8) | Current Measurement Status | Notes |
|---|---|---|---|
| **Code Coverage** | Not numerically specified | **Not Measured** | No `lcov.info` or `flutter test --coverage` artifact exists in the repository. |
| **Dashboard / Report Query Latency** | `< ~300ms` for up to tens of thousands of transactions | **Not Measured** | Unverified; note that `BudgetRepository.getBudgetsForPeriod` uses correlated subqueries and `ReportsScreen._loadReportData()` runs 7 sequential queries on load. |
| **Large Dataset Pagination** | Responsive scrolling & pagination | **Partially Implemented / Unverified** | `ReportsScreen` Tab 4 paginates in UI memory (`_allTransactions` / `_filteredTransactions` loaded without SQL `LIMIT`/`OFFSET`), while `TransactionRepository.getTransactions` supports `limit`/`offset` (unused by `TransactionNotifier`). |
| **PDF Generation Memory / Speed** | No target stated | **Not Measured** | `PdfExporter.generateReportPdf` caps detailed history table at `.take(300)` rows (`pdf_exporter.dart` L287). |
| **Backup Export/Import Scalability** | No target stated | **Not Measured** | `exportFullBackupJson` and `importBackupJson` load the entire JSON document into memory as Dart Maps/Strings. |

---

## 6. Outstanding QA Risks & Verification Checklist

To move testing from `NEEDS VERIFICATION` to verified, execute the following on a developer workstation with Flutter (`Dart ^3.12.2`):

1. Run `flutter pub get`.
2. Run `flutter analyze` and `dart analyze --fatal-warnings`.
3. Run `flutter test --coverage` and archive the raw test summary and `coverage/lcov.info`.
4. Add a CI step in `.github/workflows/validate.yml` to run `flutter test` automatically on pushes/PRs.
5. Add dedicated tests for:
   - Foreign-key enforcement (`PRAGMA foreign_keys = ON`) across `importBackupJson`, `deleteAccount`, and `adjustAccountBalance`.
   - Multi-user isolation across `budgets`, `reports`, `recurring`, `goals`, and `CSV export`.
   - Real schema upgrade migrations from prior DB versions (v1–v8 -> v9).
   - Performance benchmarking with 10,000+ synthetic transactions.

---

## 7. Related Documents

- [02 - Technical Design Document](02_Technical_Design_Document.md)
- [09 - Production Deployment Guide](09_Production_Deployment_Guide.md)
- [14 - Project Completion Report](14_Project_Completion_Report.md)
