"""
query.py — CLI for querying the finance database

Commands:
    python query.py statements
    python query.py monthly <year> <month> [--bank BANK]
    python query.py channels [--from DATE] [--to DATE]
    python query.py banks [--from DATE] [--to DATE]
    python query.py recent [--limit N] [--bank BANK]

DATE format: YYYY-MM-DD
"""

import argparse
from db.queries import (
    imported_statements,
    monthly_spend,
    spend_by_channel,
    spend_by_bank,
    recent_transactions,
)


# -- Formatting helpers ------------------------------------------------------

def _amt(v) -> str:
    return f"₹{v:>12,.2f}" if v is not None else f"{'N/A':>13}"

def _pct(part, total) -> str:
    return f"({100 * part / total:4.1f}%)" if total else ""

def _rule(n=70):
    print("─" * n)

def _month_name(m: int) -> str:
    return ['Jan','Feb','Mar','Apr','May','Jun',
            'Jul','Aug','Sep','Oct','Nov','Dec'][m - 1]


# -- Command handlers --------------------------------------------------------

def cmd_statements(args):
    rows = imported_statements()
    if not rows:
        print("No statements imported yet.")
        return

    print(f"\n── Imported Statements ({len(rows)}) " + "─" * 38)
    print(f"  {'BANK':<10} {'TYPE':<12} {'PERIOD':<25} {'TAD':>13}   IMPORTED")
    _rule(80)
    for r in rows:
        period = f"{r['billing_period_start']} → {r['billing_period_end']}"
        tad    = f"₹{r['total_amount_due']:,.2f}" if r['total_amount_due'] else "N/A"
        print(f"  {r['bank']:<10} {r['account_type']:<12} {period:<25} {tad:>13}   {r['imported_at'][:10]}")
    _rule(80)


def cmd_monthly(args):
    rows = monthly_spend(args.year, args.month, bank=args.bank)
    if not rows:
        print(f"No transactions found for {_month_name(args.month)} {args.year}.")
        return

    title = f"── Monthly Spend: {_month_name(args.month)} {args.year}"
    if args.bank:
        title += f" ({args.bank.upper()})"
    print(f"\n{title} " + "─" * max(0, 60 - len(title)))

    total_debit  = sum(r['total'] for r in rows if r['type'] == 'debit')
    total_credit = sum(r['total'] for r in rows if r['type'] == 'credit')

    print(f"  {'BANK':<10} {'TYPE':<12} {'FLOW':<7} {'TXN':>5}   {'TOTAL':>13}")
    _rule(60)
    for r in rows:
        flow = 'CR' if r['type'] == 'credit' else 'DR'
        print(f"  {r['bank']:<10} {r['account_type']:<12} {flow:<7} {r['txn_count']:>5}   {_amt(r['total'])}")
    _rule(60)
    print(f"  {'Total debits':<30} {_amt(total_debit)}")
    print(f"  {'Total credits':<30} {_amt(total_credit)}")
    print(f"  {'Net spend':<30} {_amt(total_debit - total_credit)}")


def cmd_channels(args):
    rows = spend_by_channel(start_date=args.start, end_date=args.end)
    if not rows:
        print("No transactions found.")
        return

    title = "── Spend by Channel"
    if args.start or args.end:
        title += f" ({args.start or '...'} → {args.end or '...'})"
    print(f"\n{title} " + "─" * max(0, 60 - len(title)))

    grand_total = sum(r['total'] for r in rows)
    print(f"  {'CHANNEL':<14} {'TXN':>5}   {'TOTAL':>13}   SHARE")
    _rule(55)
    for r in rows:
        print(f"  {r['channel']:<14} {r['txn_count']:>5}   {_amt(r['total'])}   {_pct(r['total'], grand_total)}")
    _rule(55)
    print(f"  {'TOTAL':<14} {sum(r['txn_count'] for r in rows):>5}   {_amt(grand_total)}")


def cmd_banks(args):
    rows = spend_by_bank(start_date=args.start, end_date=args.end)
    if not rows:
        print("No transactions found.")
        return

    title = "── Spend by Bank"
    if args.start or args.end:
        title += f" ({args.start or '...'} → {args.end or '...'})"
    print(f"\n{title} " + "─" * max(0, 60 - len(title)))

    grand_total = sum(r['total'] for r in rows)
    print(f"  {'BANK':<10} {'TYPE':<12} {'TXN':>5}   {'TOTAL':>13}   SHARE")
    _rule(60)
    for r in rows:
        print(f"  {r['bank']:<10} {r['account_type']:<12} {r['txn_count']:>5}   {_amt(r['total'])}   {_pct(r['total'], grand_total)}")
    _rule(60)
    print(f"  {'TOTAL':<23} {sum(r['txn_count'] for r in rows):>5}   {_amt(grand_total)}")


def cmd_recent(args):
    rows = recent_transactions(limit=args.limit, bank=args.bank)
    if not rows:
        print("No transactions found.")
        return

    title = f"── Recent Transactions ({len(rows)})"
    if args.bank:
        title += f" — {args.bank.upper()}"
    print(f"\n{title} " + "─" * max(0, 70 - len(title)))
    print(f"  {'DATE':<12} {'BANK':<10} {'T':<2} {'SUBTYPE':<10} {'CHANNEL':<13} {'AMOUNT':>13}   DESCRIPTION")
    _rule(90)
    for r in rows:
        flow = 'CR' if r['type'] == 'credit' else 'DR'
        print(
            f"  {r['date']:<12} {r['bank']:<10} {flow:<2} "
            f"{r['subtype']:<10} {r['channel']:<13} "
            f"{_amt(r['amount'])}   {r['description'][:40]}"
        )


# -- Argument parsing --------------------------------------------------------

def main():
    parser = argparse.ArgumentParser(
        description="Query the personal finance database",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""
commands:
  statements              list all imported statements
  monthly <year> <month>  spend summary for a given month
  channels                debit spend grouped by payment channel
  banks                   debit spend grouped by bank
  recent                  most recent transactions
        """
    )
    sub = parser.add_subparsers(dest='command', metavar='command')
    sub.required = True

    # statements
    sub.add_parser('statements', help='list all imported statements')

    # monthly
    m = sub.add_parser('monthly', help='spend for a given month')
    m.add_argument('year',  type=int, help='e.g. 2026')
    m.add_argument('month', type=int, help='1-12')
    m.add_argument('--bank', default=None, help='filter by bank (e.g. hdfc)')

    # channels
    c = sub.add_parser('channels', help='debit spend by payment channel')
    c.add_argument('--from', dest='start', default=None, metavar='DATE', help='YYYY-MM-DD')
    c.add_argument('--to',   dest='end',   default=None, metavar='DATE', help='YYYY-MM-DD')

    # banks
    b = sub.add_parser('banks', help='debit spend by bank')
    b.add_argument('--from', dest='start', default=None, metavar='DATE', help='YYYY-MM-DD')
    b.add_argument('--to',   dest='end',   default=None, metavar='DATE', help='YYYY-MM-DD')

    # recent
    r = sub.add_parser('recent', help='most recent transactions')
    r.add_argument('--limit', type=int, default=20, help='number of transactions (default 20)')
    r.add_argument('--bank',  default=None, help='filter by bank (e.g. sbi)')

    args = parser.parse_args()

    dispatch = {
        'statements': cmd_statements,
        'monthly':    cmd_monthly,
        'channels':   cmd_channels,
        'banks':      cmd_banks,
        'recent':     cmd_recent,
    }
    dispatch[args.command](args)


if __name__ == '__main__':
    main()
