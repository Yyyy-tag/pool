-- Shuichi (水池 / Pool) — Cloudflare D1 (SQLite) initial schema
-- Strictly privacy-first: stores ZERO student IDs, passwords, cookies, timetables, or grades.

-- 1. Anonymous app installations (keyed by client-generated random UUID)
CREATE TABLE IF NOT EXISTS installs (
  install_id TEXT PRIMARY KEY,
  platform TEXT NOT NULL DEFAULT 'android',
  first_version TEXT NOT NULL,
  last_version TEXT NOT NULL,
  last_build INTEGER NOT NULL DEFAULT 0,
  os_version TEXT NOT NULL DEFAULT '',
  first_seen_at TEXT NOT NULL,
  last_seen_at TEXT NOT NULL,
  total_pings INTEGER NOT NULL DEFAULT 1
);

CREATE INDEX IF NOT EXISTS idx_installs_last_seen ON installs(last_seen_at);
CREATE INDEX IF NOT EXISTS idx_installs_last_version ON installs(last_version);

-- 2. Daily active deduplication table (day in Asia/Shanghai YYYY-MM-DD)
CREATE TABLE IF NOT EXISTS daily_active (
  day TEXT NOT NULL,
  install_id TEXT NOT NULL,
  app_version TEXT NOT NULL,
  build_number INTEGER NOT NULL DEFAULT 0,
  platform TEXT NOT NULL DEFAULT 'android',
  created_at TEXT NOT NULL,
  PRIMARY KEY (day, install_id)
);

CREATE INDEX IF NOT EXISTS idx_daily_active_day_ver ON daily_active(day, app_version);

-- 3. In-app user feedback (zero GitHub account required)
CREATE TABLE IF NOT EXISTS feedbacks (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  category TEXT NOT NULL DEFAULT 'bug',
  content TEXT NOT NULL,
  contact TEXT NOT NULL DEFAULT '',
  app_version TEXT NOT NULL DEFAULT '',
  build_number INTEGER NOT NULL DEFAULT 0,
  platform TEXT NOT NULL DEFAULT 'android',
  diagnostics TEXT NOT NULL DEFAULT '',
  install_id TEXT NOT NULL DEFAULT '',
  ip_hash TEXT NOT NULL DEFAULT '',
  github_issue_url TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'open',
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_feedbacks_status_created ON feedbacks(status, created_at DESC);

-- 4. Managed app releases (overrides GitHub Releases auto-cache when active)
CREATE TABLE IF NOT EXISTS releases (
  version TEXT PRIMARY KEY,
  build_number INTEGER NOT NULL DEFAULT 0,
  notes TEXT NOT NULL DEFAULT '',
  download_url TEXT NOT NULL,
  mirror_url TEXT NOT NULL DEFAULT '',
  min_supported_build INTEGER NOT NULL DEFAULT 0,
  force_update INTEGER NOT NULL DEFAULT 0,
  published_at TEXT NOT NULL,
  is_active INTEGER NOT NULL DEFAULT 1
);

CREATE INDEX IF NOT EXISTS idx_releases_active_build ON releases(is_active, build_number DESC);

-- 5. Lightweight campus/app announcements (e.g. JWXT maintenance alert)
CREATE TABLE IF NOT EXISTS announcements (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  body TEXT NOT NULL DEFAULT '',
  level TEXT NOT NULL DEFAULT 'info',
  min_build INTEGER NOT NULL DEFAULT 0,
  max_build INTEGER NOT NULL DEFAULT 999999,
  link_url TEXT NOT NULL DEFAULT '',
  starts_at TEXT NOT NULL DEFAULT '',
  ends_at TEXT NOT NULL DEFAULT '',
  is_active INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_announcements_active ON announcements(is_active, created_at DESC);

-- 6. Read-only global remote config (e.g. recommended term_start_monday)
CREATE TABLE IF NOT EXISTS remote_config (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

-- 7. Sliding-window rate limit buckets (keyed by salted SHA-256 IP hash, never raw IP)
CREATE TABLE IF NOT EXISTS rate_limits (
  bucket_key TEXT PRIMARY KEY,
  hits INTEGER NOT NULL DEFAULT 1,
  window_start INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_rate_limits_window ON rate_limits(window_start);
