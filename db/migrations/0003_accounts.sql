CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE users (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  username text NOT NULL UNIQUE CHECK (username COLLATE "C" ~ '^[a-z0-9_]{3,32}$'),
  password_hash text NOT NULL,
  role text NOT NULL DEFAULT 'member' CHECK (role IN ('member','admin')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE user_sessions (
  token_hash bytea PRIMARY KEY CHECK (octet_length(token_hash) = 32),
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  expires_at timestamptz NOT NULL
);

CREATE INDEX user_sessions_expires_at_idx ON user_sessions (expires_at);
CREATE INDEX user_sessions_user_id_idx ON user_sessions (user_id);

ALTER TABLE services ADD COLUMN owner_id uuid REFERENCES users(id);
ALTER TABLE services ADD CONSTRAINT services_owner_private
  CHECK (owner_id IS NULL OR visibility = 'private');
CREATE INDEX services_owner_id_idx ON services (owner_id, name, id)
  WHERE owner_id IS NOT NULL;
