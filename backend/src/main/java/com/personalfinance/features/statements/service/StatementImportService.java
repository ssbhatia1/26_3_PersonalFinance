package com.personalfinance.features.statements.service;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.personalfinance.common.exception.ConflictException;
import com.personalfinance.common.exception.ResourceNotFoundException;
import com.personalfinance.features.accounts.entity.AccountEntity;
import com.personalfinance.features.accounts.repository.AccountRepository;
import com.personalfinance.features.statements.dto.StatementDtos.*;
import com.personalfinance.features.transactions.dto.CreateTransactionRequest;
import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import com.personalfinance.features.transactions.service.TransactionService;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.sql.Timestamp;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.*;

@Service
public class StatementImportService {
    private final JdbcTemplate jdbc;
    private final ObjectMapper mapper;
    private final AccountRepository accounts;
    private final TransactionService transactions;

    public StatementImportService(JdbcTemplate jdbc, ObjectMapper mapper,
                                  AccountRepository accounts, TransactionService transactions) {
        this.jdbc = jdbc;
        this.mapper = mapper;
        this.accounts = accounts;
        this.transactions = transactions;
    }

    @Transactional
    public BatchResponse stage(String ownerId, StageBatchRequest request) {
        AccountEntity account = accounts.findByIdAndOwnerIdAndDeletedAtIsNull(
                request.accountId(), ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Account not found for this user"));
        if (!account.getCurrencyCode().equals(request.rows().stream()
                .findFirst().map(StageRow::currencyCode).orElse(account.getCurrencyCode()))) {
            throw new IllegalArgumentException("Statement currency must match the account currency");
        }
        Integer existing = jdbc.queryForObject("""
                select count(*) from statement_import_batches
                where owner_id = ? and account_id = ? and sha256 = ? and status <> 'cancelled'
                """, Integer.class, ownerId, account.getId(), request.sha256());
        if (existing != null && existing > 0) {
            throw new ConflictException("This statement file has already been staged");
        }
        if (request.rows().isEmpty()) {
            throw new IllegalArgumentException("Statement must contain at least one staged row");
        }

        String batchId = UUID.randomUUID().toString();
        Instant now = Instant.now();
        jdbc.update("""
                insert into statement_import_batches(
                    id, owner_id, account_id, file_name, format_type, status, sha256,
                    schema_version, staged_count, duplicate_count, reconciled_count,
                    created_at, updated_at)
                values (?, ?, ?, ?, ?, 'staged', ?, 13, ?, 0, 0, ?, ?)
                """, batchId, ownerId, account.getId(), request.fileName(),
                request.formatType(), request.sha256(), request.rows().size(),
                Timestamp.from(now), Timestamp.from(now));

        int duplicates = 0;
        for (StageRow row : request.rows()) {
            validateRow(row, account);
            String duplicateId = findDuplicate(ownerId, account.getId(), row);
            String reviewStatus = duplicateId == null ? "pending" : "duplicate";
            double confidence = duplicateId == null ? 0.75 : 1.0;
            if (duplicateId != null) duplicates++;
            String rowId = UUID.randomUUID().toString();
            jdbc.update("""
                    insert into statement_import_staging(
                        id, batch_id, owner_id, account_id, transaction_date, description,
                        reference_number, amount_minor, direction, currency_code,
                        duplicate_of_transaction_id, review_status, confidence, raw_row_json,
                        created_at, updated_at)
                    values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, cast(? as jsonb), ?, ?)
                    """, rowId, batchId, ownerId, account.getId(), row.transactionDate(),
                    row.description(), row.referenceNumber(), row.amountMinor(),
                    row.direction().toLowerCase(Locale.ROOT),
                    row.currencyCode().toUpperCase(Locale.ROOT),
                    duplicateId, reviewStatus, confidence, safeJson(row.rawRowJson()),
                    Timestamp.from(now), Timestamp.from(now));
        }
        jdbc.update("""
                update statement_import_batches set duplicate_count = ?, updated_at = ?
                where id = ? and owner_id = ?
                """, duplicates, Timestamp.from(Instant.now()), batchId, ownerId);
        return getBatch(ownerId, batchId);
    }

    @Transactional(readOnly = true)
    public BatchResponse getBatch(String ownerId, String batchId) {
        return jdbc.query("""
                select id, account_id, file_name, format_type, sha256, status,
                       staged_count, duplicate_count, reconciled_count, created_at, updated_at
                from statement_import_batches where id = ? and owner_id = ?
                """, rs -> rs.next() ? new BatchResponse(
                rs.getString("id"), rs.getString("account_id"), rs.getString("file_name"),
                rs.getString("format_type"), rs.getString("sha256"), rs.getString("status"),
                rs.getInt("staged_count"), rs.getInt("duplicate_count"),
                rs.getInt("reconciled_count"),
                rs.getTimestamp("created_at").toInstant(),
                rs.getTimestamp("updated_at").toInstant()
        ) : null, batchId, ownerId);
    }

    @Transactional(readOnly = true)
    public List<StagingResponse> listRows(String ownerId, String batchId) {
        ensureBatchOwner(ownerId, batchId);
        return jdbc.query("""
                select id, batch_id, transaction_date, description, reference_number,
                       amount_minor, direction, currency_code, duplicate_of_transaction_id,
                       review_status, confidence
                from statement_import_staging
                where batch_id = ? and owner_id = ?
                order by transaction_date, id
                """, (rs, rowNum) -> new StagingResponse(
                rs.getString("id"), rs.getString("batch_id"),
                rs.getObject("transaction_date", LocalDate.class),
                rs.getString("description"), rs.getString("reference_number"),
                rs.getLong("amount_minor"), rs.getString("direction"),
                rs.getString("currency_code"), rs.getString("duplicate_of_transaction_id"),
                rs.getString("review_status"), rs.getDouble("confidence")
        ), batchId, ownerId);
    }

    @Transactional
    public BatchResponse confirm(String ownerId, String batchId, ConfirmRequest request) {
        ensureBatchOwner(ownerId, batchId);
        AccountEntity account = accountForBatch(ownerId, batchId);
        int reconciled = 0;
        for (String stagingId : request.stagingIds()) {
            StagingRow row = jdbc.query("""
                    select id, transaction_date, description, reference_number, amount_minor,
                           direction, currency_code, review_status
                    from statement_import_staging
                    where id = ? and batch_id = ? and owner_id = ?
                    """, rs -> rs.next() ? new StagingRow(
                    rs.getString("id"), rs.getObject("transaction_date", LocalDate.class),
                    rs.getString("description"), rs.getString("reference_number"),
                    rs.getLong("amount_minor"), rs.getString("direction"),
                    rs.getString("currency_code"), rs.getString("review_status")
            ) : null, stagingId, batchId, ownerId);
            if (row == null) throw new ResourceNotFoundException("Staged statement row not found");
            if ("duplicate".equals(row.reviewStatus()) || "rejected".equals(row.reviewStatus())) {
                continue;
            }
            if ("confirmed".equals(row.reviewStatus())) continue;
            String direction = row.direction();
            TransactionType type = "inflow".equals(direction)
                    ? TransactionType.INCOME : "outflow".equals(direction)
                    ? TransactionType.EXPENSE : null;
            if (type == null) throw new ConflictException("Unknown statement direction cannot be posted");
            CreateTransactionRequest create = new CreateTransactionRequest(
                    type, account.getId(), null, null, row.amountMinor(),
                    account.getCurrencyCode(), row.date().atStartOfDay().toInstant(ZoneOffset.UTC),
                    row.date(), "UTC", row.description(), null, null,
                    "statement:" + batchId + ":" + row.id(), TransactionStatus.COMPLETED,
                    "Imported from statement batch " + batchId);
            transactions.create(ownerId, create, "statement:" + batchId + ":" + row.id());
            jdbc.update("""
                    update statement_import_staging set review_status = 'confirmed', updated_at = ?
                    where id = ? and owner_id = ?
                    """, Timestamp.from(Instant.now()), row.id(), ownerId);
            reconciled++;
        }
        jdbc.update("""
                update statement_import_batches
                set status = 'confirmed', reconciled_count = ?, updated_at = ?
                where id = ? and owner_id = ?
                """, reconciled, Timestamp.from(Instant.now()), batchId, ownerId);
        return getBatch(ownerId, batchId);
    }

    private void validateRow(StageRow row, AccountEntity account) {
        if (row.amountMinor() == null || row.amountMinor() <= 0) {
            throw new IllegalArgumentException("Statement amount must be positive");
        }
        if (!Set.of("inflow", "outflow", "unknown").contains(row.direction().toLowerCase(Locale.ROOT))) {
            throw new IllegalArgumentException("Statement direction must be inflow, outflow, or unknown");
        }
        if (!account.getCurrencyCode().equals(row.currencyCode().toUpperCase(Locale.ROOT))) {
            throw new IllegalArgumentException("Statement row currency must match the account currency");
        }
        if (row.transactionDate() == null) throw new IllegalArgumentException("Transaction date is required");
    }

    private String findDuplicate(String ownerId, String accountId, StageRow row) {
        String direction = row.direction().toLowerCase(Locale.ROOT);
        String type = "inflow".equals(direction) ? "income" : "outflow".equals(direction) ? "expense" : null;
        if (type == null) return null;
        return jdbc.query("""
                select id from transactions
                where owner_id = ? and source_account_id = ? and local_date = ?
                  and amount_minor = ? and type = ? and deleted_at is null
                order by created_at desc, id desc limit 1
                """, rs -> rs.next() ? rs.getString("id") : null,
                ownerId, accountId, row.transactionDate(), row.amountMinor(), type);
    }

    private void ensureBatchOwner(String ownerId, String batchId) {
        Integer count = jdbc.queryForObject(
                "select count(*) from statement_import_batches where id = ? and owner_id = ?",
                Integer.class, batchId, ownerId);
        if (count == null || count == 0) throw new ResourceNotFoundException("Statement batch not found");
    }

    private AccountEntity accountForBatch(String ownerId, String batchId) {
        String accountId = jdbc.queryForObject(
                "select account_id from statement_import_batches where id = ? and owner_id = ?",
                String.class, batchId, ownerId);
        return accounts.findByIdAndOwnerIdAndDeletedAtIsNull(accountId, ownerId)
                .orElseThrow(() -> new ResourceNotFoundException("Statement account not found"));
    }

    private String safeJson(String raw) {
        if (raw == null || raw.isBlank()) return "{}";
        try {
            mapper.readTree(raw);
            return raw;
        } catch (Exception ex) {
            throw new IllegalArgumentException("rawRowJson must contain valid JSON");
        }
    }

    private record StagingRow(String id, LocalDate date, String description, String referenceNumber,
                              long amountMinor, String direction, String currencyCode,
                              String reviewStatus) {}
}
