ALTER TABLE users ADD COLUMN username VARCHAR(64);

CREATE UNIQUE INDEX uq_users_username_normalized
    ON users (lower(username))
    WHERE username IS NOT NULL;
