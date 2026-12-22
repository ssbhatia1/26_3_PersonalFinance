# PostgreSQL API Integration Testing

The backend PostgreSQL integration tests use PostgreSQL 17 and Flyway migrations. They never use H2 and fail rather than silently skip when a database cannot be started.

## Dedicated local test database

Create a separate database; do not point tests at `personal_finance_dev` or production. In `psql` as an administrator:

```sql
CREATE ROLE personal_finance_test_user LOGIN PASSWORD 'choose-a-local-test-password';
CREATE DATABASE personal_finance_test OWNER personal_finance_test_user;
```

Confirm the server is PostgreSQL 17 and the database is named exactly `personal_finance_test`.

## PowerShell configuration (current shell only)

Use a URL without embedded credentials. The test runner reads credentials only from environment variables; never commit them or place them in YAML/Maven files.

```powershell
$env:SYNC_PG_TEST_URL = 'jdbc:postgresql://localhost:5432/personal_finance_test'
$env:SYNC_PG_TEST_USERNAME = 'personal_finance_test_user'
$securePassword = Read-Host 'Dedicated test database password' -AsSecureString
$env:SYNC_PG_TEST_PASSWORD = [System.Net.NetworkCredential]::new('', $securePassword).Password
```

To unset them after the run:

```powershell
Remove-Item Env:SYNC_PG_TEST_URL, Env:SYNC_PG_TEST_USERNAME, Env:SYNC_PG_TEST_PASSWORD
```

The test helper requires all three variables together, validates the PostgreSQL JDBC URL, local host, port `5432`, and exact database name, then verifies the JDBC database product/major version and SQL `current_database()`/`server_version_num` before migrations run. It does not print the password. Invalid or partial configuration is rejected.

## Run the PostgreSQL-backed suite

From the repository root:

```powershell
mvn -f backend/pom.xml clean test
```

Or from `backend`:

```powershell
mvn clean test
```

PostgreSQL API tests and the migration test use actual JDBC connections; Spring applies Flyway migrations and Hibernate remains in `validate` mode. The migration test also runs migrations in a uniquely named schema and verifies selected database constraints.

## Optional Testcontainers mode

Leave all three `SYNC_PG_TEST_*` variables unset and run with Docker available. The shared provider starts one PostgreSQL 17 container for the test JVM. If neither a valid local test database nor a usable Docker daemon exists, the tests fail with a diagnostic; they are not disabled/skipped.

## Safety, isolation and cleanup

- Local mode accepts only a local PostgreSQL JDBC URL for `personal_finance_test` on port 5432 and verifies `current_database()` and PostgreSQL 17 before any migration or API test.
- Embedded URL credentials and URL parameters that can override credentials or the isolated schema are rejected; usernames/passwords are supplied only through the dedicated environment variables.
- Each integration-test class gets a random schema within the dedicated test database. Flyway runs within that schema, keeping test data isolated from other classes and from existing schemas.
- Tests run sequentially (single Surefire fork; JUnit parallel execution disabled) to avoid concurrent schema/test activity.
- Tests create data in their schema. The suite does not drop the database or issue broad database-wide cleanup. The sync suite no longer truncates tables with `CASCADE`.
- Schemas are intentionally not automatically dropped, avoiding destructive cleanup if a test aborts. They can be reviewed and removed manually only after confirming the schema prefix `pf_it_` and that no test run is active.
- The dedicated test role must be able to connect to the database and create schemas. Do not grant this role access to development or production databases.

## What a passing run means

Only tests that Maven reports as executed/passed against the configured database or the PostgreSQL 17 Testcontainer count as PostgreSQL integration evidence. Review the Surefire reports under `backend/target/surefire-reports` for total, passed, failed and skipped counts. A successful compile or unit-only test run is not PostgreSQL integration verification.
