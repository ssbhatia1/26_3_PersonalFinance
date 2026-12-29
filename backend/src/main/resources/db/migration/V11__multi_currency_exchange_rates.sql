-- V11: Module #46 Multi-Currency Management exchange rates with explicit provenance.
-- Never silently converts amounts without a recorded rate, source, and effective timestamp.

CREATE TABLE exchange_rates (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    base_currency CHAR(3) NOT NULL CHECK (char_length(trim(base_currency)) = 3),
    quote_currency CHAR(3) NOT NULL CHECK (char_length(trim(quote_currency)) = 3),
    rate NUMERIC(19, 8) NOT NULL CHECK (rate > 0),
    source VARCHAR(120) NOT NULL,
    effective_at_utc TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT ck_exchange_rate_distinct_pair CHECK (base_currency <> quote_currency),
    CONSTRAINT uq_exchange_rate_owner_pair UNIQUE (owner_id, base_currency, quote_currency),
    CONSTRAINT fk_exchange_rate_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT
);

CREATE INDEX ix_exchange_rates_owner ON exchange_rates (owner_id, base_currency, quote_currency);
