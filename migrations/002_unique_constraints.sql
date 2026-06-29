-- =============================================================================
-- Migration 002 — unique constraints required by the import pipeline
--
-- WHY THIS EXISTS
-- db/supabase_store.py calls:
--     .upsert(data, on_conflict="user_id,bank,account_type")
-- Postgres rejects an ON CONFLICT target unless a UNIQUE (or exclusion)
-- constraint covers exactly those columns. Migration 001 created the `accounts`
-- table WITHOUT that constraint, so every Supabase import currently fails at the
-- _upsert_account() step with:
--     "there is no unique or exclusion constraint matching the ON CONFLICT
--      specification".
-- This migration adds the constraint and makes the upsert work as intended:
-- one account row per (user, bank, account_type).
--
-- It also scopes statement de-duplication per user (see section 2).
--
-- Run in: Supabase Dashboard → SQL Editor → New Query → Run
-- Safe to re-run (guards every statement).
-- =============================================================================


-- ---------------------------------------------------------------------------
-- 1. accounts — one account per (user, bank, account_type)
--    This is the ON CONFLICT target used by _upsert_account().
-- ---------------------------------------------------------------------------
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'accounts_user_bank_type_key'
    ) THEN
        ALTER TABLE accounts
            ADD CONSTRAINT accounts_user_bank_type_key
            UNIQUE (user_id, bank, account_type);
    END IF;
END $$;


-- ---------------------------------------------------------------------------
-- 2. statement_summaries — de-dup per user, not globally
--
--    schema.sql declares `source_file TEXT UNIQUE`, which is GLOBAL: if two
--    users ever imported a file resolving to the same absolute path, the
--    second import would be silently rejected as a duplicate of the first
--    user's row. De-duplication should be per user.
--
--    We drop the global unique constraint and replace it with a composite one.
--    NOTE: Postgres auto-names a column-level UNIQUE as
--    "<table>_<column>_key" → "statement_summaries_source_file_key".
-- ---------------------------------------------------------------------------
ALTER TABLE statement_summaries
    DROP CONSTRAINT IF EXISTS statement_summaries_source_file_key;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'statement_summaries_user_source_key'
    ) THEN
        ALTER TABLE statement_summaries
            ADD CONSTRAINT statement_summaries_user_source_key
            UNIQUE (user_id, source_file);
    END IF;
END $$;
