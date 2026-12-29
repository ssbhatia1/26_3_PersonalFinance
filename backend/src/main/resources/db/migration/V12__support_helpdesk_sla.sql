CREATE TABLE support_agents (
    user_id VARCHAR(128) PRIMARY KEY,
    role VARCHAR(16) NOT NULL CHECK (role IN ('agent', 'admin')),
    active BOOLEAN NOT NULL DEFAULT TRUE,
    granted_by_user_id VARCHAR(128),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_support_agent_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT fk_support_agent_grantor FOREIGN KEY (granted_by_user_id) REFERENCES users(id) ON DELETE SET NULL
);

CREATE TABLE support_ticket_categories (
    category_key VARCHAR(32) PRIMARY KEY,
    label VARCHAR(80) NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO support_ticket_categories (category_key, label) VALUES
    ('bug_report', 'Bug report'),
    ('data_recovery', 'Data recovery'),
    ('billing_inquiry', 'Billing inquiry'),
    ('feature_feedback', 'Feature feedback'),
    ('other', 'Other');

CREATE TABLE support_sla_policies (
    priority VARCHAR(16) PRIMARY KEY CHECK (priority IN ('low', 'normal', 'high', 'urgent')),
    first_response_minutes INTEGER NOT NULL CHECK (first_response_minutes > 0),
    resolution_minutes INTEGER NOT NULL CHECK (resolution_minutes > 0),
    timezone_id VARCHAR(64) NOT NULL DEFAULT 'UTC',
    business_start TIME NOT NULL DEFAULT TIME '09:00',
    business_end TIME NOT NULL DEFAULT TIME '17:00',
    business_days_mask SMALLINT NOT NULL DEFAULT 62 CHECK (business_days_mask BETWEEN 1 AND 127),
    escalation_after_minutes INTEGER NOT NULL DEFAULT 60 CHECK (escalation_after_minutes >= 0),
    escalation_target_agent_id VARCHAR(128),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_support_sla_escalation_agent FOREIGN KEY (escalation_target_agent_id)
        REFERENCES support_agents(user_id) ON DELETE SET NULL,
    CONSTRAINT ck_support_sla_business_hours CHECK (business_end > business_start)
);

INSERT INTO support_sla_policies
    (priority, first_response_minutes, resolution_minutes, escalation_after_minutes)
VALUES
    ('low', 480, 2400, 480),
    ('normal', 240, 1200, 240),
    ('high', 120, 600, 120),
    ('urgent', 60, 240, 60);

CREATE TABLE support_sla_escalation_rules (
    priority VARCHAR(16) NOT NULL REFERENCES support_sla_policies(priority) ON DELETE CASCADE,
    escalation_level INTEGER NOT NULL CHECK (escalation_level BETWEEN 1 AND 10),
    overdue_business_minutes INTEGER NOT NULL CHECK (overdue_business_minutes >= 0),
    target_agent_id VARCHAR(128) REFERENCES support_agents(user_id) ON DELETE SET NULL,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (priority, escalation_level)
);

INSERT INTO support_sla_escalation_rules
    (priority, escalation_level, overdue_business_minutes, enabled)
VALUES
    ('low', 1, 480, TRUE), ('low', 2, 960, TRUE),
    ('normal', 1, 240, TRUE), ('normal', 2, 480, TRUE),
    ('high', 1, 120, TRUE), ('high', 2, 240, TRUE),
    ('urgent', 1, 60, TRUE), ('urgent', 2, 120, TRUE);

CREATE TABLE support_business_holidays (
    holiday_date DATE PRIMARY KEY,
    name VARCHAR(120) NOT NULL
);

CREATE TABLE support_tickets (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    subject VARCHAR(160) NOT NULL CHECK (length(trim(subject)) BETWEEN 1 AND 160),
    category VARCHAR(32) NOT NULL REFERENCES support_ticket_categories(category_key),
    priority VARCHAR(16) NOT NULL REFERENCES support_sla_policies(priority),
    status VARCHAR(24) NOT NULL DEFAULT 'open'
        CHECK (status IN ('open', 'in_progress', 'waiting_customer', 'resolved', 'closed')),
    assigned_agent_id VARCHAR(128) REFERENCES support_agents(user_id) ON DELETE SET NULL,
    diagnostics_json JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    first_response_due_at TIMESTAMPTZ NOT NULL,
    resolution_due_at TIMESTAMPTZ NOT NULL,
    first_response_at TIMESTAMPTZ,
    resolved_at TIMESTAMPTZ,
    sla_paused_at TIMESTAMPTZ,
    sla_paused_business_minutes BIGINT NOT NULL DEFAULT 0 CHECK (sla_paused_business_minutes >= 0),
    escalation_level INTEGER NOT NULL DEFAULT 0 CHECK (escalation_level >= 0),
    CONSTRAINT fk_support_ticket_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT
);

CREATE INDEX ix_support_tickets_owner_created ON support_tickets (owner_id, created_at DESC);
CREATE INDEX ix_support_tickets_agent_status_created
    ON support_tickets (assigned_agent_id, status, created_at DESC);
CREATE INDEX ix_support_tickets_sla_due
    ON support_tickets (first_response_due_at, resolution_due_at)
    WHERE status NOT IN ('resolved', 'closed', 'waiting_customer');

CREATE TABLE support_ticket_messages (
    id VARCHAR(128) PRIMARY KEY,
    ticket_id VARCHAR(128) NOT NULL REFERENCES support_tickets(id) ON DELETE CASCADE,
    author_user_id VARCHAR(128) NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    visibility VARCHAR(16) NOT NULL CHECK (visibility IN ('public', 'internal')),
    body TEXT NOT NULL CHECK (length(trim(body)) BETWEEN 1 AND 10000),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX ix_support_ticket_messages_ticket_time
    ON support_ticket_messages (ticket_id, created_at, id);

CREATE TABLE support_ticket_activity (
    id VARCHAR(128) PRIMARY KEY,
    ticket_id VARCHAR(128) NOT NULL REFERENCES support_tickets(id) ON DELETE CASCADE,
    actor_user_id VARCHAR(128) REFERENCES users(id) ON DELETE SET NULL,
    event_type VARCHAR(40) NOT NULL,
    visibility VARCHAR(16) NOT NULL CHECK (visibility IN ('public', 'internal')),
    from_value VARCHAR(160),
    to_value VARCHAR(160),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX ix_support_ticket_activity_ticket_time
    ON support_ticket_activity (ticket_id, created_at, id);

CREATE TABLE support_ticket_attachments (
    id VARCHAR(128) PRIMARY KEY,
    ticket_id VARCHAR(128) NOT NULL REFERENCES support_tickets(id) ON DELETE CASCADE,
    uploader_user_id VARCHAR(128) NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    file_name VARCHAR(255) NOT NULL,
    content_type VARCHAR(100) NOT NULL CHECK (content_type IN
        ('application/pdf', 'image/jpeg', 'image/png', 'text/plain')),
    file_size BIGINT NOT NULL CHECK (file_size > 0 AND file_size <= 5242880),
    storage_ref VARCHAR(512) NOT NULL,
    checksum_sha256 BYTEA NOT NULL,
    uploaded_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX ix_support_ticket_attachments_ticket
    ON support_ticket_attachments (ticket_id, uploaded_at);

CREATE TABLE support_sla_breaches (
    id VARCHAR(128) PRIMARY KEY,
    ticket_id VARCHAR(128) NOT NULL REFERENCES support_tickets(id) ON DELETE CASCADE,
    breach_type VARCHAR(24) NOT NULL CHECK (breach_type IN ('first_response', 'resolution')),
    escalation_level INTEGER NOT NULL DEFAULT 0,
    breached_at TIMESTAMPTZ NOT NULL,
    overdue_business_minutes INTEGER NOT NULL CHECK (overdue_business_minutes >= 0),
    UNIQUE (ticket_id, breach_type, escalation_level)
);

CREATE INDEX ix_support_sla_breaches_time ON support_sla_breaches (breached_at DESC);

CREATE TABLE support_notification_outbox (
    id VARCHAR(128) PRIMARY KEY,
    ticket_id VARCHAR(128) NOT NULL REFERENCES support_tickets(id) ON DELETE CASCADE,
    recipient_user_id VARCHAR(128) NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    event_type VARCHAR(32) NOT NULL CHECK (event_type IN
        ('ticket_created', 'agent_response', 'customer_reply', 'status_changed', 'assigned', 'sla_escalated')),
    delivery_status VARCHAR(24) NOT NULL DEFAULT 'provider_unconfigured'
        CHECK (delivery_status IN ('pending', 'sent', 'failed', 'provider_unconfigured')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX ix_support_notification_outbox_delivery
    ON support_notification_outbox (delivery_status, created_at);
