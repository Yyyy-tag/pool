-- Private admin password authentication & session signing secret.
-- Isolated from remote_config so it is NEVER exposed in /api/v1/bootstrap.
CREATE TABLE IF NOT EXISTS admin_auth (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  password_salt TEXT NOT NULL,
  password_hash TEXT NOT NULL,
  session_secret TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
