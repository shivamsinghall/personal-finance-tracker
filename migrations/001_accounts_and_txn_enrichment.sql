-- =============================================================================
-- Migration 001 — accounts table + transactions enrichment columns
-- Fixes the blank home screen: home_screen.dart queries the `accounts` table
-- and a `transactions.merchant` column that did not exist in the DB yet.
--
-- Run in: Supabase Dashboard → SQL Editor → New Query → Run
-- Safe to re-run (uses IF NOT EXISTS / DROP POLICY IF EXISTS).
-- =============================================================================


-- ---------------------------------------------------------------------------
-- 1. accounts  — one row per card / savings / loan account
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS accounts (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id             UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,

    bank                TEXT NOT NULL,            -- 'hdfc' | 'sbi' | 'idfc'
    account_type        TEXT NOT NULL,            -- 'credit_card' | 'savings' | 'loan'
    nickname            TEXT,                     -- e.g. "HDFC Daily Card"
    last_four           TEXT,                     -- last 4 digits only, never full number

    -- Credit card fields
    credit_limit        NUMERIC(12, 2),
    due_date_day        INTEGER,                  -- day of month, e.g. 15

    -- Savings fields
    current_balance     NUMERIC(12, 2),

    -- Loan fields
    emi_amount          NUMERIC(12, 2),
    emi_date_day        INTEGER,
    loan_outstanding    NUMERIC(12, 2),

    -- Meta
    last_statement_date DATE,
    is_active           BOOLEAN NOT NULL DEFAULT TRUE,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_accounts_user ON accounts (user_id);


-- ---------------------------------------------------------------------------
-- 2. transactions — add enrichment columns referenced by the app
--    `merchant` is the one the home screen selects; the rest are on the roadmap.
-- ---------------------------------------------------------------------------
ALTER TABLE transactions ADD COLUMN IF NOT EXISTS merchant      TEXT;
ALTER TABLE transactions ADD COLUMN IF NOT EXISTS is_reversed   BOOLEAN DEFAULT FALSE;
ALTER TABLE transactions ADD COLUMN IF NOT EXISTS reversal_of   UUID REFERENCES transactions(id);
ALTER TABLE transactions ADD COLUMN IF NOT EXISTS reward_points INTEGER;
ALTER TABLE transactions ADD COLUMN IF NOT EXISTS notes         TEXT;
ALTER TABLE transactions ADD COLUMN IF NOT EXISTS tags          TEXT[];


-- ---------------------------------------------------------------------------
-- 3. statement_summaries — link to an account (planned; optional but harmless)
-- ---------------------------------------------------------------------------
ALTER TABLE statement_summaries
    ADD COLUMN IF NOT EXISTS account_id UUID REFERENCES accounts(id);


-- ---------------------------------------------------------------------------
-- 4. Row Level Security for accounts — same pattern as the other tables
-- ---------------------------------------------------------------------------
ALTER TABLE accounts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "users_own_accounts" ON accounts;
CREATE POLICY "users_own_accounts"
ON accounts FOR ALL
USING      (auth.uid() = user_id)
WITH CHECK (auth.uid() = user_id);
