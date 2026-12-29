# 07 - Security Architecture

## 1. Purpose

This document defines the existing security observations and proposed security
architecture for the Personal Finance application.

The application must protect sensitive financial information while preserving
its local-first and optional online synchronization capabilities.

## 2. Security Objectives

- Protect user financial information.
- Prevent unauthorized access.
- Protect authentication credentials.
- Enforce user-level data isolation.
- Secure communication between devices and backend.
- Preserve data integrity.
- Protect backup and attachment files.
- Maintain secure offline functionality.

## 3. Existing Security Observations

The repository analysis identified the following:

| Area | Existing Observation | Security Concern |
|---|---|---|
| Authentication | Local SQLite-based authentication | Needs production security review |
| Password Hashing | Repeated salted SHA-256 | Not a recommended password KDF |
| Session Storage | SQLite and SharedPreferences | Token storage requires review |
| Session Duration | 30 days mentioned in inspected logic | Session lifecycle needs review |
| Backup | Full backup includes users table | Potential exposure of credential data |
| Ownership | Not consistently represented across tables | Risk of cross-user data access |
| Attachments | Local file paths | Requires access control and protection |

These observations are based on the inspected repository and should be
verified against the latest source code before implementation.

## 4. Authentication Architecture

The observations below describe areas that still need a broader security
review. Profile-management work has added the authenticated backend profile
routes and refresh-token revocation on password change; see
[`architecture/PROFILE_MANAGEMENT.md`](architecture/PROFILE_MANAGEMENT.md) for
the current implementation and verification status.

### 4.1 Local Authentication

Existing local authentication must be reviewed before release.

Requirements:

- Never store plaintext passwords.
- Use a vetted password hashing algorithm.
- Apply secure password verification.
- Avoid exposing authentication details in logs.
- Protect local session information.

### 4.2 Online Authentication

The backend currently provides:

- User registration.
- Login and logout.
- Access token issuance.
- Refresh token rotation.
- Session revocation.
- Device registration.
- Account recovery.

The backend validates authenticated requests independently. Profile and password
routes use the authenticated principal as the owner; client-supplied owner IDs
are not accepted for these operations.

### 4.3 Linked and local-only password changes

For a linked local profile, the backend verifies the current password and its
successful response is authoritative. Flutter does not gate that request on a
possibly stale local password hash. After backend success, the local hash is
replaced so local sign-in remains usable offline. Backend rejection, session
expiry, or network failure leaves the local hash unchanged; password requests
are never placed in the profile retry queue. A profile with no backend mapping
uses the existing local verification and local password-change path.

## 5. Password Security

The local Flutter authentication repository uses a locally managed salted hash
scheme and still requires a dedicated production security review. The backend
password-change route uses the configured Spring `PasswordEncoder`; its
configuration and migration implications must be verified in backend tests.

This should be replaced for production authentication with a dedicated
password hashing algorithm such as:

- Argon2id.
- bcrypt.
- scrypt.

Requirements:

- Unique random salt per password.
- Configurable work factor.
- Secure password verification.
- Safe migration strategy for existing users.
- No plaintext password storage.

Passwords must never be written to application logs or backups.

## 6. Token Security

The proposed online architecture uses short-lived access tokens and
rotating refresh tokens.

### Access Tokens

- Short expiration period.
- Signature validation.
- Issuer and audience validation.
- Expiration validation.
- Authorization checks on protected endpoints.

### Refresh Tokens

- Secure random generation.
- Secure storage.
- Rotation after successful refresh.
- Revocation on logout.
- Detection of refresh token reuse.
- Session revocation when compromise is detected.

Refresh tokens must not be stored in ordinary unprotected preferences.

## 7. Secure Local Storage

Local financial information should be protected against unauthorized access.

Requirements:

- Use platform-supported secure storage for sensitive secrets.
- Do not store passwords or refresh tokens in plaintext.
- Restrict access to local database files.
- Protect exported backups.
- Avoid sensitive data in debug logs.
- Evaluate database encryption based on the threat model.

SharedPreferences must not be treated as a secure secret vault.

## 8. API Security

The proposed backend must enforce:

- HTTPS-only production communication.
- Authentication for protected routes.
- Authorization on every resource.
- Request validation.
- Rate limiting.
- Secure CORS configuration.
- Safe error responses.
- Protection against injection attacks.
- Audit logging for security-sensitive operations.

The server must never trust user ownership values supplied by the client.

## 9. User Data Isolation

Every financial record must be associated with an authenticated owner.

The backend should:

1. Identify the authenticated user from the validated token.
2. Retrieve records using server-enforced ownership filters.
3. Validate ownership of related accounts and categories.
4. Reject unauthorized updates and deletions.
5. Avoid leaking whether another user's private record exists.

## 10. Database Security

- Use least-privilege database accounts.
- Keep database credentials outside source control.
- Validate database migrations.
- Use parameterized queries or safe ORM operations.
- Protect database backups.
- Restrict production database network access.
- Maintain appropriate audit records.

## 11. Network Security

- Use TLS for API communication.
- Reject invalid certificates.
- Avoid transmitting credentials over insecure channels.
- Do not expose internal service credentials in the Flutter application.
- Apply secure timeout and retry behavior.
- Avoid logging authorization headers.

## 12. Backup Security

The inspected backup functionality exports the users table.

This requires a security review.

Backups should exclude:

- Password hashes and salts.
- Access tokens.
- Refresh tokens.
- Session secrets.
- Password reset secrets.

Recommended protections:

- Encrypt backup files.
- Validate imported backup structure.
- Reject malformed or oversized backup files.
- Verify restored data integrity.
- Protect backup files with appropriate access controls.

## 13. Attachment Security

Attachments may contain sensitive financial documents.

Requirements:

- Store cloud attachments privately.
- Enforce authenticated access.
- Validate file types and sizes.
- Use authorized upload and download operations.
- Prevent unauthorized file enumeration.
- Avoid exposing permanent public file URLs.

## 14. Threat Model

| Threat | Risk | Proposed Mitigation |
|---|---|---|
| Unauthorized login | Account compromise | Strong password hashing and authentication |
| Token theft | Session compromise | Secure token storage and rotation |
| Cross-user access | Financial data exposure | Server-side ownership validation |
| Data interception | Information disclosure | HTTPS and TLS |
| Malicious backup | Data corruption or leakage | Validation and encryption |
| Duplicate sync request | Duplicate transactions | Idempotency keys |
| Conflicting updates | Financial inconsistency | Revision checks and conflict handling |
| Attachment exposure | Document leakage | Private storage and authorization |
| Database credential leak | Data compromise | Secret management and least privilege |

## 15. Security Logging and Auditing

Security-relevant events should include:

- Login success and failure.
- Logout.
- Token refresh.
- Session revocation.
- Device registration.
- Authorization failures.
- Sensitive financial operations.
- Backup and restore events.

Logs must not contain passwords, access tokens, refresh tokens, or
unnecessary financial details.

## 16. Security Testing Requirements

Before production release, validate:

1. Invalid credentials are rejected.
2. Expired tokens are rejected.
3. Revoked tokens are rejected.
4. Refresh token reuse is detected.
5. Users cannot access another user's records.
6. Unauthorized requests are rejected.
7. Malformed API payloads are rejected.
8. Duplicate sync requests are handled safely.
9. Backup files do not expose authentication secrets.
10. Attachment authorization is enforced.
11. Database migrations preserve existing data.
12. Sensitive information is not exposed in application logs.

## 17. Security Implementation Sequence

1. Audit existing local authentication.
2. Define password migration strategy.
3. Finalize online authentication architecture.
4. Implement secure token management.
5. Enforce server-side ownership.
6. Secure all API endpoints.
7. Review backup and restore functionality.
8. Secure attachment storage.
9. Conduct security testing.
10. Complete production security review.

## 18. Final Security Decision

Security must be enforced at both the Flutter application and backend layers.

The client-side application is not a trusted authorization boundary.

The backend must independently validate identity, ownership, and permissions.

The application must preserve offline functionality without weakening
authentication and data protection.
