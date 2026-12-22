# Data Dictionary

**Conventions:** Target logical model for both SQLite and PostgreSQL. All owned records use immutable text IDs; new IDs are UUID strings. `owner_id` is the local profile ID in SQLite and the authenticated user ID centrally. All monetary values are integer minor units paired with ISO 4217 currency code. UTC timestamps are RFC 3339 instants.

## 1. Identity and Synchronization

| Entity | Key fields and constraints | Ownership / relationships | Retention and notes |
|---|---|---|---|
| `users` | `id` PK; normalized `email` unique where present; `full_name`; `created_at`, `updated_at`; `deleted_at` | Root owner for user-owned data | Local auth credential fields remain local-only; never sync password hash, salt, reset token, session token, or secret |
| `devices` | `id` PK; `owner_id` FK; `device_id`; platform/name; created/last-seen/revoked timestamps; unique `(owner_id, device_id)` | Belongs to one user | Revoke rather than delete while audit/sync references exist; secrets stored in OS secure storage |
| `sync_outbox` (SQLite) | `id` PK/mutation UUID; owner/device; entity type/id; operation; payload version; idempotency key unique per owner; attempts/retry time/status | Owner and device scoped | Durable until acknowledged or explicitly quarantined; payload excludes secrets |
| `sync_metadata` / `sync_receipts` | owner, device, entity ID/type, server revision, last acknowledged mutation/cursor, idempotency key unique per owner | References user/device and optionally synchronized entity | Receipt retention must exceed maximum supported offline retry window |

## 2. Financial Entities

| Entity | Key fields and constraints | Ownership / relationships | Retention and notes |
|---|---|---|---|
| `accounts` | `id` PK; `owner_id` FK; name/type/status; `opening_balance_minor`, `current_balance_minor`; `currency_code`; credit limit/interest fields; created/updated/deleted/revision | Belongs to user | Balance is a maintained projection checked against ledger; preserve tombstones for sync |
| `categories` | `id` PK; `owner_id` FK; name/type/icon/color/parent category | Belongs to user; parent composite FK within same owner | Seed default categories per user; soft-delete or prevent removal while referenced |
| `transactions` | `id` PK; `owner_id`; source/destination account; category; `type`; `amount_minor`; `currency_code`; optional destination minor amount/currency/exchange quote; `occurred_at_utc`; `local_date`; `timezone_id`; status; recurring ID; created/updated/deleted/revision | Source/destination/category composite owner FKs | Transfers are type `transfer`; checks require distinct accounts and valid destination. Preserve history through audit/reversal/tombstone |
| `budgets` | `id` PK; owner; scope; optional category/account; period type/start/end; amount minor/currency; recurring/deleted/revision | Owner-scoped; category/account composite FKs | Unique policy for overlapping periods must be decided by product semantics; use calendar dates |
| `recurring_transactions` | `id` PK; owner; source/destination accounts; category; type; amount minor/currency; frequency/interval; start/end/next execution date; active/revision | Owner-scoped; account/category composite FKs | Retain disabled/tombstoned schedule while payment history references it |
| `payment_records` | `id` PK; owner; schedule/transaction IDs; source/destination; type; amount minor/currency; due date/status/execution date; failure reason | Owner-scoped and same-owner related | Idempotent schedule-period key prevents duplicate generation |
| `loans` | `id` PK; owner; account; borrower/lender; type; principal/outstanding minor; rate; term; currency; start/status/revision | Account belongs to same owner | Keep historical loan state and repayment linkage; rates are not money |
| `loan_repayments` | `id` PK; owner; loan/account/transaction; payment/principal/interest minor; currency; payment date; created timestamp | Same-owner FK to loan/account/transaction; unique linked transaction when one repayment per transaction | Check total equals principal plus interest in same currency |
| `financial_goals` | `id` PK; owner; name; target/current minor; currency; target date; optional linked account; completion status | Same-owner account FK | Preserve completion/deletion history |
| `investments` | `id` PK; owner; name/type; optional account; invested/current/maturity amount minor; currency; rate; start/maturity dates; status/revision | Same-owner account FK | Separate valuation currency and original investment currency if needed; don't aggregate without conversion |

## 3. Attachments, Audit, and Preferences

| Entity | Key fields and constraints | Ownership / relationships | Retention and notes |
|---|---|---|---|
| `attachments` | `id` PK; owner; optional transaction/account; file name/type/size; storage reference; SHA-256 checksum; uploaded timestamp; deleted timestamp | At least one parent required; same-owner relationships | Local `storage_ref` is app-managed path; central is opaque object key. Backup must bundle bytes or state clearly that metadata-only export is not a full backup |
| `audit_logs` | `id` PK; owner; actor/device; entity type/id; action; prior/new JSON; occurred UTC; correlation ID; revisions | Append-only logical relationship; avoid cascading deletion | Redact credentials and sensitive payload fields; retention policy is explicit |
| `settings` | `id` PK; owner; namespace/key; JSON value; created/updated; unique `(owner_id, namespace, key)` | User-owned preference | Secrets and tokens are excluded; device-only preferences may also carry device scope |

## 4. Existing-to-Target Mapping

| Existing table/field | Target mapping | Migration concern |
|---|---|---|
| `accounts.id`, other text IDs | Preserve exact value; new IDs UUID strings | Some existing values may be prefixed, not UUIDs |
| `accounts.user_id` | Required `owner_id` | Nullable/orphan ownership requires explicit user assignment; never silently default to a demo profile |
| `accounts.current_balance REAL` | `current_balance_minor` | Compare with ledger-derived balance and retain original until verified |
| `transactions.amount REAL` | `amount_minor` + `currency_code` | Historical currency may be inferred only from source account; report exceptions |
| transaction `type='transfer'` | Same transaction entity with destination and transfer checks | Detect invalid/missing/same-account destinations before constraint enforcement |
| `budgets` with no owner | Add owner and optional account scope | Assign existing budgets only after profile ownership is approved |
| `financial_goals` / `investments` without consistent owner | Add owner and preserve linked-account relation | Orphan and unlinked rows need a review/quarantine policy |
| Global `settings` | User/device scoped settings | Decide which preferences are global vs per profile/device |
| `audit_logs` | Append-only owner-scoped audit events | Existing logs may lack owner/device; map based on referenced row only when unambiguous |
| `sensitive_tokens` | Replace/deprecate after tokenization review | Not financial ledger identity; keep separate from sync metadata |

## 5. Currency and Time Semantics

- Currency codes use uppercase ISO 4217 alphabetic codes.
- Amount scale follows a versioned currency-exponent registry.
- UTC instants are stored separately from calendar dates.
- Store IANA timezone IDs for date interpretation; do not store only a numeric offset.
- Database timestamps represent instants, not local wall-clock strings.

## 6. Existing Sensitive Data

Current local user rows include full name, email, password hash/salt, and reset token fields. Accounts contain financial balances, institution, masked reference, and notes. Transactions include payee/payer, descriptions, reference number, and notes. Attachments expose local file paths. These are sensitive personal/financial data; the current local DB and JSON backup are not encrypted at rest. PCI card data should never be stored; retain only a verified masked reference. Never transfer local credential fields to PostgreSQL.
