# 02 - Requirements and Gap Analysis

## 1. Document Purpose

This document defines the functional requirements, non-functional requirements,
current implementation gaps, and proposed improvements for the Personal Finance
application.

The application currently follows a local-first architecture using Flutter and
SQLite. The proposed enhancement is optional online synchronization so that a
user can access their financial data across multiple devices.

## 2. Project Overview

Personal Finance is a Flutter-based application designed to help users manage
their personal financial activities.

Primary capabilities include:

- Account management
- Income and expense tracking
- Transaction categorization
- Budget management
- Recurring transactions
- Loan and repayment tracking
- Financial goals
- Investments
- Reports and financial summaries
- Data export and backup

## 3. Existing Technology Stack

| Layer | Existing Technology |
|---|---|
| Frontend | Flutter |
| Programming Language | Dart |
| State Management | Riverpod |
| Local Database | SQLite |
| Desktop SQLite Support | sqflite_common_ffi |
| Preferences | SharedPreferences |
| Unique IDs | UUID |
| Export | CSV and PDF libraries |

Note: This table describes technologies identified during repository analysis.
It does not imply that every feature is fully implemented or production-ready.

## 4. Functional Requirements

### 4.1 User Management

- Users should be able to register and log in.
- User sessions should be managed securely.
- Users should access only their own financial information.
- Users should be able to log out.
- Online identity should be optional if the application supports local-only usage.

### 4.2 Account Management

- Create financial accounts.
- Update account details.
- View account balances.
- Support multiple accounts.
- Associate accounts with their respective owners.

### 4.3 Transaction Management

- Record income and expenses.
- Edit and delete transactions.
- Assign categories.
- Associate transactions with accounts.
- Filter transactions by date, account, and category.
- Preserve transaction history during synchronization.

### 4.4 Budget Management

- Create budgets.
- Define spending limits.
- Track actual expenses against budgets.
- Display budget utilization.

### 4.5 Financial Goals

- Create financial goals.
- Define target amounts and dates.
- Track progress.
- Update goal contributions.

### 4.6 Loan Management

- Maintain loan details.
- Record repayments.
- Track outstanding balances.
- View repayment history.

### 4.7 Reports and Export

- Generate financial summaries.
- Export supported financial data.
- Provide backup and restore functionality.
- Never expose credentials or session secrets in exported backups.

## 5. Online Synchronization Requirements

The user has confirmed the requirement for multi-device synchronization.

Example:

1. User logs in on a mobile device.
2. User creates a transaction.
3. The application stores the transaction locally.
4. The transaction is queued for synchronization.
5. The backend receives and validates the change.
6. The transaction becomes available on the user's laptop after synchronization.

### Required capabilities

- Optional online account linking.
- Secure authentication.
- Device registration and session management.
- Local offline operation.
- Background synchronization when connectivity is available.
- Retry mechanism for failed synchronization.
- Duplicate request prevention.
- Conflict detection and resolution.
- Server-side ownership validation.
- Synchronization status visibility.

## 6. Non-Functional Requirements

### Security
- Secure password hashing.
- HTTPS communication.
- Secure token management.
- Authorization on every protected API.
- User-level data isolation.
- Sensitive information protection.

### Reliability
- Financial records must not be silently lost.
- Synchronization must support retry.
- Duplicate transactions must be prevented.
- Database migrations must preserve existing data.

### Performance
- Local transactions should remain responsive.
- Synchronization should process changes efficiently.
- Large transaction histories should support pagination.

### Compatibility
- Existing local functionality should continue working.
- Online synchronization should not make internet access mandatory.
- Supported platforms must be verified independently.

## 7. Current Implementation Gaps

The following gaps were identified during repository analysis:

| Area | Current Observation | Required Improvement |
|---|---|---|
| Backend | No backend API identified | Introduce backend services |
| Cloud Database | No cloud database identified | Design server database |
| Authentication | Local SQLite-based sessions | Secure online identity |
| Synchronization | No sync engine identified | Implement sync coordinator |
| Offline Queue | No transactional outbox identified | Add durable sync queue |
| Ownership | Ownership is not consistent across tables | Enforce owner isolation |
| Conflict Handling | No server revision mechanism identified | Add conflict detection |
| Attachments | Local file paths | Private cloud storage strategy |
| Money Precision | Amount uses double | Define canonical money representation |
| Backup | User data export includes users table | Exclude sensitive authentication data |

These observations describe the inspected repository state, not a claim that
the missing capabilities can never exist elsewhere.

## 8. Proposed Improvements

### Phase A - Foundation
- Finalize requirements.
- Document current database schema.
- Define user identity and ownership.
- Decide the backend technology and hosting environment.

### Phase B - Backend
- Implement authentication.
- Implement user and device management.
- Implement financial data APIs.
- Introduce authorization and tenant isolation.

### Phase C - Synchronization
- Add local synchronization metadata.
- Implement transactional outbox.
- Implement idempotent server operations.
- Introduce conflict detection.
- Support offline-to-online synchronization.

### Phase D - Security
- Review password hashing.
- Secure access and refresh tokens.
- Encrypt sensitive data where appropriate.
- Review backup and attachment security.

### Phase E - Validation
- Test local-only usage.
- Test online usage.
- Test two-device synchronization.
- Test offline changes and reconnection.
- Test duplicate requests and conflicts.
- Test data isolation between users.

## 9. Acceptance Criteria

The enhancement can be considered ready for release when:

1. Existing local functionality continues to work.
2. A user can optionally connect an online account.
3. Financial records synchronize across authorized devices.
4. Offline changes synchronize after reconnection.
5. Duplicate operations do not create duplicate financial records.
6. Conflicting updates are detected and handled safely.
7. Users cannot access another user's financial records.
8. Backup and restore do not expose authentication secrets.

## 10. Important Architecture Decision

The application should remain local-first.

Online synchronization is an additional capability, not a replacement for
the existing SQLite database.

No existing production database or backend endpoint should be assumed until
it is implemented and verified.
