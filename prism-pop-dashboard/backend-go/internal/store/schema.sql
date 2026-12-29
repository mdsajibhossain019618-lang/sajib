-- Sajib Play Studio dashboard backend (PostgreSQL)
CREATE TABLE IF NOT EXISTS games (
  package_id TEXT PRIMARY KEY,
  tag TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  version TEXT NOT NULL DEFAULT '1.0.0',
  logo_url TEXT NOT NULL DEFAULT '',
  play_url TEXT NOT NULL DEFAULT '',
  github_url TEXT NOT NULL DEFAULT '',
  interstitial_every INT NOT NULL DEFAULT 10 CHECK (interstitial_every BETWEEN 1 AND 100),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS events (
  id BIGSERIAL PRIMARY KEY,
  app TEXT NOT NULL,
  type TEXT NOT NULL,
  device_id TEXT NOT NULL DEFAULT 'unknown',
  app_version TEXT NOT NULL DEFAULT '',
  os_version TEXT NOT NULL DEFAULT '',
  score INT, level INT, seconds INT,
  client_time TIMESTAMPTZ,
  server_time TIMESTAMPTZ NOT NULL DEFAULT now(),
  extra JSONB NOT NULL DEFAULT '{}'::jsonb
);
CREATE INDEX IF NOT EXISTS idx_events_app_time ON events(app, server_time DESC);
CREATE INDEX IF NOT EXISTS idx_events_app_device ON events(app, device_id);
CREATE TABLE IF NOT EXISTS notification_queue (
  id BIGSERIAL PRIMARY KEY,
  app TEXT NOT NULL DEFAULT 'all',
  title TEXT NOT NULL, body TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'queued',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS team_members (
  email TEXT PRIMARY KEY,
  role TEXT NOT NULL CHECK (role IN ('Owner','Manager','Developer','Designer','Tester','Marketing','Accountant')),
  apps TEXT[] NOT NULL DEFAULT '{}',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS website_posts (
  id BIGSERIAL PRIMARY KEY,
  game_package TEXT NOT NULL DEFAULT '',
  title TEXT NOT NULL, html TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'queued',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE games ADD COLUMN IF NOT EXISTS github_url TEXT NOT NULL DEFAULT '';
