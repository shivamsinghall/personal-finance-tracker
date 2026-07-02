"""
SBI Savings Account Statement Parser (Excel)

Excel structure:
  - Header metadata block: name, address, date of statement, balances, etc.
  - Transaction table header: Date | Details | Ref/Cheque No. | Debit | Credit | Balance
  - Date format: DD/MM/YYYY

Strategy:
  - Scan rows to find the transaction header row (first cell == 'Date', row contains
    'Debit' and 'Credit' columns)
  - Parse data rows after header
  - Continuation rows (empty date + empty amounts) are merged into the previous
    transaction's description
"""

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


def parse(excel_path: str, password: str | None = None) -> list[Transaction]:
    """
    Parse SBI savings account Excel statement into Transaction objects.

    Args:
        excel_path : path to the .xlsx file
        password   : decryption password (SBI savings Excel is password-protected)

    Returns:
        List of Transaction objects in statement order.
    """
    wb = open_excel(excel_path, password)
    ws = wb.active

    header_row = find_excel_header_row(ws)
    if header_row is None:
        raise ValueError(
            "Could not locate transaction header row in SBI savings Excel. "
            "Expected a row starting with 'Date' and containing 'Debit'/'Credit' columns."
        )

    transactions: list[Transaction] = []
    pending: Optional[Transaction]  = None

    for row in ws.iter_rows(min_row=header_row + 1, values_only=True):
        txn_date = parse_excel_date(row[0])
        details  = str(row[1]).strip() if row[1] is not None else ''
        ref      = str(row[2]).strip() if row[2] is not None else ''
        debit    = excel_cell_amount(row[3])
        credit   = excel_cell_amount(row[4])

        # Continuation row: no date and no amounts → append to pending description
        if txn_date is None and debit is None and credit is None:
            if pending and details:
                pending.description = (pending.description + ' ' + details).strip()
            continue

        # Flush pending transaction before starting a new one
        if pending:
            transactions.append(pending)
            pending = None

        if txn_date is None or (debit is None and credit is None):
            continue

        if debit is not None:
            amount, txn_type = debit, 'debit'
        else:
            amount, txn_type = credit, 'credit'

        # Combine details + ref number into description
        description = details
        if ref and ref.lower() not in ('', 'nan', 'none'):
            description = f"{details} [{ref}]".strip() if details else ref

        subtype, cb_pct = detect_savings_subtype(description, txn_type)
        channel         = detect_channel(description, account_type='savings')

        pending = Transaction(
            date                = txn_date,
            time                = time(0, 0),
            description         = description,
            amount              = amount,
            type                = txn_type,
            bank                = 'sbi',
            account_type        = 'savings',
            subtype             = subtype,
            emi_eligible        = False,
            cashback_percentage = cb_pct,
            channel             = channel,
        )

    if pending:
        transactions.append(pending)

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
        b = excel_cell_amount(row[5])
        if b is not None:
            last_balance = b
    wb.close()
    return last_balance


def parse_summary(excel_path: str, password: str | None = None) -> StatementSummary:
    """
    Build a minimal StatementSummary for SBI savings.

    SBI's Excel has no explicit statement period — billing period is derived
    from the min/max transaction dates. Closing balance is taken from the
    last transaction row's Balance column.
    """
    transactions    = parse(excel_path, password)
    dates           = [t.date for t in transactions]
    closing_balance = _closing_balance(excel_path, password)

    return StatementSummary(
        bank                      = 'sbi',
        account_type              = 'savings',
        billing_period_start      = min(dates) if dates else None,
        billing_period_end        = max(dates) if dates else None,
        statement_date            = max(dates) if dates else None,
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
