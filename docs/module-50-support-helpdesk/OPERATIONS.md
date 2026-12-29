# Module 50 Helpdesk Operations

## Provision the first administrator

There is deliberately no public self-promotion or first-admin endpoint. After applying Flyway V12, a trusted database operator can grant `admin` to an already registered, active user. Run this only against the intended application database and verify that exactly one row is returned:

```sql
INSERT INTO support_agents (user_id, role, active)
SELECT id, 'admin', TRUE
FROM users
WHERE id = '<registered-user-id>'
  AND deleted_at IS NULL
RETURNING user_id, role, active;
```

Replace the placeholder with the existing user's database ID. If the statement returns no row, stop and verify the user ID; do not broaden the selection. Once bootstrapped, an active admin can manage support-agent roles through `PUT /api/v1/support/agent/agents/{userId}`. There is no unauthenticated support-agent bootstrap route.

## Ticket API and access boundaries

All routes require a valid bearer JWT. Customer ticket lists, details, replies, uploads, and downloads are constrained to the authenticated owner. Agent routes additionally require an active row in `support_agents`; admin-only settings and agent-management routes require `role = 'admin'`. Customer responses omit internal notes and internal activity.

Customer routes:

- `GET /api/v1/support/categories`
- `POST /api/v1/support/tickets`
- `GET /api/v1/support/tickets?page=0&size=20&status=...&search=...`
- `GET /api/v1/support/tickets/{ticketId}`
- `POST /api/v1/support/tickets/{ticketId}/replies`
- `POST /api/v1/support/tickets/{ticketId}/attachments` (`multipart/form-data`, field `file`)
- `GET /api/v1/support/tickets/{ticketId}/attachments/{attachmentId}`

Agent routes include `GET /api/v1/support/agent/tickets` (paged, filterable by status/priority/search), ticket detail/update, messages, assignees and attachments. Admin routes manage agents, categories, SLA policies, escalation rules and holidays; `GET /api/v1/support/agent/sla/report` returns operational metrics. `GET /api/v1/support/notifications/provider-status` reports provider configuration.

Ticket statuses are `open`, `in_progress`, `waiting_customer`, `resolved`, and `closed`. Priority is `low`, `normal`, `high`, or `urgent`. Attachments are limited to 5 MiB and accepted only for validated PDF, JPEG, PNG, or plain-text content. Remote tickets are PostgreSQL-backed and are not copied into SQLite or queued for offline submission; local support drafts remain available independently. Do not queue agent mutations for later authorization.

## SLA and notification operation

Flyway V12 seeds internal per-priority first-response and resolution targets, a weekday 09:00–17:00 UTC business calendar, two escalation levels per priority, and an empty holiday calendar. Admins can update priority policies, business timezone/hours/days, escalation levels/targets, and holiday dates using the SLA routes. The weekday bit mask uses Monday `1` through Sunday `64`.

The configured values are internal operational targets for scheduling/reporting. They are not customer-facing promises or guaranteed response times. A ticket in `waiting_customer` persists its pause state; the database-backed scheduled processor accounts for pauses and handles overdue work without in-memory timers. Its polling interval is configured by `SUPPORT_SLA_SCAN_INTERVAL` (default `PT1M`).

Ticket, response, status, assignment, and escalation events are persisted in the notification outbox. With no provider configured, the API reports `provider_unconfigured`; this means delivery has not occurred. Do not represent an outbox event as an email, push, or SMS delivery.

## Verification state

Focused Flutter and backend unit/service tests pass as recorded in the Module #50 checklist. The PostgreSQL integration suite is currently **BLOCKED before test execution** when neither a Docker daemon nor the dedicated PostgreSQL 17 `personal_finance_test` database configured with `SYNC_PG_TEST_*` is available. Do not mark the module `IMPLEMENTED_TESTED` until the Flyway/API authorization and lifecycle tests execute successfully against that isolated database.
