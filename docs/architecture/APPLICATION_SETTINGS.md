# Application Settings — Module 24

## Architecture and ownership

Application settings remain separate from financial entity synchronization.
The SQLite `settings` table is a device-local key/value store, not a per-user
table. Theme, display-currency symbol, and local reminder schedule therefore
remain device-local. No password, access token, refresh token, biometric value,
encryption key, or other credential belongs in this table or a settings retry
queue.

PostgreSQL has an authenticated account-level settings API backed by the
owner-scoped JSONB `settings` row. Flutter does not call this API, so these
preferences are not currently mirrored to SQLite and are not synchronized
across devices. Notification preferences use a separate backend API and
namespace; they are not the local daily reminder.

## Current setting contract

| Setting | Type / accepted values | Default | Owner and storage | Consumer/status |
|---|---|---|---|---|
| Theme mode (`theme_mode`; API `themeMode`) | `light`, `dark`, `system` | Local `light`; API `system` | Device-local SQLite; API also accepts account value | Root Flutter theme; tested for immediate provider state and SQLite reopen |
| Display currency (`currency`; API `defaultCurrency`) | Local display symbol: ₹, $, €, £, ¥. Backend: supported uppercase ISO currency code | Local ₹; API INR | Device-local display only; backend account preference separate | Formatting symbol only; never converts an account balance |
| Daily reminder enabled/time | Boolean string and `HH:mm` string | Disabled; 20:00 | Device-local SQLite and OS schedule | Local notifications; permission and schedule failures remain visible |
| Date/number/language, calendar, view/sort, privacy, and backup options | Legacy typed values retained by existing provider/repository | Existing defaults retained | Device-local SQLite | Controls are hidden because no corresponding application behavior is implemented. Existing rows are not deleted or rewritten. |
| Backend account preferences | See API contract below | Returned by backend defaults | PostgreSQL JSONB, keyed by authenticated owner | Backend-only for now; not Flutter-integrated or synchronized |
| Backend notification preferences | Typed preference DTO | Enabled defaults in backend service | PostgreSQL JSONB, keyed by authenticated owner | Backend notification service only; separate from device reminder |

### Backend account preference values

`GET/PUT /api/v1/users/me/settings` uses an authenticated principal and the
following supported `values` keys: `themeMode`, `defaultCurrency`, `dateFormat`,
`numberFormat`, `language`, `firstDayOfWeek`, `financialYearStartMonth`,
`dashboardView`, `transactionView`, `transactionSort`, `decimalPrecision`,
`hideAmounts`, `confirmDestructiveActions`, `autoBackupEnabled`,
`backupFrequency`, and `backupRetentionDays`.

Validation accepts theme `light|dark|system`; a Java-recognized uppercase ISO
currency code; date format `dd/MM/yyyy|MM/dd/yyyy|yyyy-MM-dd`; number format
`decimal|grouped`; language `en`; first day 1–7; financial-year month 1–12;
dashboard `overview|cash_flow`; transaction view `list|calendar`; sort
`date_desc|date_asc|amount_desc|amount_asc`; decimal precision 0–6; booleans for
the three Boolean preferences; backup frequency `manual|daily|weekly`; and
retention 1–100. Null, unknown keys, wrong types, fractional integers, and
out-of-range values are rejected. Updates are partial; PostgreSQL merges the
patch into the existing JSONB row using an upsert so different concurrent keys
are not lost by a client-side read/replace race.

These server values do not imply functional Flutter behavior. For example,
`autoBackupEnabled` is persisted by the backend contract but there is no
automatic backup scheduler in the app.

## SQLite persistence and compatibility

SQLite remains at schema version 14. The existing `settings(key, value)` table
is unchanged. Provider loading now validates persisted values and uses the
established default if a value is malformed. Existing legacy keys are retained;
no database migration is required for this settings slice. `setSettings` uses
one SQLite transaction for a group of changes.

Theme, display currency, and reminder settings work offline. There is no
account-level preference retry queue. The Module 23 profile retry data continues
to use its local-owner-specific key and is not part of this contract.

## Notifications and backup

The daily reminder is an OS-local recurring notification with stable ID 1001.
Enabling requests platform permission and schedules only after permission is
granted. Disable cancels the schedule; time changes replace the schedule. UI
state and SQLite persistence update only after the requested operation
succeeds. Errors are surfaced in the reminder UI. Remote push delivery is not
configured.

The app continues to support manual local backup/export and restore. The
automatic-backup preference controls were removed from the active Preferences
screen because no scheduling/retention executor exists. No manual backup flow
was removed. Exported settings use the repository's current sensitive-key
filter; this remains a key-substring blacklist rather than an allowlist.

## Tests and verification

Focused Flutter tests use temporary SQLite files and cover default/malformed
settings, theme persistence across a database reopen, currency validation,
transactional multi-key writes, reminder permission denial, enable/disable,
time rescheduling, scheduling failure, malformed persisted reminder time, and
reminder configuration restoration after a database reopen.

The backend service unit tests cover settings value types/ranges, unknown/null
values, defaults in the response, and the atomic JSONB merge-upsert query. They
did not execute because Maven test compilation is blocked by two existing
constructor-arity errors in `AccountAdjustmentServiceTest`; the production
backend sources compiled successfully. The PostgreSQL upsert must be exercised
against the dedicated integration database when that environment is available;
no development or production database may be used for this verification.

On 2026-12-24, the two new focused Flutter test files passed 11/11. A broader
regression invocation reported 81 passed and 5 failed across backup,
dashboard, account-management, and tutorial test files. The reported issues
were a backup entity-count expectation mismatch (expected 11, got 14), two
dashboard empty-state text expectations, an account test loan type rejected by
the repository, and a missing connectivity platform plugin in a tutorial test.
`data_export_test.dart` and `dashboard_minimal_test.dart` reproduced their
failures in separate runs; whether all failures predate this slice has not been
established. Final Dart formatting completed with 0 changed files, and direct
analysis of the eight changed Dart files reported no issues.

## Known limitations

- Flutter settings remain device-local; backend account settings have no Flutter
  API integration, multi-device sync, retry, or conflict UX.
- Legacy preferences with no functional consumer are preserved but hidden.
- Automatic backup scheduling and retention are not implemented.
- The notification service uses the `timezone` package's `tz.local`, but the
  app does not currently resolve the operating system's IANA time-zone ID. DST
  and cross-time-zone reminder correctness need platform-level verification.
- Focused provider tests use a fake notification driver and do not verify OS
  permission prompts or delivery on real devices.
- PostgreSQL-backed settings persistence and concurrent upsert execution need
  integration verification.
