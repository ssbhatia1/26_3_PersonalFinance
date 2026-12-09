package com.personalfinance.database;

import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.Test;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.SQLException;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

@Testcontainers(disabledWithoutDocker = true)
class PostgresMigrationIntegrationTest {

    @Container
    private static final PostgreSQLContainer<?> POSTGRES =
            new PostgreSQLContainer<>("postgres:16-alpine")
                    .withDatabaseName("personal_finance_test")
                    .withUsername("test_user")
                    .withPassword("test_password");

    @Test
    void flywayCreatesSchemaAndDatabaseEnforcesOwnerMoneyAndIdempotencyConstraints() throws Exception {
        Flyway.configure()
                .dataSource(POSTGRES.getJdbcUrl(), POSTGRES.getUsername(), POSTGRES.getPassword())
                .locations("classpath:db/migration")
                .load()
                .migrate();

        try (Connection connection = DriverManager.getConnection(
                POSTGRES.getJdbcUrl(), POSTGRES.getUsername(), POSTGRES.getPassword())) {
            insertUser(connection, "user-a");
            insertUser(connection, "user-b");
            insertDevice(connection, "user-a", "device-a");
            insertAccount(connection, "user-a", "account-a", "USD");
            insertAccount(connection, "user-a", "account-b", "USD");
            insertCategory(connection, "user-a", "category-a");
            insertCategory(connection, "user-b", "category-b");

            insertTransaction(connection, "user-a", "tx-a", "account-a", null, "category-a", "expense", "USD");
            insertReceipt(connection, "user-a", "device-a", "receipt-a", "idem-a");

            assertThrows(SQLException.class, () -> insertTransaction(
                    connection, "user-a", "tx-cross-owner", "account-a", null, "category-b", "expense", "USD"));
            assertThrows(SQLException.class, () -> insertTransaction(
                    connection, "user-a", "tx-cross-currency", "account-a", "account-b", null, "transfer", "EUR"));
            assertThrows(SQLException.class,
                    () -> insertReceipt(connection, "user-a", "device-a", "receipt-b", "idem-a"));

            try (PreparedStatement query = connection.prepareStatement(
                    "SELECT COUNT(*) FROM transactions WHERE owner_id = ?")) {
                query.setString(1, "user-a");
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

    private static void insertTransaction(
            Connection connection,
            String ownerId,
            String id,
            String sourceAccountId,
            String destinationAccountId,
            String categoryId,
            String type,
            String currency) throws SQLException {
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

    private static void insertReceipt(
            Connection connection, String ownerId, String deviceId, String id, String key) throws SQLException {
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
