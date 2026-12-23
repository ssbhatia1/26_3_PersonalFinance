package com.personalfinance.features.reports.service;

import com.personalfinance.features.reports.dto.ReportResponses.AccountReport;
import com.personalfinance.features.reports.dto.ReportResponses.AccountRow;
import com.personalfinance.features.reports.dto.ReportResponses.BudgetReport;
import com.personalfinance.features.reports.dto.ReportResponses.BudgetRow;
import com.personalfinance.features.reports.dto.ReportResponses.CashFlow;
import com.personalfinance.features.reports.dto.ReportResponses.CashFlowRow;
import com.personalfinance.features.reports.dto.ReportResponses.CategoryReport;
import com.personalfinance.features.reports.dto.ReportResponses.CategoryRow;
import com.personalfinance.features.reports.dto.ReportResponses.GoalReport;
import com.personalfinance.features.reports.dto.ReportResponses.GoalRow;
import com.personalfinance.features.reports.dto.ReportResponses.InvestmentReport;
import com.personalfinance.features.reports.dto.ReportResponses.InvestmentRow;
import com.personalfinance.features.reports.dto.ReportResponses.LoanReport;
import com.personalfinance.features.reports.dto.ReportResponses.LoanRow;
import com.personalfinance.features.reports.dto.ReportResponses.MonthlyReport;
import com.personalfinance.features.reports.dto.ReportResponses.MonthlyRow;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;

import java.math.BigDecimal;
import java.math.BigInteger;
import java.time.LocalDate;
import java.util.List;

@Service
public class ReportsService {
    private final JdbcTemplate jdbcTemplate;

    public ReportsService(JdbcTemplate jdbcTemplate) {
        this.jdbcTemplate = jdbcTemplate;
    }

    public CashFlow cashFlow(String ownerId, LocalDate startDate, LocalDate endDate) {
        validateRange(startDate, endDate);
        List<CashFlowRow> rows = jdbcTemplate.query("""
                select currency_code,
                       coalesce(sum(case when type = 'income' then amount_minor else 0 end), 0) income_minor,
                       coalesce(sum(case when type = 'expense' then amount_minor else 0 end), 0) expense_minor,
                       count(*) filter (where type = 'income') income_count,
                       count(*) filter (where type = 'expense') expense_count
                from transactions
                where owner_id = ? and deleted_at is null and status = 'completed'
                  and type in ('income', 'expense') and local_date between ? and ?
                group by currency_code order by currency_code
                """, (rs, row) -> {
            BigInteger income = integer(rs.getObject("income_minor"));
            BigInteger expense = integer(rs.getObject("expense_minor"));
            return new CashFlowRow(rs.getString("currency_code").trim(), income, expense,
                    income.subtract(expense), rs.getLong("income_count"), rs.getLong("expense_count"));
        }, ownerId, startDate, endDate);
        return new CashFlow(startDate, endDate, rows);
    }

    public CategoryReport categories(String ownerId, String type, LocalDate startDate,
                                     LocalDate endDate, String accountId) {
        validateRange(startDate, endDate);
        if (!"income".equals(type) && !"expense".equals(type)) {
            throw new IllegalArgumentException("Report type must be income or expense.");
        }
        accountId = validateAccountFilter(ownerId, accountId);
        List<CategoryRow> rows = jdbcTemplate.query("""
                select t.category_id, coalesce(c.name, 'Uncategorized') category_name,
                       t.currency_code, sum(t.amount_minor) amount_minor, count(*) transaction_count
                from transactions t
                left join categories c on c.owner_id = t.owner_id and c.id = t.category_id
                     and c.deleted_at is null
                where t.owner_id = ? and t.deleted_at is null and t.status = 'completed'
                  and t.type = ? and t.local_date between ? and ?
                  and (cast(? as varchar) is null or t.source_account_id = ?)
                group by t.category_id, c.name, t.currency_code
                order by t.currency_code, amount_minor desc, category_name
                """, (rs, row) -> new CategoryRow(rs.getString("category_id"),
                rs.getString("category_name"), rs.getString("currency_code").trim(),
                integer(rs.getObject("amount_minor")), rs.getLong("transaction_count")),
                ownerId, type, startDate, endDate, accountId, accountId);
        return new CategoryReport(startDate, endDate, type, rows);
    }

    public MonthlyReport monthly(String ownerId, LocalDate startDate, LocalDate endDate) {
        validateRange(startDate, endDate);
        List<MonthlyRow> rows = jdbcTemplate.query("""
                select to_char(date_trunc('month', local_date), 'YYYY-MM') month_key,
                       currency_code,
                       coalesce(sum(case when type = 'income' then amount_minor else 0 end), 0) income_minor,
                       coalesce(sum(case when type = 'expense' then amount_minor else 0 end), 0) expense_minor
                from transactions
                where owner_id = ? and deleted_at is null and status = 'completed'
                  and type in ('income', 'expense') and local_date between ? and ?
                group by date_trunc('month', local_date), currency_code
                order by date_trunc('month', local_date), currency_code
                """, (rs, row) -> {
            BigInteger income = integer(rs.getObject("income_minor"));
            BigInteger expense = integer(rs.getObject("expense_minor"));
            return new MonthlyRow(rs.getString("month_key"), rs.getString("currency_code").trim(),
                    income, expense, income.subtract(expense));
        }, ownerId, startDate, endDate);
        return new MonthlyReport(startDate, endDate, rows);
    }

    public AccountReport accounts(String ownerId, LocalDate startDate, LocalDate endDate) {
        validateRange(startDate, endDate);
        List<AccountRow> rows = jdbcTemplate.query("""
                select a.id account_id, a.name account_name, a.type account_type,
                       a.currency_code, a.current_balance_minor,
                       coalesce(sum(case when t.type = 'income' and t.source_account_id = a.id
                                         then t.amount_minor else 0 end), 0) income_minor,
                       coalesce(sum(case when t.type = 'expense' and t.source_account_id = a.id
                                         then t.amount_minor else 0 end), 0) expense_minor,
                       coalesce(sum(case when t.type = 'transfer' and t.destination_account_id = a.id
                                         then t.amount_minor else 0 end), 0) transfers_in_minor,
                       coalesce(sum(case when t.type = 'transfer' and t.source_account_id = a.id
                                         then t.amount_minor else 0 end), 0) transfers_out_minor
                from accounts a
                left join transactions t on t.owner_id = a.owner_id and t.deleted_at is null
                     and t.status = 'completed' and t.local_date between ? and ?
                     and (t.source_account_id = a.id or t.destination_account_id = a.id)
                where a.owner_id = ? and a.deleted_at is null and a.status = 'active'
                group by a.id, a.name, a.type, a.currency_code, a.current_balance_minor
                order by a.name, a.id
                """, (rs, row) -> new AccountRow(rs.getString("account_id"),
                rs.getString("account_name"), rs.getString("account_type"),
                rs.getString("currency_code").trim(), rs.getLong("current_balance_minor"),
                integer(rs.getObject("income_minor")), integer(rs.getObject("expense_minor")),
                integer(rs.getObject("transfers_in_minor")), integer(rs.getObject("transfers_out_minor"))),
                startDate, endDate, ownerId);
        return new AccountReport(startDate, endDate, rows);
    }

    public BudgetReport budgets(String ownerId, LocalDate startDate, LocalDate endDate) {
        validateRange(startDate, endDate);
        List<BudgetRow> rows = jdbcTemplate.query("""
                select b.id, b.name, b.scope, b.period_type, b.currency_code,
                       b.amount_limit_minor,
                       coalesce(sum(t.amount_minor), 0) actual_minor,
                       count(t.id) transaction_count
                from budgets b
                left join transactions t on t.owner_id = b.owner_id
                     and t.deleted_at is null and t.status = 'completed' and t.type = 'expense'
                     and t.currency_code = b.currency_code
                     and t.local_date >= greatest(b.start_date, ?)
                     and t.local_date <= least(b.end_date, ?)
                     and (b.scope = 'overall'
                          or (b.scope = 'category' and t.category_id = b.category_id)
                          or (b.scope = 'account' and t.source_account_id = b.account_id))
                where b.owner_id = ? and b.deleted_at is null
                  and b.start_date <= ? and b.end_date >= ?
                group by b.id, b.name, b.scope, b.period_type, b.currency_code,
                         b.amount_limit_minor
                order by b.currency_code, b.start_date, b.name, b.id
                """, (rs, row) -> {
            BigInteger limit = integer(rs.getObject("amount_limit_minor"));
            BigInteger actual = integer(rs.getObject("actual_minor"));
            return new BudgetRow(rs.getString("id"), rs.getString("name"),
                    rs.getString("scope"), rs.getString("period_type"),
                    rs.getString("currency_code").trim(), limit, actual,
                    limit.subtract(actual), rs.getLong("transaction_count"));
        }, startDate, endDate, ownerId, endDate, startDate);
        return new BudgetReport(startDate, endDate, rows);
    }

    public LoanReport loans(String ownerId, LocalDate startDate, LocalDate endDate) {
        validateRange(startDate, endDate);
        List<LoanRow> rows = jdbcTemplate.query("""
                select l.currency_code,
                       count(*) filter (where l.status = 'active') active_loans,
                       coalesce(sum(l.principal_minor), 0) principal_minor,
                       coalesce(sum(l.outstanding_minor), 0) outstanding_minor,
                       coalesce(sum(r.payment_minor), 0) payments_minor,
                       coalesce(sum(r.principal_minor), 0) principal_paid_minor,
                       coalesce(sum(r.interest_minor), 0) interest_paid_minor,
                       coalesce(sum(r.repayment_count), 0) repayment_count
                from loans l
                left join (
                    select owner_id, loan_id, sum(payment_minor) payment_minor,
                           sum(principal_minor) principal_minor, sum(interest_minor) interest_minor,
                           count(*) repayment_count
                    from loan_repayments where owner_id = ? and payment_date between ? and ?
                    group by owner_id, loan_id
                ) r on r.owner_id = l.owner_id and r.loan_id = l.id
                where l.owner_id = ? and l.deleted_at is null
                group by l.currency_code order by l.currency_code
                """, (rs, row) -> new LoanRow(rs.getString("currency_code").trim(),
                rs.getLong("active_loans"), integer(rs.getObject("principal_minor")),
                integer(rs.getObject("outstanding_minor")), integer(rs.getObject("payments_minor")),
                integer(rs.getObject("principal_paid_minor")), integer(rs.getObject("interest_paid_minor")),
                rs.getLong("repayment_count")), ownerId, startDate, endDate, ownerId);
        return new LoanReport(startDate, endDate, rows);
    }

    public InvestmentReport investments(String ownerId) {
        List<InvestmentRow> rows = jdbcTemplate.query("""
                select currency_code, type, status,
                       coalesce(sum(invested_minor), 0) invested_minor,
                       coalesce(sum(current_value_minor), 0) current_value_minor,
                       count(*) investment_count
                from investments
                where owner_id = ? and deleted_at is null
                group by currency_code, type, status
                order by currency_code, type, status
                """, (rs, row) -> {
            BigInteger invested = integer(rs.getObject("invested_minor"));
            BigInteger current = integer(rs.getObject("current_value_minor"));
            return new InvestmentRow(rs.getString("currency_code").trim(),
                    rs.getString("type"), rs.getString("status"), invested,
                    current, current.subtract(invested), rs.getLong("investment_count"));
        }, ownerId);
        return new InvestmentReport(rows);
    }

    public GoalReport goals(String ownerId, LocalDate startDate, LocalDate endDate) {
        validateRange(startDate, endDate);
        List<GoalRow> rows = jdbcTemplate.query("""
                select currency_code, count(*) goal_count,
                       count(*) filter (where is_completed) completed_count,
                       coalesce(sum(target_minor), 0) target_minor,
                       coalesce(sum(current_minor), 0) current_minor,
                       count(*) filter (where not is_completed and target_date < current_date) overdue_count
                from financial_goals
                where owner_id = ? and deleted_at is null and target_date between ? and ?
                group by currency_code order by currency_code
                """, (rs, row) -> {
            BigInteger target = integer(rs.getObject("target_minor"));
            BigInteger current = integer(rs.getObject("current_minor"));
            BigInteger remaining = target.subtract(current).max(BigInteger.ZERO);
            return new GoalRow(rs.getString("currency_code").trim(), rs.getLong("goal_count"),
                    rs.getLong("completed_count"), target, current, remaining,
                    rs.getLong("overdue_count"));
        }, ownerId, startDate, endDate);
        return new GoalReport(startDate, endDate, rows);
    }

    private String validateAccountFilter(String ownerId, String accountId) {
        if (accountId == null || accountId.isBlank()) return null;
        String normalized = accountId.trim();
        Boolean owned = jdbcTemplate.queryForObject("""
                select exists(select 1 from accounts
                              where owner_id = ? and id = ? and deleted_at is null)
                """, Boolean.class, ownerId, normalized);
        if (!Boolean.TRUE.equals(owned)) {
            throw new IllegalArgumentException("Account was not found for the authenticated user.");
        }
        return normalized;
    }

    private static void validateRange(LocalDate startDate, LocalDate endDate) {
        if (startDate == null || endDate == null || endDate.isBefore(startDate)) {
            throw new IllegalArgumentException("A valid inclusive startDate/endDate range is required.");
        }
    }

    private static BigInteger integer(Object value) {
        if (value == null) return BigInteger.ZERO;
        if (value instanceof BigInteger result) return result;
        if (value instanceof BigDecimal decimal) return decimal.toBigIntegerExact();
        return BigInteger.valueOf(((Number) value).longValue());
    }
}
