"""
cli.py — entry point for statement parsers

Usage:
    python cli.py --file hdfc_creditcard_20260501.pdf
    python cli.py --file hdfc_creditcard_20260501.pdf --password XXXX
    python cli.py --file hdfc_creditcard_20260501.pdf --out transactions.json
    python cli.py --file hdfc_creditcard_20260501.pdf --save
    python cli.py --file hdfc_creditcard_20260501.pdf --save --backend supabase
    python cli.py --file hdfc_creditcard_20260501.pdf --save --db /path/to/finance.db

Filename format : bank_accounttype_date.pdf
Backend options : sqlite (default) | supabase
Password lookup : CLI --password > passwords.py config
"""

import argparse
import json
from pathlib import Path
from parsers import get_parser, get_summary_parser

try:
    from passwords import PASSWORDS
except ImportError:
    PASSWORDS = {}


def get_metadata(file_path: str) -> tuple[str, str, str]:
    filename = Path(file_path).stem
    parts    = filename.split("_")
    if len(parts) != 3:
        raise ValueError(
            f"Invalid filename '{filename}'. Expected: bank_accounttype_date.ext"
        )
    bank, account_type, statement_date = parts
    return bank.lower(), account_type.lower(), statement_date


def _fmt_amount(v: float | None) -> str:
    return f"₹{v:,.2f}" if v is not None else "N/A"


def _print_summary(s) -> None:
    print("\n── Statement Summary " + "─" * 50)
    print(f"  Billing period   : {s.billing_period_start}  →  {s.billing_period_end}")
    print(f"  Statement date   : {s.statement_date}")
    print(f"  Payment due      : {s.payment_due_date}")
    print(f"  Total amount due : {_fmt_amount(s.total_amount_due)}   (MAD {_fmt_amount(s.minimum_amount_due)})")
    print(f"  Credit limit     : {_fmt_amount(s.credit_limit)}")
    print(f"  Prev. dues       : {_fmt_amount(s.previous_statement_dues)}")
    print(f"  Payments received: {_fmt_amount(s.payments_credits_received)}")
    print(f"  Finance charges  : {_fmt_amount(s.finance_charges)}")
    print(f"  Total cashback   : {_fmt_amount(s.total_cashback)}")
    print(f"  Reward points    : {s.reward_points if s.reward_points is not None else 0}")
    print("─" * 70)


def _save_sqlite(summary, transactions, source_file, db_path_arg):
    from db.store import init_db, already_imported, insert_statement, insert_transactions

    db_kwargs = {"db_path": db_path_arg} if db_path_arg else {}
    db_label  = db_path_arg or "finance.db"

    init_db(**db_kwargs)

    if already_imported(source_file, **db_kwargs):
        print(f"\n⚠  Already imported — skipped ({db_label})")
        return

    if summary is None:
        print("\n⚠  No summary parser for this bank/type — cannot save (statement record required)")
        return

    stmt_id = insert_statement(summary, source_file, **db_kwargs)
    if stmt_id is not None:
        n = insert_transactions(transactions, stmt_id, **db_kwargs)
        print(f"\n✓  Saved {n} transactions to {db_label} (statement id={stmt_id})")


def _save_supabase(summary, transactions, source_file):
    # Load .env before importing the store so env vars are available
    try:
        from dotenv import load_dotenv
        load_dotenv()
    except ImportError:
        pass  # python-dotenv optional; user may export vars manually

    from db.supabase_store import already_imported, insert_statement, insert_transactions

    if already_imported(source_file):
        print("\n⚠  Already imported — skipped (Supabase)")
        return

    if summary is None:
        print("\n⚠  No summary parser for this bank/type — cannot save (statement record required)")
        return

    stmt_id = insert_statement(summary, source_file)
    if stmt_id is not None:
        n = insert_transactions(transactions, stmt_id)
        print(f"\n✓  Saved {n} transactions to Supabase (statement id={stmt_id})")


def main():
    arg_parser = argparse.ArgumentParser(description="Parse bank statement files")
    arg_parser.add_argument("--file",     required=True,                             help="Path to statement file (.pdf or .xlsx)")
    arg_parser.add_argument("--password", required=False, default=None,              help="File password (overrides passwords.py)")
    arg_parser.add_argument("--out",      required=False, default=None,              help="Save output to JSON file")
    arg_parser.add_argument("--save",     action="store_true",                       help="Persist parsed data to the chosen backend")
    arg_parser.add_argument("--backend",  choices=["sqlite", "supabase"],
                                          default="sqlite",                           help="Storage backend: sqlite (default) or supabase")
    arg_parser.add_argument("--db",       required=False, default=None,              help="SQLite DB path (default: finance.db); ignored for supabase backend")
    args = arg_parser.parse_args()

    bank, account_type, _ = get_metadata(args.file)

    # CLI arg takes priority over stored password
    password = args.password or PASSWORDS.get((bank, account_type))

    # Summary (optional — not all bank/types have one yet)
    summary_parser = get_summary_parser(bank, account_type)
    summary        = summary_parser(args.file, password) if summary_parser else None
    if summary:
        _print_summary(summary)

    # Transactions
    transactions = get_parser(bank, account_type)(args.file, password)

    debits       = [t for t in transactions if t.type == "debit"]
    credits      = [t for t in transactions if t.type == "credit"]
    cashbacks    = [t for t in transactions if t.subtype == "cashback"]
    emi_eligible = [t for t in transactions if t.emi_eligible]

    print(f"\n── Transactions ({len(transactions)}) " + "─" * 44)
    print(f"  Purchases    : {len(debits):<4}  total {_fmt_amount(sum(t.amount for t in debits))}")
    print(f"  Credits      : {len(credits):<4}  total {_fmt_amount(sum(t.amount for t in credits))}")
    print(f"  Cashbacks    : {len(cashbacks)}")
    print(f"  EMI eligible : {len(emi_eligible)}\n")

    print(f"  {'DATE':<12} {'TIME':<6} {'TYPE':<4} {'SUBTYPE':<10} {'CHANNEL':<12} {'EMI':<4} {'AMT':>10}   DESCRIPTION")
    print("  " + "-" * 98)
    for t in transactions:
        print(
            f"  {str(t.date):<12} {str(t.time):<6} "
            f"{'CR' if t.type == 'credit' else 'DR':<4} "
            f"{t.subtype:<10} "
            f"{t.channel:<12} "
            f"{'Y' if t.emi_eligible else '-':<4} "
            f"{t.amount:>10,.2f}   {t.description[:35]}"
        )

    if args.out:
        output = {
            "summary":      summary.to_dict() if summary else None,
            "transactions": [t.to_dict() for t in transactions],
        }
        with open(args.out, "w") as f:
            json.dump(output, f, indent=2, default=str)
        print(f"\nJSON saved to {args.out}")

    if args.save:
        source_file = str(Path(args.file).resolve())
        if args.backend == "supabase":
            _save_supabase(summary, transactions, source_file)
        else:
            _save_sqlite(summary, transactions, source_file, args.db)


if __name__ == "__main__":
    main()
