# Local backup and restore

The Flutter application remains the owner of backup and restore. The backend backup package is scaffolding only; there is no backup table or cloud-storage provider, and no backend endpoint is added. Creating or restoring a local backup does not require network access.

## Current file format

New exports use a JSON envelope with format version 2 and the current SQLite schema version. It contains the financial tables, settings, account adjustments, and attachment metadata. Existing attachment files are embedded as Base64 with per-file SHA-256 hashes. The manifest contains creation time, application version, row counts, and a SHA-256 digest over the complete data payload. Validation checks the digest, schema version, table shapes, and foreign-key relationships before restore begins.

Legacy version 1 and pre-manifest JSON files remain importable. They do not have cryptographic integrity metadata. New writes preserve soft-deleted financial rows so they remain recoverable.

Authentication users, password hashes, salts, reset tokens, active sessions, and tokenized secrets are omitted from new exports. This prevents secrets from being placed in plaintext backups. Therefore, a backup does not provision a login profile on a fresh installation; restore uses profiles already present on the device. Legacy imports may still contain credential fields and should be treated as sensitive files.

## Restore behavior

Restore is a merge: records with matching IDs are updated and records absent from the backup are retained. The settings flow and pre-login restore flow request explicit confirmation. Before restore, the app writes a logical recovery backup to a `backups/pre_restore_*.json` file beside the active database; in-memory test databases skip this disk snapshot. The import is performed in a single SQLite transaction with foreign keys enabled. Existing rows are updated in place instead of delete-and-reinsert, preserving dependent records. A database error rolls back database writes. Embedded attachment files are written beneath the app's attachment directory using generated directory names; if the database transaction fails, files created during that attempt are removed on a best-effort basis.

## Security and remaining work

The current JSON backup is not encrypted. Do not store it in shared or untrusted locations. Password-based authenticated encryption is not implemented because the project has no backup key-management or encryption workflow. A suitable next format should encrypt the complete payload with AES-256-GCM, derive a per-backup key from a user-entered passphrase using a slow password KDF, use fresh random salt and nonce values for every backup, authenticate the manifest, and never store the passphrase or derived key. That design needs cross-platform cryptographic review and explicit UI for password entry and recovery.

There is no in-app backup catalog for listing, previewing, or deleting saved files. Users choose a local destination when saving and select a file when restoring. A pre-restore recovery file is created automatically, but there is no recovery picker/restore workflow yet. Attachment files left behind by abrupt process termination may require cleanup, while the active database remains transactionally consistent.

The JSON export is a logical backup, not a byte-for-byte SQLite image. It excludes audit logs and sync infrastructure tables. Cross-device profile migration, encryption, backup catalog operations, and cloud backup are not implemented. No database migration was needed; SQLite schema version remains 11 and PostgreSQL Flyway migrations are unchanged.
