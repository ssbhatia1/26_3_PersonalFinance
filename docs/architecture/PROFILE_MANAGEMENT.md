# Profile management architecture

## Current implementation

Backend profile routes are `GET` and `PUT /api/v1/users/me` and
`POST /api/v1/users/me/password`. The controller derives the user ID from the
authenticated principal. Profile updates accept independently optional
`fullName`, `email`, and `username`; the database enforces case-insensitive
username uniqueness through Flyway V6. The password endpoint verifies the
current password, stores an encoder-produced hash, and revokes active refresh
tokens.

Flutter keeps local profile records in SQLite. For accounts linked to the
backend, the profile screen resolves `local_owner_id` through
`sync_account_links`, checks that the secure session and returned backend
profile agree with `remote_owner_id`, then calls the profile API. Local IDs and
backend IDs are treated as separate identities.

When a profile update encounters a retryable network/server failure, the latest
full name, email, and username are coalesced in the local `settings` table under
a local-owner-specific key and retried before the next financial sync run.
Passwords are not placed in this queue. A linked account's password update
requires the online backend operation to succeed before the local password hash
is changed. Local-only accounts continue to use local profile and password
operations.

## Current verification status

Flutter tests cover local-only password verification, stale local password
reconciliation after a confirmed backend change, linked password rejection and
success, mapping mismatch, missing/orphaned mapping, duplicate local mapping,
retry coalescing, retry ordering, authentication expiry, and queue recovery.
Provider tests inject a fake `BackendSyncClient`; they verify provider logic,
not a live HTTP server. On 2026-12-24, focused formatting completed with no
changes, focused Flutter analysis reported no issues, and the focused
authentication/profile suites passed 40/40 tests.

Backend integration tests cover profile partial updates, duplicate email and
username conflicts, password changes, refresh-token revocation, and the V6
username constraint. Backend source and test compilation passed; the latest
Maven runs reported all compiled classes up-to-date. The PostgreSQL integration
tests were not executed because dedicated `SYNC_PG_TEST_*` values
were unavailable and Docker could not be accessed. Backend runtime behavior and
migration execution therefore remain unverified in this environment. Module 23
must remain partial until those tests run against the dedicated test database.

## Data and security boundaries

- Never derive a remote owner ID from a local SQLite user ID.
- Reject missing or mismatched `sync_account_links` and secure session data.
- Verify the authenticated API's profile ID before profile mutations.
- Never enqueue password, access-token, or refresh-token values with profile
  retry data.
- Leave local-only users usable without creating backend identity links.
- Keep profile updates separate from financial entity push/pull revision feeds.
