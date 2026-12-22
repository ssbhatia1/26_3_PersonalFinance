package com.personalfinance.features.dashboard.repository;

import com.personalfinance.features.transactions.entity.TransactionStatus;
import com.personalfinance.features.transactions.entity.TransactionType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.math.BigDecimal;
import java.math.BigInteger;
import java.sql.Timestamp;
import java.time.LocalDate;
import java.util.List;

@Repository
public class DashboardReadRepository {
    private final JdbcTemplate jdbcTemplate;

    public DashboardReadRepository(JdbcTemplate jdbcTemplate) { this.jdbcTemplate = jdbcTemplate; }

    public List<FlowTotal> incomeExpenseTotals(String ownerId, LocalDate startDate, LocalDate endDate) {
        return jdbcTemplate.query("""
                select currency_code,
                       coalesce(sum(case when type in ('income', 'refund') then amount_minor else 0 end), 0) as income_minor,
                       coalesce(sum(case when type in ('expense', 'reversal') then amount_minor else 0 end), 0) as expense_minor,
                       count(*) filter (where type in ('income', 'refund')) as income_count,
                       count(*) filter (where type in ('expense', 'reversal')) as expense_count
                from transactions
                where owner_id = ? and deleted_at is null and status = 'completed'
                  and type in ('income', 'refund', 'expense', 'reversal') and local_date between ? and ?
                group by currency_code order by currency_code
                """, (rs, row) -> new FlowTotal(rs.getString("currency_code").trim(),
                integer(rs.getObject("income_minor")), integer(rs.getObject("expense_minor")),
                rs.getLong("income_count"), rs.getLong("expense_count")), ownerId, startDate, endDate);
    }

    public List<CategoryTotal> categorySpending(String ownerId, LocalDate startDate, LocalDate endDate) {
        return jdbcTemplate.query("""
                select t.currency_code, t.category_id, coalesce(c.name, 'Uncategorized') as category_name,
                       coalesce(sum(t.amount_minor), 0) as expense_minor
                from transactions t
                left join categories c on c.owner_id = t.owner_id and c.id = t.category_id
                where t.owner_id = ? and t.deleted_at is null and t.status = 'completed'
                  and t.type in ('expense', 'reversal') and t.local_date between ? and ?
                group by t.currency_code, t.category_id, c.name
                order by t.currency_code, expense_minor desc, category_name
                """, (rs, row) -> new CategoryTotal(rs.getString("currency_code").trim(),
                rs.getString("category_id"), rs.getString("category_name"),
                integer(rs.getObject("expense_minor"))), ownerId, startDate, endDate);
    }

    public List<MonthlyTotal> monthlyTrends(String ownerId, LocalDate startDate, LocalDate endDate) {
        return jdbcTemplate.query("""
                select to_char(date_trunc('month', local_date), 'YYYY-MM') as month,
                       currency_code,
                       coalesce(sum(case when type in ('income', 'refund') then amount_minor else 0 end), 0) as income_minor,
                       coalesce(sum(case when type in ('expense', 'reversal') then amount_minor else 0 end), 0) as expense_minor
                from transactions
                where owner_id = ? and deleted_at is null and status = 'completed'
                  and type in ('income', 'refund', 'expense', 'reversal') and local_date between ? and ?
                group by date_trunc('month', local_date), currency_code
                order by date_trunc('month', local_date), currency_code
                """, (rs, row) -> new MonthlyTotal(rs.getString("month"), rs.getString("currency_code").trim(),
                integer(rs.getObject("income_minor")), integer(rs.getObject("expense_minor"))),
                ownerId, startDate, endDate);
    }

    public List<RecentTransaction> recentTransactions(String ownerId, LocalDate startDate,
                                                      LocalDate endDate, int limit) {
        return jdbcTemplate.query("""
                select t.id, t.occurred_at_utc, t.local_date, t.timezone_id, t.description,
                       t.category_id, c.name as category_name, t.source_account_id, a.name as account_name,
                       t.destination_account_id, t.type, t.status, t.amount_minor, t.currency_code
                from transactions t
                left join categories c on c.owner_id = t.owner_id and c.id = t.category_id
                left join accounts a on a.owner_id = t.owner_id and a.id = t.source_account_id
                where t.owner_id = ? and t.deleted_at is null and t.local_date between ? and ?
                order by t.occurred_at_utc desc, t.id desc
                limit ?
                """, (rs, row) -> {
            Timestamp occurred = rs.getTimestamp("occurred_at_utc");
            java.sql.Date local = rs.getDate("local_date");
            return new RecentTransaction(rs.getString("id"), occurred.toInstant(), local.toLocalDate(),
                    rs.getString("timezone_id"), rs.getString("description"), rs.getString("category_id"),
                    rs.getString("category_name"), rs.getString("source_account_id"), rs.getString("account_name"),
                    rs.getString("destination_account_id"), TransactionType.fromValue(rs.getString("type")),
                    TransactionStatus.fromValue(rs.getString("status")), rs.getLong("amount_minor"),
                    rs.getString("currency_code").trim());
        }, ownerId, startDate, endDate, limit);
    }

    private static BigInteger integer(Object value) {
        if (value == null) return BigInteger.ZERO;
        if (value instanceof BigInteger result) return result;
        if (value instanceof BigDecimal decimal) return decimal.toBigIntegerExact();
        return BigInteger.valueOf(((Number) value).longValue());
    }

    public record FlowTotal(String currencyCode, BigInteger incomeMinor, BigInteger expenseMinor,
                            long incomeCount, long expenseCount) { }
    public record CategoryTotal(String currencyCode, String categoryId, String categoryName,
                                BigInteger expenseMinor) { }
    public record MonthlyTotal(String month, String currencyCode, BigInteger incomeMinor,
                               BigInteger expenseMinor) { }
    public record RecentTransaction(String id, java.time.Instant occurredAtUtc, LocalDate localDate,
                                    String timezoneId, String description, String categoryId,
                                    String categoryName, String accountId, String accountName,
                                    String destinationAccountId, TransactionType type, TransactionStatus status,
                                    long amountMinor, String currencyCode) { }
}
