package com.personalfinance.database;

import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.Test;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

class PostgresMigrationIntegrationTest {

    @Test
    void flywayCreatesSchemaAndDatabaseEnforcesOwnerMoneyAndIdempotencyConstraints() throws Exception {
        PostgresTestDatabase.DatabaseConnection db = PostgresTestDatabase.connection();
        String schema = "pf_it_migrations_" + UUID.randomUUID().toString().replace("-", "").substring(0, 12);
        try (Connection admin = DriverManager.getConnection(db.url(), db.username(), db.password());
             Statement statement = admin.createStatement()) {
            statement.execute("CREATE SCHEMA " + schema);
        }
        String schemaUrl = db.url() + (db.url().contains("?") ? "&" : "?") + "currentSchema=" + schema;
        Flyway flyway = Flyway.configure()
                .dataSource(schemaUrl, db.username(), db.password())
                .schemas(schema)
                .defaultSchema(schema)
                .createSchemas(false)
                .locations("classpath:db/migration")
                .load();
        flyway.migrate();
        assertEquals("Success", flyway.info().current().getState().getDisplayName());

        try (Connection connection = DriverManager.getConnection(schemaUrl, db.username(), db.password())) {
            String suffix = UUID.randomUUID().toString();
            String userA = "user-a-" + suffix;
            String userB = "user-b-" + suffix;
            String deviceA = "device-a-" + suffix;
            String accountA = "account-a-" + suffix;
            String accountB = "account-b-" + suffix;
            String categoryA = "category-a-" + suffix;
            String categoryB = "category-b-" + suffix;
            String txA = "tx-a-" + suffix;
            insertUser(connection, userA);
            insertUser(connection, userB);
            try (PreparedStatement statement = connection.prepareStatement(
                    "INSERT INTO users (id, email, full_name, username) VALUES (?, ?, ?, ?)")) {
                statement.setString(1, "profile-" + suffix);
                statement.setString(2, "profile-" + suffix + "@example.test");
                statement.setString(3, "Profile User");
                statement.setString(4, "profile_" + suffix.substring(0, 8));
                statement.executeUpdate();
            }
            assertThrows(SQLException.class, () -> {
                try (PreparedStatement duplicate = connection.prepareStatement(
                        "INSERT INTO users (id, email, full_name, username) VALUES (?, ?, ?, ?)")) {
                    duplicate.setString(1, "profile-duplicate-" + suffix);
                    duplicate.setString(2, "profile-duplicate-" + suffix + "@example.test");
                    duplicate.setString(3, "Duplicate Profile");
                    duplicate.setString(4, "PROFILE_" + suffix.substring(0, 8).toUpperCase());
                    duplicate.executeUpdate();
                }
            });
            insertDevice(connection, userA, deviceA);
            insertAccount(connection, userA, accountA, "USD");
            insertAccount(connection, userA, accountB, "USD");
            insertCategory(connection, userA, categoryA);
            insertCategory(connection, userB, categoryB);

            insertTransaction(connection, userA, txA, accountA, null, categoryA, "expense", "USD");
            insertReceipt(connection, userA, deviceA, "receipt-a-" + suffix, "idem-a-" + suffix);

            assertThrows(SQLException.class, () -> insertTransaction(connection,
                    userA, "tx-cross-owner-" + suffix, accountA, null, categoryB, "expense", "USD"));
            assertThrows(SQLException.class, () -> insertTransaction(connection,
                    userA, "tx-cross-currency-" + suffix, accountA, accountB, null, "transfer", "EUR"));
            assertThrows(SQLException.class, () -> insertReceipt(connection, userA, deviceA,
                    "receipt-b-" + suffix, "idem-a-" + suffix));

            try (PreparedStatement query = connection.prepareStatement(
                    "SELECT COUNT(*) FROM transactions WHERE owner_id = ?")) {
                query.setString(1, userA);
                try (var result = query.executeQuery()) {
                    result.next();
                    assertEquals(1, result.getInt(1));
                }
            }
        }
    }

    private static void insertUser(Connection connection, String id) throws SQLException {
        try (PreparedStatement statement = connection.prepareStatement(
                "INSERT INTO users (id, email, full_name) VALUES (?, ?, ?)")) {
            statement.setString(1, id);
            statement.setString(2, id + "@example.test");
            statement.setString(3, "Test User");
            statement.executeUpdate();
        }
    }

    private static void insertDevice(Connection connection, String ownerId, String id) throws SQLException {
        try (PreparedStatement statement = connection.prepareStatement(
                "INSERT INTO devices (id, owner_id, platform) VALUES (?, ?, 'windows')")) {
            statement.setString(1, id);
            statement.setString(2, ownerId);
            statement.executeUpdate();
        }
    }

    private static void insertAccount(Connection connection, String ownerId, String id, String currency)
            throws SQLException {
        try (PreparedStatement statement = connection.prepareStatement(
                "INSERT INTO accounts (id, owner_id, name, type, currency_code) VALUES (?, ?, ?, 'Bank Account', ?)")) {
            statement.setString(1, id);
            statement.setString(2, ownerId);
            statement.setString(3, "Test Account");
            statement.setString(4, currency);
            statement.executeUpdate();
        }
    }

    private static void insertCategory(Connection connection, String ownerId, String id) throws SQLException {
        try (PreparedStatement statement = connection.prepareStatement(
                "INSERT INTO categories (id, owner_id, name, type, icon, color) "
                        + "VALUES (?, ?, 'Food', 'expense', 'food', 'green')")) {
            statement.setString(1, id);
            statement.setString(2, ownerId);
            statement.executeUpdate();
        }
    }

    private static void insertTransaction(Connection connection, String ownerId, String id, String sourceAccountId,
            String destinationAccountId, String categoryId, String type, String currency) throws SQLException {
        String sql = "INSERT INTO transactions "
                + "(id, owner_id, source_account_id, destination_account_id, category_id, type, amount_minor, "
                + "currency_code, occurred_at_utc, local_date, timezone_id) "
                + "VALUES (?, ?, ?, ?, ?, ?, 250, ?, CURRENT_TIMESTAMP, CURRENT_DATE, 'UTC')";
        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            statement.setString(1, id);
            statement.setString(2, ownerId);
            statement.setString(3, sourceAccountId);
            statement.setString(4, destinationAccountId);
            statement.setString(5, categoryId);
            statement.setString(6, type);
            statement.setString(7, currency);
            statement.executeUpdate();
        }
    }

    private static void insertReceipt(Connection connection, String ownerId, String deviceId, String id, String key)
            throws SQLException {
        try (PreparedStatement statement = connection.prepareStatement(
                "INSERT INTO sync_receipts "
                        + "(id, owner_id, device_id, idempotency_key, payload_sha256, entity_type, entity_id, "
                        + "applied_revision, response_json) "
                        + "VALUES (?, ?, ?, ?, decode(repeat('00', 32), 'hex'), 'transaction', 'tx-a', 1, '{}')")) {
            statement.setString(1, id);
            statement.setString(2, ownerId);
            statement.setString(3, deviceId);
            statement.setString(4, key);
            statement.executeUpdate();
        }
    }
}
