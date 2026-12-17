-- Run as the database operator with -v username=... and ON_ERROR_STOP=1.
-- No password is passed through SQL. An existing member becomes admin.
-- \gset errors if no account matches, preventing a misleading success.
UPDATE users SET role='admin'
WHERE username=:'username'
RETURNING username AS promoted_username
\gset
\echo Promoted :promoted_username
