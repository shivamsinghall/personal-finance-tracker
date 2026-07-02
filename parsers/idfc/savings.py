"""
IDFC Savings Account Statement Parser (Excel)

Excel structure:
  - Header block: CRN, account number, statement period, customer name, etc.
  - Transaction table header: Trxn Date | Value Date | Particular | Cheque No | Debit | Credit | Balance
  - Date format: DD-Mon-YYYY (e.g. '01-May-2026')

Strategy:
  - Extract statement period from the header block before the transaction table
  - Find the transaction header row (first cell contains 'date', row contains 'debit'/'credit')
  - Parse data rows after header
"""

import re
from datetime import date, time
from typing import Optional

from parsers.utils import (
    open_excel,
    parse_excel_date,
    excel_cell_amount,
    find_excel_header_row,
    detect_channel,
    detect_savings_subtype,
)
from models.transaction import Transaction
from models.statement_summary import StatementSummary


_PERIOD_RE = re.compile(
    r'(\d{1,2}[-/]\w+[-/]\d{4})\s+(?:to|–|-)\s+(\d{1,2}[-/]\w+[-/]\d{4})',
    re.IGNORECASE
)


def _extract_statement_period(ws, stop_row: int) -> tuple[Optional[date], Optional[date]]:
    """
    Scan the header block (rows 1 to stop_row-1, i.e. everything above the
    transaction table) for a statement period 'DD-Mon-YYYY to DD-Mon-YYYY'.

    `stop_row` is the transaction header row itself; the period always sits
    above it.
    """
    for row in ws.iter_rows(min_row=1, max_row=stop_row - 1, values_only=True):
        for cell_val in row:
            if cell_val is None:
                continue
            m = _PERIOD_RE.search(str(cell_val))
            if m:
                return parse_excel_date(m.group(1)), parse_excel_date(m.group(2))
    return None, None


def parse(excel_path: str, password: str | None = None) -> list[Transaction]:
    """
    Parse IDFC savings account Excel statement into Transaction objects.

    Args:
        excel_path : path to the .xlsx file
        password   : ignored (IDFC savings Excel is not password-protected)

    Returns:
        List of Transaction objects in statement order.
    """
    wb = open_excel(excel_path, password)
    ws = wb.active

    header_row = find_excel_header_row(ws)
    if header_row is None:
        raise ValueError(
            "Could not locate transaction header row in IDFC savings Excel. "
            "Expected a row starting with 'Trxn Date'/'Date' and containing 'Debit'/'Credit' columns."
        )

    transactions: list[Transaction] = []

    for row in ws.iter_rows(min_row=header_row + 1, values_only=True):
        txn_date   = parse_excel_date(row[0])
        # row[1]   = value date — not stored
        particular = str(row[2]).strip() if row[2] is not None else ''
        cheque_no  = str(row[3]).strip() if row[3] is not None else ''
        debit      = excel_cell_amount(row[4])
        credit     = excel_cell_amount(row[5])
        # row[6]   = balance — captured in parse_summary via _closing_balance

        if txn_date is None or (debit is None and credit is None):
            continue

        if debit is not None:
            amount, txn_type = debit, 'debit'
        else:
            amount, txn_type = credit, 'credit'

        description = particular
        if cheque_no and cheque_no.lower() not in ('', 'nan', 'none'):
            description = f"{particular} [{cheque_no}]".strip() if particular else cheque_no

        subtype, cb_pct = detect_savings_subtype(description, txn_type)
        channel         = detect_channel(description, account_type='savings')

        transactions.append(Transaction(
            date                = txn_date,
            time                = time(0, 0),
            description         = description,
            amount              = amount,
            type                = txn_type,
            bank                = 'idfc',
            account_type        = 'savings',
            subtype             = subtype,
            emi_eligible        = False,
            cashback_percentage = cb_pct,
            channel             = channel,
        ))

    wb.close()
    return transactions


def _closing_balance(excel_path: str, password: str | None = None) -> float | None:
    """Return the balance from the last transaction row (closing balance)."""
    wb = open_excel(excel_path, password)
    ws = wb.active
    header_row = find_excel_header_row(ws)
    if header_row is None:
        wb.close()
        return None
    last_balance = None
    for row in ws.iter_rows(min_row=header_row + 1, values_only=True):
        b = excel_cell_amount(row[6])
        if b is not None:
            last_balance = b
    wb.close()
    return last_balance


def parse_summary(excel_path: str, password: str | None = None) -> StatementSummary:
    """
    Build a StatementSummary for IDFC savings.

    Statement period is extracted from the header block. Falls back to
    min/max transaction dates if not found. Closing balance is taken from
    the last transaction row's Balance column.
    """
    wb = open_excel(excel_path, password)
    ws = wb.active

    header_row = find_excel_header_row(ws)
    stop_row = header_row if header_row else 21
    billing_start, billing_end = _extract_statement_period(ws, stop_row)
    wb.close()

    if not billing_start or not billing_end:
        transactions  = parse(excel_path, password)
        dates         = [t.date for t in transactions]
        billing_start = min(dates) if dates else None
        billing_end   = max(dates) if dates else None

    closing_balance = _closing_balance(excel_path, password)

    return StatementSummary(
        bank                      = 'idfc',
        account_type              = 'savings',
        billing_period_start      = billing_start,
        billing_period_end        = billing_end,
        statement_date            = billing_end,
        payment_due_date          = None,
        total_amount_due          = None,
        minimum_amount_due        = None,
        credit_limit              = None,
        available_credit          = None,
        previous_statement_dues   = None,
        payments_credits_received = None,
        finance_charges           = None,
        total_cashback            = None,
        reward_points             = None,
        closing_balance           = closing_balance,
    )
