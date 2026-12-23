package com.personalfinance.database;

import org.springframework.test.context.DynamicPropertyRegistry;
import org.testcontainers.containers.PostgreSQLContainer;

import java.net.URI;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.Statement;
import java.util.Locale;
import java.util.UUID;

/** Shared, safety-checked PostgreSQL 17 connection for the backend integration tests. */
public final class PostgresTestDatabase {
    public static final String DATABASE_NAME = "personal_finance_test";
    private static final String URL_ENV = "SYNC_PG_TEST_URL";
    private static final String USER_ENV = "SYNC_PG_TEST_USERNAME";
    private static final String PASSWORD_ENV = "SYNC_PG_TEST_PASSWORD";
    private static PostgreSQLContainer<?> container;
    private static DatabaseConnection connection;

    private PostgresTestDatabase() { }

    public static synchronized DatabaseConnection connection() {
        if (connection != null) return connection;
        String url = System.getenv(URL_ENV);
        String username = System.getenv(USER_ENV);
        String password = System.getenv(PASSWORD_ENV);
        boolean anyLocalSetting = present(url) || present(username) || present(password);

        if (anyLocalSetting) {
            if (!present(url) || !present(username) || !present(password)) {
                throw new IllegalStateException("Set all of SYNC_PG_TEST_URL, SYNC_PG_TEST_USERNAME, and "
                        + "SYNC_PG_TEST_PASSWORD, or leave all three unset to use Testcontainers.");
            }
            validateDatabaseUrl(url);
            connection = new DatabaseConnection(url, username, password);
        } else {
            try {
                container = new PostgreSQLContainer<>("postgres:17-alpine")
                        .withDatabaseName(DATABASE_NAME)
                        .withUsername("integration_test")
                        .withPassword(UUID.randomUUID().toString());
                registerContainerShutdownHook();
                container.start();
                connection = new DatabaseConnection(container.getJdbcUrl(), container.getUsername(),
                        container.getPassword());
            } catch (RuntimeException ex) {
                throw new IllegalStateException("PostgreSQL integration tests need either the dedicated local "
                        + "PostgreSQL 17 database '" + DATABASE_NAME + "' configured with SYNC_PG_TEST_* "
                        + "variables, or a working Docker daemon for Testcontainers. Tests were not skipped.", ex);
            }
        }
        validateServer(connection);
        return connection;
    }

    public static void configure(DynamicPropertyRegistry registry, String testClass) {
        DatabaseConnection db = connection();
        String schema = "pf_it_" + testClass.toLowerCase(Locale.ROOT).replaceAll("[^a-z0-9_]", "_")
                + "_" + UUID.randomUUID().toString().replace("-", "").substring(0, 10);
        try (Connection jdbc = DriverManager.getConnection(db.url(), db.username(), db.password());
             Statement statement = jdbc.createStatement()) {
            statement.execute("CREATE SCHEMA " + schema);
        } catch (Exception ex) {
            throw new IllegalStateException("Could not create an isolated integration-test schema in "
                    + DATABASE_NAME + ". Ensure the test role can create schemas.", ex);
        }
        String schemaUrl = db.url() + (db.url().contains("?") ? "&" : "?") + "currentSchema=" + schema;
        registry.add("spring.datasource.url", () -> schemaUrl);
        registry.add("spring.datasource.username", db::username);
        registry.add("spring.datasource.password", db::password);
        registry.add("spring.datasource.hikari.maximum-pool-size", () -> "2");
        registry.add("spring.datasource.hikari.minimum-idle", () -> "1");
        registry.add("spring.jpa.hibernate.ddl-auto", () -> "validate");
        registry.add("spring.flyway.schemas", () -> schema);
        registry.add("spring.flyway.default-schema", () -> schema);
        registry.add("spring.flyway.create-schemas", () -> "false");
    }

    private static void validateDatabaseUrl(String url) {
        try {
            if (!url.startsWith("jdbc:postgresql://")) {
                throw new IllegalStateException(URL_ENV + " must be a PostgreSQL JDBC URL using localhost:5432.");
            }
            URI uri = URI.create(url.substring("jdbc:postgresql:".length()));
            if (uri.getUserInfo() != null) {
                throw new IllegalStateException("Refusing PostgreSQL integration tests: do not embed credentials "
                        + "in SYNC_PG_TEST_URL; use SYNC_PG_TEST_USERNAME and SYNC_PG_TEST_PASSWORD.");
            }
            String path = uri.getPath();
            String database = path == null ? "" : path.substring(path.lastIndexOf('/') + 1);
            if (!DATABASE_NAME.equals(database)) {
                throw new IllegalStateException("Refusing PostgreSQL integration tests: " + URL_ENV
                        + " must target exactly database '" + DATABASE_NAME + "' (database name was '"
                        + database + "'). No migrations or tests have run.");
            }
            if (uri.getHost() == null || !(uri.getHost().equalsIgnoreCase("localhost")
                    || uri.getHost().equals("127.0.0.1") || uri.getHost().equals("::1"))) {
                throw new IllegalStateException("Refusing PostgreSQL integration tests: configured host must be local.");
            }
            if (uri.getPort() != 5432) {
                throw new IllegalStateException("Refusing PostgreSQL integration tests: configured port must be 5432.");
            }
            String query = uri.getRawQuery();
            if (query != null) {
                for (String parameter : query.split("&")) {
                    String key = parameter.split("=", 2)[0].toLowerCase(Locale.ROOT);
                    if (key.equals("currentschema") || key.equals("options")
                            || key.equals("user") || key.equals("password")) {
                        throw new IllegalStateException("Refusing PostgreSQL integration tests: the JDBC URL must not "
                                + "override credentials or the test schema. Supply credentials only through SYNC_PG_TEST_*.");
                    }
                }
            }
        } catch (IllegalArgumentException ex) {
            throw new IllegalStateException(URL_ENV + " is not a valid PostgreSQL JDBC URL.", ex);
        }
    }

    private static void validateServer(DatabaseConnection db) {
        try (Connection jdbc = DriverManager.getConnection(db.url(), db.username(), db.password());
             Statement statement = jdbc.createStatement();
             ResultSet result = statement.executeQuery("SELECT current_database(), current_setting('server_version_num')")) {
            var metadata = jdbc.getMetaData();
            if (!"PostgreSQL".equalsIgnoreCase(metadata.getDatabaseProductName())
                    || metadata.getDatabaseMajorVersion() != 17) {
                throw new IllegalStateException("PostgreSQL integration tests require PostgreSQL 17; JDBC metadata "
                        + "reported a different database product or major version. No migrations or tests have run.");
            }
            result.next();
            String database = result.getString(1);
            int version = Integer.parseInt(result.getString(2));
            if (!DATABASE_NAME.equals(database)) {
                throw new IllegalStateException("Refusing PostgreSQL tests: connected database is not "
                        + DATABASE_NAME + ". No migrations or tests have run.");
            }
            if (version < 170000 || version >= 180000) {
                throw new IllegalStateException("PostgreSQL integration tests require PostgreSQL 17; server version "
                        + version + " was detected. No migrations or tests have run.");
            }
        } catch (IllegalStateException ex) {
            throw ex;
        } catch (Exception ex) {
            throw new IllegalStateException("Could not verify the dedicated PostgreSQL test database before "
                    + "migrations. Check that it is running and credentials are valid. Credentials are not logged.", ex);
        }
    }

    private static boolean present(String value) { return value != null && !value.isBlank(); }

    private static void registerContainerShutdownHook() {
        Runtime.getRuntime().addShutdownHook(new Thread(() -> {
            PostgreSQLContainer<?> active = container;
            if (active != null && active.isRunning()) {
                active.stop();
            }
        }, "postgres-testcontainer-shutdown"));
    }

    public record DatabaseConnection(String url, String username, String password) { }
}
