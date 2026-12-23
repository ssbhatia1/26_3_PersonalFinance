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

## Run the PostgreSQL tests in PowerShell

Run from the repository root. Enter the dedicated test database password at the secure prompt; it is not echoed or written to a project file. These commands never target `personal_finance_dev` or a production database because the helper rejects any database name other than `personal_finance_test` before running migrations.

```powershell
$env:SYNC_PG_TEST_URL = 'jdbc:postgresql://localhost:5432/personal_finance_test'
$env:SYNC_PG_TEST_USERNAME = 'personal_finance_test_user'
$securePassword = Read-Host 'Dedicated test database password' -AsSecureString
$env:SYNC_PG_TEST_PASSWORD = [System.Net.NetworkCredential]::new('', $securePassword).Password
try {
    mvn -f backend/pom.xml test-compile
    if ($LASTEXITCODE -ne 0) { throw 'Maven test compilation failed.' }

    mvn -f backend/pom.xml '-Dtest=PostgresMigrationIntegrationTest' test
    if ($LASTEXITCODE -ne 0) { throw 'PostgreSQL migration integration test failed.' }

    mvn -f backend/pom.xml '-Dtest=AuthenticationApiIntegrationTest,AccountApiIntegrationTest,TransactionApiIntegrationTest,CategoryApiIntegrationTest,BudgetApiIntegrationTest,LoanApiIntegrationTest,LoanRepaymentApiIntegrationTest,InvestmentApiIntegrationTest,FinancialGoalApiIntegrationTest,RecurringTransactionApiIntegrationTest,DashboardApiIntegrationTest,ReportsApiPostgresIntegrationTest,ScheduledTaskServiceIntegrationTest,SyncApiPostgresIntegrationTest' test
    if ($LASTEXITCODE -ne 0) { throw 'PostgreSQL API integration tests failed.' }

    mvn -f backend/pom.xml test
    if ($LASTEXITCODE -ne 0) { throw 'Full backend test suite failed.' }
}
finally {
    Remove-Item Env:SYNC_PG_TEST_URL, Env:SYNC_PG_TEST_USERNAME, Env:SYNC_PG_TEST_PASSWORD -ErrorAction SilentlyContinue
    Remove-Variable securePassword -ErrorAction SilentlyContinue
}
```

Each selected phase uses the real PostgreSQL test database. The full backend test run includes the same PostgreSQL suites and unit/service tests; the separate migration and API invocations make failures easier to locate. Spring applies Flyway migrations and Hibernate remains in `validate` mode. The migration test uses a unique schema and verifies selected database constraints.

If only compilation is required, it can be run without database credentials:

```powershell
mvn -f backend/pom.xml test-compile
```

## Optional Testcontainers mode

Leave all three `SYNC_PG_TEST_*` variables unset and run with Docker available. The shared provider starts one PostgreSQL 17 container for the test JVM. If neither a valid local test database nor a usable Docker daemon exists, the tests fail with a diagnostic; they are not disabled/skipped.
When Testcontainers mode is used, the test JVM registers a shutdown hook to stop the started PostgreSQL container, including when a later database identity/version check fails.

### Failure diagnosis

The helper reads all three dedicated environment variables with `System.getenv`. It selects local mode only when all three are present; partial configuration is rejected before migration. If none are set, it attempts PostgreSQL 17 Testcontainers. When Docker is unavailable, the resulting initialization error occurs in `PostgresTestDatabase.connection()` before Flyway or API assertions execute. A listening PostgreSQL port alone does not select the local database; credentials must be supplied explicitly.

## Safety, isolation and cleanup

- Local mode accepts only a local PostgreSQL JDBC URL for `personal_finance_test` on port 5432 and verifies `current_database()` and PostgreSQL 17 before any migration or API test.
- Embedded URL credentials and URL parameters that can override credentials or the isolated schema are rejected; usernames/passwords are supplied only through the dedicated environment variables.
- Each Spring integration-test class gets a random schema within the dedicated test database. Flyway runs within that schema, keeping test data isolated from other classes and from existing schemas. The migration test creates its own random schema for each execution.
- Test methods use unique entity IDs within their class schema; they run sequentially, with no broad truncation or database-wide cleanup.
- Tests run sequentially (single Surefire fork; JUnit parallel execution disabled) to avoid concurrent schema/test activity.
- Tests create data in their schema. The suite does not drop the database or issue broad database-wide cleanup. The sync suite no longer truncates tables with `CASCADE`.
- Schemas are intentionally not automatically dropped, avoiding destructive cleanup if a test aborts. They can be reviewed and removed manually only after confirming the schema prefix `pf_it_` and that no test run is active.
- The dedicated test role must be able to connect to the database and create schemas. Do not grant this role access to development or production databases.

## What a passing run means

Only tests that Maven reports as executed/passed against the configured database or the PostgreSQL 17 Testcontainer count as PostgreSQL integration evidence. Review the Surefire reports under `backend/target/surefire-reports` for total, passed, failed and skipped counts. A successful compile or unit-only test run is not PostgreSQL integration verification.
