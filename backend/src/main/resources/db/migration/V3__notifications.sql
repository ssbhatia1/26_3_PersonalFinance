CREATE TABLE notifications (
    id VARCHAR(128) PRIMARY KEY,
    owner_id VARCHAR(128) NOT NULL,
    type VARCHAR(32) NOT NULL,
    status VARCHAR(16) NOT NULL DEFAULT 'unread'
        CHECK (status IN ('unread', 'read', 'dismissed')),
    title VARCHAR(200) NOT NULL,
    body VARCHAR(1000) NOT NULL,
    source_event_id VARCHAR(180),
    occurred_at_utc TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    read_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_notifications_owner_id UNIQUE (owner_id, id),
    CONSTRAINT uq_notifications_owner_event UNIQUE (owner_id, source_event_id),
    CONSTRAINT fk_notifications_owner FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE RESTRICT
);

CREATE INDEX ix_notifications_owner_created ON notifications(owner_id, created_at DESC);
CREATE INDEX ix_notifications_owner_unread ON notifications(owner_id, status) WHERE status = 'unread';
