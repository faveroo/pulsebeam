-- Run as the database operator. Prints the code once; only its digest is stored.
-- Reissuing for a username replaces its unredeemed code.
WITH candidate AS MATERIALIZED (
  SELECT :'username'::text AS username, encode(gen_random_bytes(32), 'hex') AS code
), issued AS (
  INSERT INTO registration_invites (username, token_hash, expires_at)
  SELECT username, digest(code, 'sha256'), now() + interval '48 hours'
  FROM candidate
  WHERE NOT EXISTS (SELECT FROM users WHERE users.username = candidate.username)
  ON CONFLICT (username) DO UPDATE
  SET token_hash = excluded.token_hash, expires_at = excluded.expires_at
  WHERE registration_invites.used_at IS NULL
  RETURNING username
)
SELECT candidate.code FROM candidate JOIN issued USING (username)
\gset
\echo :code
