# 03 - System Architecture

## 1. Overview

Personal Finance is a Flutter-based, local-first financial management
application.

The existing application uses SQLite for local data persistence.
The proposed architecture extends the application with optional
cloud synchronization.

The existing offline functionality must remain available.

## 2. Architecture Goals

- Maintain local-first application behavior.
- Support multiple devices for one user.
- Synchronize data securely.
- Preserve financial data integrity.
- Support offline transactions.
- Prevent unauthorized access.
- Keep synchronization independent of UI components.

## 3. Existing Architecture

The inspected repository follows a Flutter application architecture.

### Existing components

| Component | Responsibility |
|---|---|
| Flutter UI | User interface |
| Riverpod | State management |
| Providers | Dependency management |
| Repositories | Data access and business operations |
| AppDatabase | SQLite database initialization |
| SQLite | Local persistence |
| SharedPreferences | Local preference and session-related storage |

### Existing data flow

User Interface
    |
    v
Riverpod Providers
    |
    v
Repositories
    |
    v
AppDatabase
    |
    v
SQLite

This represents the current local data flow identified during repository
inspection.

## 4. Proposed Architecture

The proposed architecture introduces an optional online synchronization layer.

### High-level components

1. Flutter application
2. Presentation layer
3. State management layer
4. Repository layer
5. Local SQLite database
6. Synchronization coordinator
7. Transactional outbox
8. Backend REST API
9. Authentication service
10. Cloud relational database
11. Private attachment storage

### Proposed architecture flow

                  Flutter Application
                          |
                          v
                  Presentation Layer
                          |
                          v
                  Riverpod Providers
                          |
                          v
                   Repository Layer
                          |
              +-----------+-----------+
              |                       |
              v                       v
         Local SQLite           Sync Coordinator
              |                       |
              v                       v
       Local Financial Data     Transactional Outbox
                                      |
                                      v
                               Backend REST API
                                      |
                         +------------+------------+
                         |                         |
                         v                         v
                  Authentication             Sync Service
                                                    |
                                                    v
                                             Cloud Database

This is a proposed architecture, not an existing implementation.

## 5. Local-First Strategy

SQLite remains the primary operational database on the device.

The application should:

- Read financial information from local storage.
- Save new transactions locally first.
- Queue eligible changes for synchronization.
- Continue working without an internet connection.
- Synchronize pending changes when connectivity returns.
- Update local synchronization metadata after server confirmation.

Online synchronization must not block normal financial operations.

## 6. Multi-Device Synchronization

Example scenario:

Device A: Mobile
Device B: Laptop

1. User signs in on both devices.
2. User creates an expense on Device A.
3. Expense is saved in local SQLite.
4. A synchronization operation is queued.
5. Backend validates the authenticated user.
6. Backend processes the operation idempotently.
7. Device B requests pending updates.
8. The expense is stored locally on Device B.

Both devices should eventually converge to the same authorized financial data.

## 7. Synchronization Coordinator

The synchronization coordinator is responsible for:

- Detecting network availability.
- Reading pending outbox operations.
- Sending changes to the backend.
- Handling retryable failures.
- Receiving remote changes.
- Applying remote changes locally.
- Updating synchronization checkpoints.
- Reporting synchronization status.

The coordinator should not contain presentation-layer business logic.

## 8. Transactional Outbox

The outbox provides durable storage for local changes waiting to synchronize.

Suggested fields:

| Field | Purpose |
|---|---|
| id | Unique operation identifier |
| entity_type | Type of financial entity |
| entity_id | Local entity identifier |
| operation | Create, update, or delete |
| payload | Serialized change |
| created_at | Operation creation time |
| retry_count | Number of attempts |
| status | Pending, processing, synced, failed |

The financial record and its outbox operation should be written in
the same local database transaction.

## 9. Conflict Resolution

Financial records require careful conflict handling.

The system should:

- Use stable entity identifiers.
- Track server revisions.
- Detect stale updates.
- Preserve transaction history.
- Avoid silently overwriting financial changes.
- Provide a defined conflict resolution strategy.

A last-write-wins policy should not be applied blindly to financial records.

## 10. Backend Responsibilities

The proposed backend should provide:

- User registration and authentication.
- Access token validation.
- Refresh token management.
- Device and session management.
- Financial entity APIs.
- Owner-level authorization.
- Synchronization endpoints.
- Revision and conflict management.
- Audit logging.

## 11. Database Responsibilities

The cloud database should maintain:

- User identities.
- Device registrations.
- Financial accounts.
- Categories.
- Transactions.
- Budgets.
- Goals.
- Loans and repayments.
- Synchronization revisions.
- Audit records.

All financial records must have enforceable ownership relationships.

## 12. Attachment Strategy

The current application uses local file paths for attachments.

Local paths cannot be assumed to work on another device.

Proposed solution:

- Store attachment metadata in the database.
- Store file content in private object storage.
- Associate each attachment with its owner.
- Use authorized upload and download operations.
- Preserve local cached copies where appropriate.

## 13. Security Boundaries

- The backend must independently authenticate every request.
- Every financial query must enforce ownership.
- The client must not be trusted to provide authorization.
- Sensitive tokens must use secure storage.
- Network communication must use HTTPS.
- Database access must use least-privilege credentials.

## 14. Deployment Architecture

A possible deployment arrangement:

- Flutter: Android, Windows, and other verified platforms.
- Backend: Spring Boot REST service.
- Database: PostgreSQL.
- File storage: Private object storage.
- Transport: HTTPS.

These are proposed technology choices and must be finalized before implementation.

## 15. Implementation Sequence

1. Complete repository and requirements analysis.
2. Finalize architecture decisions.
3. Design local and cloud database changes.
4. Define API contracts.
5. Implement backend authentication.
6. Implement financial data APIs.
7. Implement local synchronization metadata.
8. Implement transactional outbox.
9. Implement synchronization coordinator.
10. Perform multi-device integration testing.

## 16. Architecture Decision

The project will retain SQLite as its local data store.

Online synchronization will be optional and will be implemented as a
separate architectural capability.

Existing application functionality must be preserved during migration.
