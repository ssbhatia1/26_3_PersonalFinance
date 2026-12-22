# Database Migrations (`db/migration`)

Flyway migrations are applied in ascending version order. `V1__initial_financial_sync_schema.sql` establishes the additive central schema; `V2__authentication_and_idempotency.sql` adds password credential storage, refresh-token rotation state, write-idempotency receipts, and per-owner sync cursors.

Never edit a migration after it has been applied to a shared database. Add a new migration for changes, test from an empty database and representative prior schema, and do not point Flyway at an existing populated database without a separately reviewed baseline.
