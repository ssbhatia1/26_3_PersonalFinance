# 05 - Database Design

## 1. Purpose

This document describes the existing local SQLite database and the proposed
database design required to support optional online synchronization.

The existing SQLite database remains the local operational database.

The proposed cloud database is an additional capability.

## 2. Existing Database

The inspected application uses SQLite through sqflite and
sqflite_common_ffi.

The inspected database schema version is 9.

Database initialization and migration logic are managed through AppDatabase.

## 3. Existing Tables

The repository analysis identified the following 17 tables:

| No. | Table | Purpose |
|---|---|---|
| 1 | accounts | Financial accounts |
| 2 | categories | Transaction categories |
| 3 | transactions | Income and expense records |
| 4 | budgets | Budget information |
| 5 | recurring_transactions | Recurring financial activities |
| 6 | loans | Loan information |
| 7 | loan_repayments | Loan repayment records |
| 8 | financial_goals | Financial targets |
| 9 | audit_logs | Audit history |
| 10 | settings | Application settings |
| 11 | users | Local user records |
| 12 | user_sessions | Local session information |
| 13 | sensitive_tokens | Sensitive token information |
| 14 | attachments | Attachment metadata |
| 15 | payment_records | Payment information |
| 16 | investments | Investment information |
| 17 | account_adjustments | Account balance adjustments |

Note: This is an inventory of identified table names. Exact column definitions,
constraints, and indexes must be verified against the actual CREATE TABLE
statements in the repository before implementation.

## 4. Existing Database Characteristics

- SQLite is used for local persistence.
- The inspected database schema version is 9.
- Desktop database initialization uses sqflite_common_ffi.
- Foreign key enforcement is enabled in the normal database configuration.
- Database creation and upgrades are handled by AppDatabase.
- Transaction amounts use Dart double in the inspected model.
- The transactions table does not have a direct user ownership field in
  the inspected schema.

## 5. Ownership and Relationships

Ownership is critical when financial data is synchronized to a cloud backend.

The inspected accounts table contains user_id.

The inspected transactions table does not contain a direct owner/user field.

Before implementing cloud synchronization, the project must define how
ownership is enforced for every financial entity.

Recommended rules:

- Every financial record must belong to one authenticated user.
- Child records must inherit ownership through validated parent relationships
  or an explicit owner identifier.
- The backend must verify ownership on every read and write.
- Client-supplied owner IDs must never be trusted as authorization.

## 6. Proposed Cloud Database

PostgreSQL is a proposed cloud database option.

The cloud schema should support:

- User identities.
- Device registrations.
- Financial accounts.
- Categories.
- Transactions.
- Budgets.
- Recurring transactions.
- Loans and repayments.
- Financial goals.
- Investments.
- Attachments.
- Audit records.
- Synchronization revisions.

The final schema must be approved before migrations are written.

## 7. Proposed Synchronization Metadata

The following fields are proposed additions or equivalents.
They are not confirmed existing columns.

| Field | Purpose |
|---|---|
| sync_id | Stable synchronization identifier |
| owner_id | Authenticated record owner |
| server_revision | Server-side record revision |
| local_updated_at | Local modification timestamp |
| server_updated_at | Server modification timestamp |
| sync_status | Pending, synced, or failed |
| deleted_at | Deletion marker for synchronization |

These fields should be introduced through controlled database migrations.

## 8. Transactional Outbox

A local outbox is proposed to ensure changes are not lost before synchronization.

Suggested table: sync_outbox

| Column | Description |
|---|---|
| id | Unique operation identifier |
| entity_type | Financial entity type |
| entity_id | Local entity identifier |
| operation | Create, update, delete |
| payload | Serialized change |
| created_at | Operation timestamp |
| retry_count | Retry attempts |
| status | Pending, processing, synced, failed |
| last_error | Most recent synchronization error |

The financial record update and its outbox entry should be committed in
the same SQLite transaction.

## 9. Money Precision

The inspected TransactionModel uses double for amount values.

Floating-point arithmetic can introduce precision differences.

Before enabling cross-device financial synchronization, define a canonical
money representation.

Recommended options:

- Integer minor units, such as paise for INR.
- Fixed-precision decimal values on the backend.

The conversion rules, currency precision, rounding behavior, and migration
strategy must be documented before changing existing records.

## 10. Conflict Management

Every synchronized record should have a server revision or equivalent
version identifier.

When a device submits an outdated revision:

1. Backend detects the revision mismatch.
2. Backend rejects or marks the conflicting operation.
3. Client retrieves the latest server record.
4. Conflict resolution is performed using an explicit policy.
5. Financial history is preserved.

Silent overwriting of financial records should be avoided.

## 11. Deletion Strategy

Hard deletion can cause deleted records to reappear during synchronization.

A deletion marker or tombstone strategy is recommended.

The system should:

- Record deletion metadata.
- Synchronize deletions to authorized devices.
- Prevent deleted records from being recreated by stale devices.
- Apply retention and cleanup policies carefully.

## 12. Attachment Storage

The current attachment design includes local file paths.

A local path is not portable between devices.

Proposed design:

- Store attachment metadata in the database.
- Store content in private object storage.
- Associate files with authenticated owners.
- Use secure upload and download operations.
- Maintain local cached copies when required.

## 13. Backup and Restore

Backups should contain the required financial data and supported metadata.

Backups must not expose:

- Password hashes and salts.
- Refresh tokens.
- Access tokens.
- Session secrets.
- Password reset secrets.

Backup encryption and restore validation should be considered.

## 14. Migration Strategy

Database changes must be introduced incrementally.

1. Review existing schema version 9.
2. Inspect all CREATE TABLE statements.
3. Identify existing primary and foreign keys.
4. Design migration scripts.
5. Back up existing local data.
6. Apply migrations in a test environment.
7. Validate existing financial records.
8. Test rollback and recovery strategies.

## 15. Database Acceptance Criteria

- Existing local financial records remain intact.
- Database migrations execute successfully.
- Ownership relationships are enforced.
- Financial amounts remain accurate.
- Synchronization metadata is consistent.
- Duplicate operations are handled safely.
- Deletions propagate correctly.
- Backup and restore protect sensitive information.

## 16. Final Design Decision

SQLite remains the local operational database.

PostgreSQL is a proposed cloud database for multi-device synchronization.

The exact cloud schema and local migrations must be finalized only after
the existing schema has been fully verified.
