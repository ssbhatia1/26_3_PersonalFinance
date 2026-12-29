# Module 32 — Encrypted Backup and Restore Contract

**Phase:** 32.1 — Secure Encryption and Versioned Backup Foundation
**Scope:** Local export/restore only. Cloud storage and synchronization are out of scope.

## Existing backup architecture reused

The encrypted file wraps the existing `SettingsRepository.exportFullBackupJson` output; it does not define a second database serializer. That JSON remains the source of truth for record selection, the v2 manifest, schema version, row counts, SHA-256 checksum, and attachment embedding.

On restore, the envelope is authenticated and decrypted first. The resulting JSON then goes through `BackupValidationService` and the existing `SettingsRepository.importBackupJson` transaction. This retains legacy JSON support, owner-aware note handling, relation checks, attachment restoration, and rollback/cleanup behavior. `settings_provider.dart` remains the bridge to the existing settings repository and reloads account/transaction state after a successful import.

## Encrypted envelope version 1

The saved `.pfbackup` file is UTF-8 JSON with these fields:

```json
{
  "format": "personal-finance-encrypted-backup",
  "version": 1,
  "contentType": "application/json",
  "cipher": "AES-256-GCM",
  "kdf": {
    "algorithm": "PBKDF2-HMAC-SHA256",
    "iterations": 600000,
    "keyBits": 256,
    "salt": "base64-encoded 16 random bytes"
  },
  "nonce": "base64-encoded 12 random bytes",
  "ciphertext": "base64-encoded ciphertext",
  "tag": "base64-encoded 16-byte GCM tag"
}
```

The plaintext is the existing complete backup JSON encoded as UTF-8. A new random salt and a fresh cryptographically secure AES-GCM nonce are generated for each encryption. The password is processed by PBKDF2-HMAC-SHA256 for 600,000 iterations to derive a 256-bit key. This is the OWASP-recommended PBKDF2-HMAC-SHA256 work factor. AES-GCM's authentication tag is 128 bits.

The canonical authenticated additional data contains the format, version, content type, cipher, complete KDF header (including salt and work factor), and nonce. These fields cannot be changed without authentication failure. Unknown envelope/KDF fields and unsupported versions or parameters are rejected before key derivation. The ciphertext and tag are also checked by AES-GCM. The inner v2 SHA-256 checksum remains an additional corruption check, not an authenticity mechanism by itself.

The envelope is bounded to 700 MiB and decrypted backup content is bounded by the existing 512 MiB JSON limit. KDF parameters are exact for envelope version 1, avoiding attacker-controlled work-factor increases or downgrades.

## Passphrase and key lifecycle

- Creating a backup requires a passphrase of at least 12 characters and a matching confirmation.
- Restoring requires the passphrase but does not store it or the derived key.
- A fresh key is derived from the entered passphrase and envelope salt for each operation; the in-memory key object is destroyed in a `finally` block.
- `cryptography_flutter` is enabled at app startup to use platform cryptographic APIs where available, with package fallbacks on other supported platforms.
- The passphrase remains an immutable Dart string while the operation is running and cannot be reliably zeroized by Dart. The UI obscures input and clears/disposes its controllers after use.
- Flutter secure storage is not used for backup keys or passphrases. Backups must be portable across devices, and persisting a device-bound key would undermine that property. Existing secure storage remains unrelated to this backup key lifecycle.
- Passphrase loss is unrecoverable. There is no recovery key, server escrow, or password reset path. A wrong passphrase and a modified ciphertext/metadata produce the same authentication failure message.

### Passphrase rotation

Rotation is re-encryption: authenticate/decrypt the existing envelope with the old passphrase, encrypt the unchanged JSON under a newly derived key, fresh salt, and fresh nonce using the new passphrase, then save the returned envelope as a new file. `rotatePassphrase` implements this without touching the database. Keep the new file verified before deleting any old copy; this phase does not automatically delete backups.

## Restore validation and failure safety

Before calling the database import path, the app validates the envelope shape, exact algorithms/parameters, field encodings and sizes, and GCM authentication. The existing backup validator then checks plaintext JSON structure, supported database schema version, v2 table coverage/counts/checksum, and table relationships. Account and budget owner IDs must reference users present in the backup; note ownership is checked against that user list and then checked/remapped by the existing transactional importer. Inline attachment data is base64-decoded and its SHA-256 checksum and size are checked during validation, before database import begins.

The existing importer applies records within one SQLite transaction. Its current pre-restore recovery snapshot is written to the app-private backups directory before that transaction; attachment files created during restore are tracked and removed if the transaction fails. A database error rolls back prior row updates. A malformed/tampered encrypted file cannot reach the import method because decryption/authentication fails first.

This phase does not alter the SQLite schema or migration version. It does not encrypt the live database or the existing app-private pre-restore recovery snapshot at rest.

## Legacy plaintext compatibility

Existing version-2, version-1, and pre-manifest JSON backup formats remain restorable through the existing validation/import path. The Backup & Restore center identifies plaintext JSON and requires an explicit warning confirmation before import; SHA-256 in a plaintext file does not authenticate its source. New file exports from the Backup & Restore center are `.pfbackup` encrypted envelopes. Plaintext JSON preview/copy in the export dialog is retained only behind an explicit disclosure confirmation. Older Settings actions route into the same center rather than saving/restoring JSON directly.

Encrypted envelope versions other than version 1 are rejected. There is no fallback from a malformed encrypted envelope to plaintext import.

## Tests and limits

Focused tests cover authenticated round trip, wrong passphrase, ciphertext and metadata tampering, invalid nonce, unsupported format version, unique nonce generation, corrupt decrypted JSON, attachment checksum rejection, legacy JSON compatibility, passphrase rotation, and transactional rollback after a failed restore. Unit tests use a reduced PBKDF2 work factor only through a constructor marked `@visibleForTesting`; production construction always uses 600,000 iterations.

The foundation does not provide cloud upload/download, multi-device synchronization, subscription restrictions, account recovery, or protection against a compromised device or a user who deliberately exports/copies plaintext JSON. Those require later phases or separate threat-model work.

## References

- [Dart cryptography package](https://pub.dev/packages/cryptography)
- [Flutter cryptography platform package](https://pub.dev/packages/cryptography_flutter)
- [OWASP Password Storage Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html)
