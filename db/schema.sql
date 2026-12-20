-- Retainr Cohort Explorer — SQLite schema
-- Executed on every boot (all statements are idempotent).
-- PRAGMA foreign_keys is enabled per-connection in src/db.jl.

CREATE TABLE IF NOT EXISTS users (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  email         TEXT    NOT NULL UNIQUE,
  username      TEXT    NOT NULL UNIQUE,
  password_hash TEXT    NOT NULL,
  password_salt TEXT    NOT NULL,
  created_at    TEXT    NOT NULL
);

CREATE TABLE IF NOT EXISTS sessions (
  token      TEXT    PRIMARY KEY,
  user_id    INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  csrf_token TEXT    NOT NULL,
  created_at TEXT    NOT NULL,
  expires_at TEXT    NOT NULL
);

CREATE INDEX IF NOT EXISTS ix_sessions_user ON sessions(user_id);

CREATE TABLE IF NOT EXISTS cohorts (
  id                  INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id             INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  name                TEXT    NOT NULL,
  acquisition_channel TEXT    NOT NULL,
  signup_week         TEXT    NOT NULL,
  size                INTEGER NOT NULL CHECK (size > 0),
  created_at          TEXT    NOT NULL,
  updated_at          TEXT    NOT NULL
);

CREATE INDEX IF NOT EXISTS ix_cohorts_user ON cohorts(user_id);
CREATE INDEX IF NOT EXISTS ix_cohorts_user_week ON cohorts(user_id, signup_week);
CREATE INDEX IF NOT EXISTS ix_cohorts_user_channel ON cohorts(user_id, acquisition_channel);

CREATE TABLE IF NOT EXISTS retention_weeks (
  id             INTEGER PRIMARY KEY AUTOINCREMENT,
  cohort_id      INTEGER NOT NULL REFERENCES cohorts(id) ON DELETE CASCADE,
  week_index     INTEGER NOT NULL CHECK (week_index >= 0),
  retained_users INTEGER NOT NULL CHECK (retained_users >= 0),
  UNIQUE (cohort_id, week_index)
);

CREATE INDEX IF NOT EXISTS ix_retention_cohort ON retention_weeks(cohort_id);

-- Staged CSV uploads waiting for the analyst to confirm the import.
CREATE TABLE IF NOT EXISTS staged_imports (
  token      TEXT    PRIMARY KEY,
  user_id    INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  payload    TEXT    NOT NULL,
  created_at TEXT    NOT NULL
);

CREATE INDEX IF NOT EXISTS ix_staged_imports_user ON staged_imports(user_id);
