# 07 - Security & RBAC Documentation

| Metadata | Details |
|---|---|
| **Document ID** | SEC-007 |
| **Project** | Personal Finance Management System (`personal_finance`) |
| **Version** | 1.0 |
| **Document Status** | Complete (Static Security Audit) |
| **Review Status** | Pending Security & Stakeholder Review |
| **Repository Branch** | `trupti` |

---

## 1. Executive Security Summary

This document audits the authentication, cryptographic, session, data isolation, backup, and authorization controls verified in the `personal_finance` repository.

**Critical Finding Summary**:
- Core local authentication, password salting/hashing, session tracking, and account reference masking exist in source.
- However, **several PRD/feature-documented security controls (SQLCipher at-rest encryption, `local_auth` biometric lock, PIN lock, and inactivity auto-timeout) are `NOT IMPLEMENTED`**.
- **Significant security weaknesses** were identified in password KDF strength, session token storage, local password reset exposure, plaintext credential export in JSON backups, seeded default credentials, and incomplete multi-user isolation.

---

## 2. Authentication Implementation (`IMPLEMENTED` — With Weaknesses)

### 2.1 Registration & Login (`AuthRepository`)

- **Registration (`AuthRepository.register`)**: Validates email format (`@` and `.`), username (`>= 3` chars), password (`>= 6` chars), full name, and uniqueness of lowercased email and username. Generates a UUID `id`, random 16-byte Base64URL salt (`CryptoUtils.generateSalt`), and password digest (`CryptoUtils.hashPassword`).
- **Login (`AuthRepository.login`)**: Queries `users` by lowercased `email` or `username`, verifies password via `CryptoUtils.verifyPassword`, issues a 256-bit random hex session token valid for **30 days**, inserts into `user_sessions`, and saves `app_session_token` in `SharedPreferences`.

### 2.2 Password Storage & Cryptographic Review (`lib/core/security/crypto_utils.dart`)

| Aspect | Verified Implementation | Security Assessment |
|---|---|---|
| **Salt Generation** | `Random.secure()` generating 16 bytes encoded via `base64Url` (`CryptoUtils.generateSalt`) | Acceptable CSPRNG salt per newly registered/reset user. **Exception**: Seeded demo user `usr_demo_primary` uses hardcoded static salt `'s4lt_d3m0_2026'` (`seed_data.dart` L174). |
| **Password Hashing** | Custom loop: `sha256('$password::$salt')` iterated `1000` times (`sha256.convert(digest.bytes + key)`) (`CryptoUtils.hashPassword` L17–L26) | **WEAK KDF**: Not a standard memory-hard or standardized password KDF (Argon2id, scrypt, bcrypt, or high-iteration PBKDF2-HMAC-SHA256). 1,000 raw SHA-256 rounds are trivially brute-forced on modern GPUs. |
| **Comparison** | `calculated == expectedHash` (`CryptoUtils.verifyPassword` L31) | Not constant-time (minor on local device, relevant if moved server-side). |
| **Password Policy** | Minimum 6 characters (`auth_repository.dart` L145, `auth_screen.dart` L651) | Weak minimum length; no complexity or breached-password checks. |

### 2.3 Password Reset (`AuthRepository.requestPasswordReset`, `resetPassword`)

- Generates a 6-digit numeric code via `Random.secure()` (`100000`–`999999`) with a 15-minute expiry (`reset_token`, `reset_token_expiry` in `users`).
- **Exposed Reset Code Risk**: `AuthRepository.requestPasswordReset()` returns the plaintext 6-digit `resetToken` to `AuthNotifier`, which stores it in `AuthState.lastResetCode` and displays it in `AuthState.infoMessage` (`'Your reset code is: $code'`), and `AuthScreen._handleForgotPassword()` auto-fills `_resetTokenController.text = code` (`auth_screen.dart` L98). Anyone with access to the device screen can reset any local user's password knowing only their email address without proving email ownership or current credentials.

---

## 3. Session Management (`IMPLEMENTED` — Local Only)

- **Token Generation**: `CryptoUtils.generateSessionToken()` generates 32 random bytes via `Random.secure()` formatted as 64 hex characters (256-bit entropy).
- **Storage**: Stored in SQLite `user_sessions` (plaintext token as `PRIMARY KEY`) and in `SharedPreferences` under key `'app_session_token'`.
- **Lifetime & Restoration**: 30-day fixed expiry (`Duration(days: 30)`). `restoreSession()` checks token presence in `SharedPreferences` and non-expiry in `user_sessions`.
- **Logout**: `AuthRepository.logout()` deletes the matching `user_sessions` row and removes `app_session_token` from `SharedPreferences`; `AuthNotifier.logout()` calls `_resetFinancialData()` to clear Riverpod states.
- **Session Gaps**:
  - `SharedPreferences` is **plaintext storage** (XML/plist/JSON on disk), not platform-encrypted secure storage (`flutter_secure_storage` / Keychain / Keystore / DPAPI).
  - No inactivity auto-lock or screen-lock timeout exists (`NOT IMPLEMENTED`).
  - No "Sign out all devices" / bulk session revocation exists.

---

## 4. Biometric, PIN Lock & Encryption Status

| Claimed Control (in `prd.md` / old `features.md`) | Actual Repository Evidence | Status |
|---|---|---|
| Local Biometric Authentication (`local_auth`) | Absent from `pubspec.yaml` and `lib/` | `NOT IMPLEMENTED` |
| 4-Digit PIN Lock & Timeout | Absent from `pubspec.yaml` and `lib/` | `NOT IMPLEMENTED` |
| SQLite Database Encryption at Rest (`sqlcipher_flutter_libs`) | Absent from `pubspec.yaml`; `AppDatabase` uses standard unencrypted SQLite | `NOT IMPLEMENTED` |
| Encrypted Local Backup Files | `SettingsRepository.exportFullBackupJson()` outputs plaintext indented JSON | `NOT IMPLEMENTED` |
| Account Reference Masking & Surrogate Tokens | `CryptoUtils.tokenizeSensitiveReference()` masks to `•••• XXXX` and stores `tok_...` in `accounts.account_token` and `sensitive_tokens` | `IMPLEMENTED` |

> [!WARNING]
> Despite UI copy in `responsive_scaffold.dart` L196 (`"Your financial records remain encrypted and safely stored in your local SQLite vault"`) and `profile_settings_screen.dart` L528 (`"cryptographically protected"`), the local SQLite database file (`personal_finance_app.db`) is **not encrypted at rest**.

---

## 5. Sensitive Data Handling & Backup Security

### 5.1 Exposed Credentials in JSON Backups (`SettingsRepository.exportFullBackupJson`)

`exportFullBackupJson()` queries and serializes the entire `users` table (`settings_repository.dart` L117, L153):
- Exports `id`, `email`, `username`, `full_name`, `password_hash`, `salt`, `reset_token`, `reset_token_expiry` in **unencrypted plaintext JSON**.
- Also exports `accounts.account_token` and `attachments.file_path`.
- Furthermore, `ExportDataDialog` allows copying the full JSON backup directly to the OS clipboard (`_copyJsonToClipboard`).

### 5.2 Deterministic Hashing of Card/Account Numbers (`CryptoUtils.tokenizeSensitiveReference`)

- `tokenizeSensitiveReference` computes `sha256(cleaned)` without a secret key or salt (`crypto_utils.dart` L53) and embeds the first 16 hex characters in `tok_<timestamp>_<hash>`. While the raw card number is not stored, an unsalted SHA-256 prefix over a small input space (like 16-digit card numbers) is susceptible to precomputation/reversal if the surrogate token leaks.

### 5.3 Seeded Demo User (`AppDatabase._ensureDemoUser`)

- `AppDatabase` executes `_ensureDemoUser(db)` on every `onOpen` and `onUpgrade` (`app_database.dart` L90, L98), ensuring `usr_demo_primary` (`demouser` / `demo123`) exists in the `users` table even though the login screen removed the demo hint banner (`5ef1a23`). Anyone attempting `demouser` / `demo123` can authenticate into `usr_demo_primary` (and its `OR user_id IS NULL` legacy queries).

---

## 6. User Data Isolation & RBAC Status

### 6.1 Role-Based Access Control (RBAC)

- **Current RBAC Status**: `NOT IMPLEMENTED` / `NOT APPLICABLE` for single-tier personal accounts. The `users` table has no `role` or `permissions` column; all authenticated users have identical full local access to application screens.

### 6.2 Multi-User Data Isolation Audit

Although `AuthProvider` passes `user.id` to most providers upon login, repository-level enforcement is **incomplete**:

| Module / Table | Ownership Column | Repository / UI Isolation Status | Evidence |
|---|---|---|---|
| `accounts` | `user_id` (`FK -> users.id`) | `IMPLEMENTED` (except `usr_demo_primary` also reads `user_id IS NULL`) | `account_repository.dart` L47–L55 |
| `transactions` | None (joins `accounts.user_id`) | `PARTIALLY IMPLEMENTED` — `getTransactions`, `getCashFlowSummary`, `getCategorySpendingSummary`, `getCategoryIncomeSummary`, `getMonthlyTrends` filter by `userId` when passed; **however**, `getAccountFlowSummary`, `getIncomeBySourceSummary`, `getMultiMonthCategoryTrends`, `ReportsScreen._loadReportData()`, and `SettingsRepository.exportTransactionsCsv()` do **not** filter by `userId`. | `transaction_repository.dart` L792–L1039, `reports_screen.dart` L117–L160, `settings_repository.dart` L51 |
| `budgets` | **None** | `NOT IMPLEMENTED` — `budgets` has no `user_id`; `BudgetRepository` returns all non-deleted budgets across all users. | `database_tables.dart` L80–L93, `budget_repository.dart` |
| `recurring_transactions` & `payment_records` | None (joins `accounts`) | `PARTIALLY IMPLEMENTED` — `getAllRecurring` filters by `userId`, but `getPaymentRecords`, `getUpcomingAndPendingPayments`, and `processDueRecurringTransactions` have no `userId` filter. | `recurring_repository.dart` L148–L703 |
| `loans` & `loan_repayments` | None (joins `accounts`) | `IMPLEMENTED` (with `user_id IS NULL` fallback in `getNetWorthSummary`) | `loan_repository.dart` L29–L37 |
| `investments` | None (joins `accounts`) | `IMPLEMENTED` (for linked accounts; `account_id IS NULL` included for `usr_demo_primary` / net worth) | `investment_repository.dart` L25–L33 |
| `financial_goals` | None (joins `accounts`) | `PARTIALLY IMPLEMENTED` — `getAllGoals` returns `(a.user_id = ? OR a.user_id IS NULL OR g.linked_account_id IS NULL)`, so unlinked goals are visible to **all** users on the device. | `goal_repository.dart` L23–L26 |
| `settings` & `categories` | **None** | Shared device-wide across all users on the device. | `database_tables.dart` |

---

## 7. Security Risk Register & Recommended Remediation

| Finding ID | Severity | Evidence | Risk / Impact | Recommended Remediation |
|---|---|---|---|---|
| **SEC-P1-01** | High | `crypto_utils.dart` L17–L26 | Weak custom 1,000-round SHA-256 password hashing. | Replace with Argon2id or PBKDF2-HMAC-SHA256 (>= 600,000 iterations) / bcrypt, and use constant-time comparison. |
| **SEC-P1-02** | High | `auth_repository.dart` L12, L122 | Session token stored in plaintext `SharedPreferences` and unhashed in `user_sessions`. | Use platform secure storage (`flutter_secure_storage`) and store SHA-256 hash of session tokens in SQLite; shorten session TTL when online sync is added. |
| **SEC-P1-03** | High | `auth_repository.dart` L216–L250, `auth_provider.dart` L146–L151, `auth_screen.dart` L95–L99 | Local password reset returns and auto-fills 6-digit code in UI without identity verification. | For local-only usage, gate reset behind recovery key/passphrase or OS biometric/PIN; for online sync, send codes exclusively via verified server email/MFA. |
| **SEC-P1-04** | High | `settings_repository.dart` L117, L153 | Plaintext JSON backup exports `users` (`password_hash`, `salt`, `reset_token`) and `account_token`. | Exclude credential/session/reset fields from backups (or require user-supplied passphrase encryption with AES-GCM + Argon2id/PBKDF2 key derivation). |
| **SEC-P1-05** | High | `app_database.dart` L98, `seed_data.dart` L173–L189 | `_ensureDemoUser` re-creates `demouser`/`demo123` on every DB open (`onOpen`) with static salt. | Remove `_ensureDemoUser` from `onOpen`; gate demo seeding strictly behind an explicit developer/demo mode flag. |
| **SEC-P2-01** | Medium | `pubspec.yaml`, `lib/` | Documented biometric lock, PIN lock, inactivity timeout, and SQLCipher encryption are absent. | Implement `local_auth`, app PIN/lockscreen, inactivity timer, and evaluate `sqlcipher_flutter_libs` before claiming device-level encryption. |
| **SEC-P2-02** | Medium | `database_tables.dart`, `BudgetRepository`, `ReportsScreen`, `RecurringRepository`, `GoalRepository`, `SettingsRepository` | Cross-user data leakage on shared devices (budgets, unlinked goals, reports, CSV export, pending payments). | Add `user_id` to user-owned tables and require `userId` on all repository queries and exports. |
| **SEC-P2-03** | Medium | `auth_repository.dart` L328, `account_repository.dart` L123 | `CryptoUtils.tokenizeSensitiveReference` uses unsalted SHA-256 prefix. | Use HMAC-SHA256 with a per-user/device secret key or pure random UUID surrogate tokens (`generateAccountToken`). |

---

## 8. Related Documents

- [03 - Database Documentation & ER Diagram](03_Database_Documentation_ER_Diagram.md)
- [06 - Offline Synchronization Documentation](06_Offline_Synchronization_Documentation.md)
- [10 - Backup, Recovery & Rollback Guide](10_Backup_Recovery_Rollback_Guide.md)
- Reference: [07_Security_Architecture.md](07_Security_Architecture.md)
