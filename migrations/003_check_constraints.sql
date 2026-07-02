-- =============================================================================
-- Migration 003 — server-side CHECK constraints (defense in depth)  [OPTIONAL]
--
-- WHY THIS EXISTS
-- `transactions.type` already has CHECK (type IN ('debit','credit')), but
-- `account_type` is trusted from the writer on all three tables. The Python
-- models validate it (models/__post_init__) and the app only ever sends known
-- values — but the database itself should not depend on the client being correct.
-- These constraints make the DB reject a bad `account_type` regardless of how the
-- row arrives (CLI, app, manual SQL, a future integration).
--
-- SAFE TO RUN: uses NOT VALID, so existing rows are NOT scanned/blocked — the
-- constraint only applies to new inserts and updates. If you later want to enforce
-- it on existing data too, run the VALIDATE statements at the bottom (they will
-- error only if a pre-existing row violates the constraint, which it shouldn't).
--
-- Run AFTER 001 and 002. Run in: Supabase Dashboard → SQL Editor.
-- =============================================================================


-- transactions.account_type ------------------------------------------------
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'transactions_account_type_chk') THEN
        ALTER TABLE transactions
            ADD CONSTRAINT transactions_account_type_chk
            CHECK (account_type IN ('credit_card', 'savings', 'loan')) NOT VALID;
    END IF;
END $$;

-- statement_summaries.account_type -----------------------------------------
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'statement_summaries_account_type_chk') THEN
        ALTER TABLE statement_summaries
            ADD CONSTRAINT statement_summaries_account_type_chk
            CHECK (account_type IN ('credit_card', 'savings', 'loan')) NOT VALID;
    END IF;
END $$;

-- accounts.account_type ----------------------------------------------------
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'accounts_account_type_chk') THEN
        ALTER TABLE accounts
            ADD CONSTRAINT accounts_account_type_chk
            CHECK (account_type IN ('credit_card', 'savings', 'loan')) NOT VALID;
    END IF;
END $$;


-- ---------------------------------------------------------------------------
-- OPTIONAL: enforce on existing rows too (run only if the above has been live
-- for a while and you want full validation). Errors if a legacy row violates.
-- ---------------------------------------------------------------------------
-- ALTER TABLE transactions        VALIDATE CONSTRAINT transactions_account_type_chk;
-- ALTER TABLE statement_summaries VALIDATE CONSTRAINT statement_summaries_account_type_chk;
-- ALTER TABLE accounts            VALIDATE CONSTRAINT accounts_account_type_chk;
