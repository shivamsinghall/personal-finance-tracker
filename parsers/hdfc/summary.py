"""
HDFC Credit Card Statement Summary Extractor

Extracts statement-level metadata from the raw PDF text:
    billing period, statement date, due date,
    TAD, MAD, credit limit, available credit,
    previous dues, payments received, finance charges, total cashback.

The HDFC statement groups several labels before their values, e.g.:
    PREVIOUS STATEMENT DUES
    PAYMENTS/CREDITS RECEIVED
    PURCHASES/DEBIT (Current Billing Cycle)
    FINANCE CHARGES
    C12,500.94
    C15,673.44
    C4,827.44
    C0.00

Helper functions handle each of these patterns separately.
"""

import re
from datetime import datetime, date
from typing import Optional

from parsers.utils import open_pdf, extract_text, parse_amount
from models.statement_summary import StatementSummary


def _date(s: str) -> date:
    """Parse '21 Jun, 2026' -> date."""
    return datetime.strptime(s.strip(), '%d %b, %Y').date()


def _find_amount_after(text: str, label: str) -> Optional[float]:
    """Return the first C-prefixed amount that follows a given label."""
    m = re.compile(
        re.escape(label) + r'.*?C\s*([\d,]+(?:\.\d+)?)',
        re.DOTALL | re.IGNORECASE
    ).search(text)
    return parse_amount(m.group(1)) if m else None


def _find_date_after(text: str, label: str) -> Optional[date]:
    """Return the first date string that follows a given label."""
    m = re.compile(
        re.escape(label) + r'\s*(\d{1,2}\s+\w{3},\s+\d{4})',
        re.IGNORECASE
    ).search(text)
    return _date(m.group(1)) if m else None


def _find_billing_period(text: str) -> tuple[Optional[date], Optional[date]]:
    """Parse 'DD Mon, YYYY - DD Mon, YYYY' -> (start, end)."""
    m = re.search(
        r'(\d{1,2}\s+\w{3},\s+\d{4})\s*-\s*(\d{1,2}\s+\w{3},\s+\d{4})',
        text
    )
    if not m:
        return None, None
    return _date(m.group(1)), _date(m.group(2))


def _find_grouped_amounts(text: str, anchor: str, count: int) -> list[Optional[float]]:
    """
    Some sections list N labels then N values in order, e.g.:
        PREVIOUS STATEMENT DUES
        PAYMENTS/CREDITS RECEIVED
        ...
        C12,500.94
        C15,673.44
        ...
    Find the anchor label then collect the next `count` C-prefixed amounts.
    """
    idx = text.find(anchor)
    if idx == -1:
        return [None] * count

    amounts = re.findall(r'C\s*([\d,]+(?:\.\d+)?)', text[idx:])
    return [
        parse_amount(amounts[i]) if i < len(amounts) else None
        for i in range(count)
    ]


def _find_total_cashback(text: str) -> Optional[float]:
    """Extract total from the Cash Back Summary table."""
    m = re.search(
        r'Cash Back Summary.*?Total\s+C\s*([\d,]+(?:\.\d+)?)',
        text,
        re.DOTALL | re.IGNORECASE
    )
    return parse_amount(m.group(1)) if m else None


def parse_summary(pdf_path: str, password: str | None = None) -> StatementSummary:
    """
    Extract statement-level summary from an HDFC credit card PDF.

    Args:
        pdf_path : absolute path to the PDF
        password : PDF password, or None if unencrypted

    Returns:
        StatementSummary object.
    """
    doc  = open_pdf(pdf_path, password)
    text = extract_text(doc)

    billing_start, billing_end = _find_billing_period(text)

    # The block lists TOTAL CREDIT LIMIT then AVAILABLE CREDIT LIMIT, in order.
    credit_limit, available_credit = _find_grouped_amounts(text, 'TOTAL CREDIT LIMIT', 2)
    previous_dues, payments_received, _, finance_charges = _find_grouped_amounts(
        text, 'PREVIOUS STATEMENT DUES', 4
    )

    return StatementSummary(
        bank                      = 'hdfc',
        account_type              = 'credit_card',
        billing_period_start      = billing_start,
        billing_period_end        = billing_end,
        statement_date            = _find_date_after(text, 'Statement Date') or billing_end,
        payment_due_date          = _find_date_after(text, 'DUE DATE'),
        total_amount_due          = _find_amount_after(text, 'TOTAL AMOUNT DUE'),
        minimum_amount_due        = _find_amount_after(text, 'MINIMUM DUE'),
        credit_limit              = credit_limit,
        available_credit          = available_credit,
        previous_statement_dues   = previous_dues,
        payments_credits_received = payments_received,
        finance_charges           = finance_charges,
        total_cashback            = _find_total_cashback(text),
    )
