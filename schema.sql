-- =============================================================================
-- Personal Finance Tracker — Supabase Schema
-- Run this in: Supabase Dashboard → SQL Editor → New Query → Run
-- =============================================================================


-- ---------------------------------------------------------------------------
-- Statement Summaries
-- One row per imported bank statement file.
-- source_file is UNIQUE — prevents re-importing the same file.
-- ---------------------------------------------------------------------------
CREATE TABLE statement_summaries (
    id                        UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id                   UUID        NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,

    bank                      TEXT        NOT NULL,
    account_type              TEXT        NOT NULL,   -- 'credit_card' | 'savings'

    billing_period_start      DATE,
    billing_period_end        DATE,
    statement_date            DATE,
    payment_due_date          DATE,

    -- Credit card fields
    total_amount_due          NUMERIC(12, 2),
    minimum_amount_due        NUMERIC(12, 2),
    credit_limit              NUMERIC(12, 2),
    available_credit          NUMERIC(12, 2),
    previous_statement_dues   NUMERIC(12, 2),
    payments_credits_received NUMERIC(12, 2),
    finance_charges           NUMERIC(12, 2),
    total_cashback            NUMERIC(12, 2),
    reward_points             INTEGER,

    -- Savings account fields
    opening_balance           NUMERIC(12, 2),
    closing_balance           NUMERIC(12, 2),
    total_debits              NUMERIC(12, 2),
    total_credits             NUMERIC(12, 2),

    source_file               TEXT        UNIQUE,
    imported_at               TIMESTAMPTZ DEFAULT now()
);


-- ---------------------------------------------------------------------------
-- Transactions
-- One row per transaction, linked to its source statement summary.
-- ---------------------------------------------------------------------------
CREATE TABLE transactions (
    id                   UUID           PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id              UUID           NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    statement_id         UUID           REFERENCES statement_summaries(id) ON DELETE SET NULL,

    date                 DATE           NOT NULL,
    time                 TIME,
    description          TEXT           NOT NULL,
    amount               NUMERIC(12, 2) NOT NULL,
    type                 TEXT           NOT NULL CHECK (type IN ('debit', 'credit')),

    bank                 TEXT           NOT NULL,
    account_type         TEXT           NOT NULL,
    subtype              TEXT           NOT NULL,
    channel              TEXT           NOT NULL,
    emi_eligible         BOOLEAN        NOT NULL DEFAULT FALSE,
    cashback_pct         NUMERIC(5, 2),
    category             TEXT,                      -- e.g. 'food', 'travel', 'shopping'; NULL until assigned

    imported_at          TIMESTAMPTZ    DEFAULT now()
);


-- ---------------------------------------------------------------------------
-- Indexes
-- user_id + date covers the most common query pattern.
-- ---------------------------------------------------------------------------
CREATE INDEX idx_transactions_user_date ON transactions (user_id, date DESC);
CREATE INDEX idx_transactions_user_bank ON transactions (user_id, bank);
CREATE INDEX idx_statements_user        ON statement_summaries (user_id);


-- ---------------------------------------------------------------------------
-- Row Level Security
-- Authenticated users can only read/write their own rows.
-- The Python CLI uses the service_role key, which bypasses RLS entirely.
-- ---------------------------------------------------------------------------
ALTER TABLE transactions        ENABLE ROW LEVEL SECURITY;
ALTER TABLE statement_summaries ENABLE ROW LEVEL SECURITY;

CREATE POLICY "users_own_transactions"
ON transactions FOR ALL
USING      (auth.uid() = user_id)
WITH CHECK (auth.uid() = user_id);

CREATE POLICY "users_own_statements"
ON statement_summaries FOR ALL
USING      (auth.uid() = user_id)
WITH CHECK (auth.uid() = user_id);
