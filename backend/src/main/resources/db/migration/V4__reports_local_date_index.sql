-- Report APIs filter by the user's local calendar date rather than UTC event time.
CREATE INDEX idx_transactions_owner_local_date_reports
    ON transactions (owner_id, local_date, currency_code)
    INCLUDE (type, amount_minor, source_account_id, destination_account_id, category_id)
    WHERE deleted_at IS NULL AND status = 'completed';
