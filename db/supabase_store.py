"""
db/supabase_store.py — Supabase persistence layer

Mirrors the interface of db/store.py so cli.py can swap backends cleanly.

Requires these env vars (put them in a .env file, loaded via python-dotenv):
    SUPABASE_URL         — project URL from Settings > API
    SUPABASE_SERVICE_KEY — service role key (bypasses RLS; keep secret)
    SUPABASE_USER_ID     — UUID of the account to import data for

The CLI uses the service_role key so it can write data server-side without
going through the auth flow. RLS still protects all Flutter/client reads.
"""

import os
from functools import lru_cache
from typing import Optional

from supabase import create_client, Client

from db._common import to_iso
from models.transaction import Transaction
from models.statement_summary import StatementSummary


@lru_cache(maxsize=1)
def _client() -> Client:
    """
    Build (and cache) a Supabase client using the service role key.

    Cached so a single import run reuses one client instead of rebuilding
    it on every call. The service_role key bypasses RLS — it must only ever
    be used here, server-side, never shipped to the Flutter app.
    """
    url = os.environ.get("SUPABASE_URL")
    key = os.environ.get("SUPABASE_SERVICE_KEY")
    if not url or not key:
        raise EnvironmentError(
            "SUPABASE_URL and SUPABASE_SERVICE_KEY must be set in your .env file."
        )
    return create_client(url, key)


def _user_id() -> str:
    uid = os.environ.get("SUPABASE_USER_ID")
    if not uid:
        raise EnvironmentError(
            "SUPABASE_USER_ID must be set in your .env file. "
            "Find it in Supabase Dashboard → Authentication → Users."
        )
    return uid


def already_imported(source_file: str) -> bool:
    """
    Return True if this source_file is already imported for THIS user.

    Scoped to user_id to match the per-user uniqueness in migration 002
    (UNIQUE(user_id, source_file)). The service_role key bypasses RLS, so
    without this filter the check would span every user's rows.
    """
    result = (
        _client()
        .table("statement_summaries")
        .select("id")
        .eq("user_id", _user_id())
        .eq("source_file", source_file)
        .execute()
    )
    return len(result.data) > 0


def _upsert_account(client: Client, summary: StatementSummary, user_id: str) -> Optional[str]:
    """
    Upsert a row in the accounts table for this bank/account_type.

    On first import: creates the account record.
    On subsequent imports: updates credit_limit and last_statement_date in place.
    Conflict key: (user_id, bank, account_type) — unique index in Supabase.

    Returns:
        The account UUID (new or existing).
    """
    data: dict = {
        "user_id":             user_id,
        "bank":                summary.bank,
        "account_type":        summary.account_type,
        "last_statement_date": to_iso(summary.billing_period_end),
    }

    if summary.account_type == "credit_card":
        if summary.credit_limit is not None:
            data["credit_limit"] = summary.credit_limit
        # Extract day-of-month from due date (e.g. 2026-05-15 → 15)
        if summary.payment_due_date is not None:
            data["due_date_day"] = summary.payment_due_date.day

    result = (
        client.table("accounts")
        .upsert(data, on_conflict="user_id,bank,account_type")
        .execute()
    )
    return result.data[0]["id"] if result.data else None


def insert_statement(
    summary: StatementSummary,
    source_file: str,
) -> Optional[str]:
    """
    Upsert the account record, then insert a statement summary row.

    Returns:
        The new statement UUID if inserted, None if source_file already exists.
    """
    user_id = _user_id()
    client  = _client()

    # 1. Ensure the account exists (creates or refreshes it)
    account_id = _upsert_account(client, summary, user_id)

    data = {
        "user_id":                   user_id,
        "bank":                      summary.bank,
        "account_type":              summary.account_type,
        "billing_period_start":      to_iso(summary.billing_period_start),
        "billing_period_end":        to_iso(summary.billing_period_end),
        "statement_date":            to_iso(summary.statement_date),
        "payment_due_date":          to_iso(summary.payment_due_date),
        "total_amount_due":          summary.total_amount_due,
        "minimum_amount_due":        summary.minimum_amount_due,
        "credit_limit":              summary.credit_limit,
        "available_credit":          summary.available_credit,
        "previous_statement_dues":   summary.previous_statement_dues,
        "payments_credits_received": summary.payments_credits_received,
        "finance_charges":           summary.finance_charges,
        "total_cashback":            summary.total_cashback,
        "reward_points":             summary.reward_points,
        "closing_balance":           summary.closing_balance,
        "source_file":               source_file,
        "account_id":                account_id,  # 2. Link statement → account
    }

    try:
        result = client.table("statement_summaries").insert(data).execute()
        return result.data[0]["id"] if result.data else None
    except Exception as e:
        # Backstop for a race: already_imported() is checked first in cli.py,
        # but if a duplicate slips through, the UNIQUE(user_id, source_file)
        # constraint (migration 002) rejects it. Treat that as "already
        # imported" (return None); re-raise anything else.
        if "duplicate" in str(e).lower() or "unique" in str(e).lower():
            return None
        raise


def insert_transactions(
    transactions: list[Transaction],
    statement_id: Optional[str],
) -> int:
    """
    Bulk-insert transactions into Supabase.

    Returns:
        Number of rows inserted.
    """
    if not transactions:
        return 0

    user_id = _user_id()

    rows = [
        {
            "user_id":      user_id,
            "statement_id": statement_id,
            "date":         str(t.date),
            "time":         str(t.time) if t.time else None,
            "description":  t.description,
            "amount":       t.amount,
            "type":         t.type,
            "bank":         t.bank,
            "account_type": t.account_type,
            "subtype":      t.subtype,
            "channel":      t.channel,
            "emi_eligible": t.emi_eligible,
            "cashback_pct": t.cashback_percentage,
            "category":     t.category,
        }
        for t in transactions
    ]

    # Supabase REST has a default batch limit; split into chunks of 500
    # to stay safe regardless of statement size.
    CHUNK = 500
    total = 0
    client = _client()
    for i in range(0, len(rows), CHUNK):
        result = client.table("transactions").insert(rows[i : i + CHUNK]).execute()
        total += len(result.data)

    return total
