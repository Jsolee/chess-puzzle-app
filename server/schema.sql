-- One row per install that asked for a code or used one. Nothing else is kept: no names, no addresses, no IPs.
CREATE TABLE IF NOT EXISTS players (install TEXT PRIMARY KEY, code TEXT NOT NULL UNIQUE, invited_by TEXT, created INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS invited ON players (invited_by);
