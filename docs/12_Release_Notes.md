# 12 - Release Notes

| Metadata | Details |
|---|---|
| **Document ID** | REL-012 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Declared Package Version** | `1.0.0+1` (`pubspec.yaml`) |
| **Git Tag Observed** | `v1.0.0` |
| **Current Branch** | `trupti` |
| **Document Status** | Complete (Evidence-Based Inventory) |
| **Review Status** | Pending Release Approval |

---

## 1. Current Repository State

- **Git Branch**: `trupti` (ahead of `origin/master` / `master` in inspected workspace; includes commits through `18dd7fc` plus documentation updates).
- **Git Tag**: `v1.0.0` exists in repository metadata (`git tag -l`).
- **Build & Test Verification**: Automated builds, `flutter analyze`, and `flutter test` have **not** been executed in this inspection environment (`flutter`/`dart` CLI unavailable). No published binary artifact or production deployment is verified by this report.

---

## 2. Verified Implemented Features (Source-Evidenced)

- **Local-First SQLite Engine (`AppDatabase`)**: 17-table schema (version 9), desktop FFI support (`sqflite_common_ffi`), portable/folder database mode for Windows/Linux/macOS, and foreign-key enforcement in normal open path.
- **Authentication & Profile Management**: Local registration, login, 30-day session persistence (`user_sessions` + `SharedPreferences`), profile editing, password change, and offline password reset (`AuthRepository`, `ProfileSettingsScreen`).
- **Accounts & Reconciliation**: 15 account types, surrogate tokenization, net worth calculation, manual balance reconciliation (`AccountAdjustmentDialog`), and atomic soft-deletion with transfer balance reversal.
- **Transaction Engine & Attachments**: Income, Expense, Transfer, and Adjustment entries with atomic balance updates, `audit_logs` tracking, filtering/search, and local file attachment copying/previewing.
- **Budgets & Strategies**: Category and overall budgets, auto-renewing recurring budgets, threshold alerts, history tab, and strategy allocation (`50/30/20`, `Zero-Based`, `Pay Yourself First`, `Envelope`, `Custom`).
- **Recurring & Scheduled Payments**: Fixed and flexible recurring rules (`once` through `yearly` + `custom`), auto-execution on dashboard launch, skip/fail/undo flows, and payment analytics.
- **Loans, Goals & Investments**: Borrowed/lent loan tracking with principal/interest split repayments; linked savings goals with contribute/withdraw workflows; investment portfolio tracking (FD, RD, MF, Stocks, Bonds, Other) with P/L and CAGR.
- **Reports & Exports**: 5-tab `ReportsScreen` with `fl_chart` visualizations, authentic empty states, PDF multi-page statement export (`PdfExporter`), CSV export/import, and full `.json` backup/restore (`SettingsRepository`, `AuthScreen` gateway restore).
- **Theming & Onboarding**: Light/Dark/System themes (Light default), adaptive `SplashScreen`, 5-step `TutorialScreen`, and responsive desktop/mobile navigation (`ResponsiveScaffold`).

---

## 3. Known Limitations & Outstanding Issues

1. **Unverified Runtime & Test Execution**: `flutter analyze` and `flutter test` (20 files, 124 tests) require execution on a configured Flutter SDK machine.
2. **Security Weaknesses**: Custom 1,000-round SHA-256 password KDF (`SEC-P1-01`), plaintext `SharedPreferences` session token (`SEC-P1-02`), UI-exposed local reset code (`SEC-P1-03`), plaintext `users` credential export in JSON backups (`SEC-P1-04`), and automatic `demouser`/`demo123` seeding in `onOpen` (`SEC-P1-05`).
3. **Missing Security Controls**: SQLCipher DB encryption, `local_auth` biometric unlock, 4-digit PIN lock, and inactivity auto-timeout are `NOT IMPLEMENTED`.
4. **Multi-User Isolation Gaps**: `budgets` table lacks `user_id`; `ReportsScreen`, `SettingsRepository.exportTransactionsCsv`, unlinked goals, and pending recurring payments do not isolate by user.
5. **Backup Restore & Atomicity Bugs**: `importBackupJson` has column-name mismatches on `investments`/`financial_goals` and nullifies `NOT NULL` columns (`AUD-08`); `LoanRepository.recordLoanRepayment` splits DB mutations across separate transactions (`AUD-07`).
6. **Destructive Startup Cleanup**: `cleanUntokenizedData()` deletes untokenized accounts on every database open (`AUD-01`, `AUD-13`).
7. **Platform & Feature Gaps**: Web target is unsupported (`AUD-05`); Daily Reminder has no OS notification scheduler; multi-currency accounts lack exchange-rate conversion (`AUD-11`); Android `release` build uses debug signing (`build.gradle.kts`).

---

## 4. Observed Git Release & Commit History (Evidenced)

No external release changelog or verified binary distribution log exists in the repository beyond Git tags and commits. Key recent commits on branch `trupti`:

| Commit | Summary (from `git log`) |
|---|---|
| `18dd7fc` | Added `run.md` and `docs/01_Repository_Analysis.md` |
| `c1fa16a` | Added `SettingsRepository` export, import, and backup functionality |
| `cb931cf` | Added `main.dart`, `SettingsRepository`, and animated `SplashScreen` |
| `9825723` | Added `SettingsRepository` and data export tests (`data_export_test.dart`) |
| `eb37f81` | Added GitHub Actions workflow for multi-platform release builds |
| `59b4251` | Added UI screens, repositories, providers, and charting widgets |
| `4c1c618` | Restricted `release.yml` trigger to published releases and `v*` tags |
| `c08a0e2` | Fixed FK constraint order on account adjustment and enabled folder data for Windows portable zip |
| `5ef1a23` | Simplified login screen copy and removed demo credential display |
| `1205c5f` | Removed account token displays from Accounts and Transactions screens |

---

## 5. Future Release Recommendations

- **v1.0.x Stabilization Patch**: Fix `AUD-07` (loan repayment atomicity), `AUD-08` (JSON restore column mapping), `AUD-01` (replace `cleanUntokenizedData` with safe migration), remove `_ensureDemoUser` from `onOpen`, configure Android release signing, and add `flutter test` to CI.
- **v1.1.0 Security Hardening**: Upgrade KDF to Argon2id/PBKDF2, move session tokens to secure storage, exclude/encrypt credentials in JSON backups, enforce `user_id` isolation across all tables/queries, and add `local_auth` / PIN lock / SQLCipher evaluation.
- **v2.0.0 Optional Multi-Device Sync**: Introduce integer minor-unit money representation, `sync_outbox` + revisions, backend REST API, and private attachment object storage.

---

## 6. Related Documents

- [08 - Test Execution & Performance Report](08_Test_Execution_Performance_Report.md)
- [09 - Production Deployment Guide](09_Production_Deployment_Guide.md)
- [14 - Project Completion Report](14_Project_Completion_Report.md)
