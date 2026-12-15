CREATE TABLE registration_invites (
  username text PRIMARY KEY CHECK (username COLLATE "C" ~ '^[a-z0-9_]{3,32}$'),
  token_hash bytea NOT NULL UNIQUE CHECK (octet_length(token_hash) = 32),
  expires_at timestamptz NOT NULL,
  used_at timestamptz
);
