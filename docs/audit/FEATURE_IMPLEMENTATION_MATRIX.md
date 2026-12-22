# Feature Implementation Matrix

| Area | Classification | Evidence and Gap |
|---|---|---|
| Dashboard/KPIs | IMPLEMENTED | [Dashboard](/C:/Users/trupt/26_3_PersonalFinance/frontend/lib/features/dashboard/presentation/screens/dashboard_screen.dart) renders local summaries and charts. |
| Accounts | IMPLEMENTED | Account CRUD, detail, soft delete, adjustments, and account tokens exist. |
| Income/expense/transfer transactions | PARTIALLY IMPLEMENTED | Atomic balances and reversals exist, but money uses floating point and validation/integrity coverage is incomplete. |
| Categories | IMPLEMENTED | Seeded and custom category CRUD exists. |
| Budgets | PARTIALLY IMPLEMENTED | UI/repository exists, but no `user_id`, inconsistent isolation, and account-scope gaps remain. |
| Recurring transactions | PARTIALLY IMPLEMENTED | Scheduling and catch-up exist, but no OS background scheduler and nested transaction concerns remain. |
| Loans | PARTIALLY IMPLEMENTED | Repayment splitting exists, but repayment workflow is not fully atomic. |
| Investments | IMPLEMENTED | CRUD, P/L, CAGR, totals, maturity, and account deduction exist. |
| Financial goals | PARTIALLY IMPLEMENTED | CRUD/contributions/linked-account sync exist; isolation and import mapping need fixes. |
| Reports | PARTIALLY IMPLEMENTED | Charts and live data exist, but some user isolation, pagination, and UI/report tests fail. |
| Attachments | IMPLEMENTED | Local copy/checksum/delete/preview behavior exists. |
| CSV export/import | PARTIALLY IMPLEMENTED | CSV operations exist; duplicate detection and robust mapping need verification. |
| JSON backup/restore | PARTIALLY IMPLEMENTED | Full export/import exists, but credentials export, attachment omission, mapping defects, and destructive semantics are risks. |
| PDF export | IMPLEMENTED | Statement PDF generation is present. |
| Local auth/profile | PARTIALLY IMPLEMENTED | Registration, login, session, profile, and reset exist; password hashing/reset/session security are weak. |
| Multi-user isolation | PARTIALLY IMPLEMENTED | Accounts and transactions have partial scoping; budgets, goals, reports, CSV, and recurring records are inconsistent. |
| Database encryption | NOT IMPLEMENTED | Plain SQLite with no SQLCipher dependency. |
| PIN lock | NOT IMPLEMENTED | No PIN lock or inactivity timeout. |
| Biometrics | NOT IMPLEMENTED | No `local_auth` dependency or implementation. |
| OS notifications | NOT IMPLEMENTED | Reminder preferences exist, but no notification package or scheduler. |
| Flutter web | NOT IMPLEMENTED | `dart:io` and FFI SQLite assumptions conflict with web. |
| Excel import/export | NOT IMPLEMENTED | No `.xlsx` implementation. |
| Bank statement import | NOT IMPLEMENTED | No categorize-and-map statement workflow. |
| Reconciliation workflow | PARTIALLY IMPLEMENTED | Adjustment history exists; dedicated statement reconciliation UI and reconciliation records are absent. |
| Audit history | PARTIALLY IMPLEMENTED | Transaction audit logs exist; wider entity/device change audit and restore UI are incomplete. |
| Offline core operation | IMPLEMENTED | App uses local SQLite and can operate without network. |
| Cloud synchronization | PLANNED | Package/database placeholders only; no working implementation. |
| Spring REST APIs | NOT IMPLEMENTED | No controller or endpoint implementation; backend security is a placeholder. |
| PostgreSQL entities/migrations | PLANNED | Datasource configuration exists; no schema/migration/entity implementation. |
| Multi-currency conversion | PARTIALLY IMPLEMENTED | Currency codes and a global formatter exist; conversion and true per-account display/reporting are incomplete. |
| Minor-unit money | NOT IMPLEMENTED | SQLite `REAL` and Dart `double` are used throughout. |
| Test suite | NEEDS VERIFICATION | 124 declarations; 111 pass/10 fail observed in a partial run; final run could not be confirmed in persisted output. |
| Static analysis | NEEDS VERIFICATION | 11 warnings; fatal warning analysis exits nonzero. |
| Backend test suite | IMPLEMENTED | 3 backend tests pass. |
| CI validation | PARTIALLY IMPLEMENTED | Static checks exist; Flutter tests are absent from validate workflow. |
| Release builds | NEEDS VERIFICATION | Packaging workflows exist, but generated platforms/signing/build runs are unverified locally. |
