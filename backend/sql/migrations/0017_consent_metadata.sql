-- Migration 0017: consent audit metadata (ip, user_agent).
-- Adds capture-context columns to user_consents; existing rows keep NULL.
-- accepted_at (client) + received_at (server, source of truth) already exist
-- from 0016; UNIQUE (user_id, document) already makes re-accept idempotent.

ALTER TABLE user_consents
  ADD COLUMN IF NOT EXISTS ip text,
  ADD COLUMN IF NOT EXISTS user_agent text;