-- V9: Module #36 AI Financial Assistant conversations and audit-safe grounded messages.

CREATE TABLE ai_conversations (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    title VARCHAR(160) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,
    CONSTRAINT fk_ai_conv_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT
);

CREATE INDEX ix_ai_conversations_owner ON ai_conversations (owner_id, updated_at DESC);

CREATE TABLE ai_messages (
    id VARCHAR(128) PRIMARY KEY,
    conversation_id VARCHAR(128) NOT NULL,
    owner_id VARCHAR(128) NOT NULL,
    role VARCHAR(16) NOT NULL CHECK (role IN ('user', 'assistant', 'system')),
    content_text TEXT NOT NULL,
    intent VARCHAR(64),
    period_start DATE,
    period_end DATE,
    currency_filter CHAR(3) CHECK (currency_filter IS NULL OR char_length(trim(currency_filter)) = 3),
    provider_name VARCHAR(64) NOT NULL,
    provider_status VARCHAR(32) NOT NULL
        CHECK (provider_status IN ('grounded_local_only', 'completed', 'blocked', 'failed')),
    grounded_facts_json TEXT,
    disclaimers_json TEXT,
    prompt_tokens INTEGER NOT NULL DEFAULT 0 CHECK (prompt_tokens >= 0),
    completion_tokens INTEGER NOT NULL DEFAULT 0 CHECK (completion_tokens >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_ai_msg_conv FOREIGN KEY (conversation_id) REFERENCES ai_conversations(id) ON DELETE CASCADE,
    CONSTRAINT fk_ai_msg_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT
);

CREATE INDEX ix_ai_messages_conv_time ON ai_messages (conversation_id, created_at ASC);
CREATE INDEX ix_ai_messages_owner_time ON ai_messages (owner_id, created_at DESC);
