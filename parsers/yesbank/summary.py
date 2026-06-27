"""
Yes Bank (Kiwi) Credit Card Statement Summary Extractor

Format observations:
  - Amount prefix : 'Rs.' with optional 'Dr' (owed) or 'Cr' (received) suffix
  - Date format   : DD/MM/YYYY
  - Statement period on one line: '15/05/2026 To 14/06/2026'
  - Labels and values on separate lines (label above, amount below)
  - Finance charges not shown separately — bundled with purchases under
    'Current Purchases / Cash Advance & Other Charges'
"""

import re
from datetime import datetime, date
from typing import Optional

from parsers.utils import open_pdf, extract_text
from models.statement_summary import StatementSummary


# -- Primitives --------------------------------------------------------------

def _parse_date(s: str) -> date:
    return datetime.strptime(s.strip(), '%d/%m/%Y').date()


def _parse_rs_amount(s: str) -> float:
    """
    Parse Yes Bank amount strings.
    Handles: 'Rs. 2,25,000.00', 'Rs. 3,495.36 Dr', '190.00'
    Strips: Rs. prefix, Dr/Cr suffix, commas, whitespace.
    """
    s = re.sub(r'(?i)\s*(Dr|Cr)\s*$', '', s.strip())
    s = re.sub(r'(?i)Rs\.\s*', '', s)
    return float(s.replace(',', '').strip())


# -- Field extractors --------------------------------------------------------

def _find_amount_after(text: str, label: str) -> Optional[float]:
    """Return the first Rs.-prefixed amount following a label."""
    m = re.compile(
        re.escape(label) + r'.*?(Rs\.\s*[\d,]+(?:\.\d+)?)',
        re.DOTALL | re.IGNORECASE
    ).search(text)
    return _parse_rs_amount(m.group(1)) if m else None


def _find_date(text: str, label: str) -> Optional[date]:
    """Return the first DD/MM/YYYY date following a label."""
    m = re.compile(
        re.escape(label) + r'\s*:?\s*(\d{2}/\d{2}/\d{4})',
        re.IGNORECASE
    ).search(text)
    return _parse_date(m.group(1)) if m else None


def _find_billing_period(text: str) -> tuple[Optional[date], Optional[date]]:
    """Parse 'Statement Period: DD/MM/YYYY To DD/MM/YYYY'."""
    m = re.search(
        r'Statement Period:\s*(\d{2}/\d{2}/\d{4})\s+To\s+(\d{2}/\d{2}/\d{4})',
        text, re.IGNORECASE
    )
    if not m:
        return None, None
    return _parse_date(m.group(1)), _parse_date(m.group(2))


def _find_reward_points(text: str) -> Optional[int]:
    """Extract 'Points Earned : N'."""
    m = re.search(r'Points Earned\s*:\s*(\d+)', text)
    return int(m.group(1)) if m else None


# -- Main entry point --------------------------------------------------------

def parse_summary(pdf_path: str, password: str | None = None) -> StatementSummary:
    """
    Extract statement-level summary from a Yes Bank (Kiwi) credit card PDF.

    Args:
        pdf_path : absolute path to the PDF
        password : PDF password, or None if unencrypted

    Returns:
        StatementSummary object.
    """
    doc  = open_pdf(pdf_path, password)
    text = extract_text(doc)

    billing_start, billing_end = _find_billing_period(text)

    return StatementSummary(
        bank                      = 'yesbank',
        account_type              = 'credit_card',
        billing_period_start      = billing_start,
        billing_period_end        = billing_end,
        statement_date            = _find_date(text, 'Statement Date'),
        payment_due_date          = _find_date(text, 'Payment Due Date'),
        total_amount_due          = _find_amount_after(text, 'Total Amount Due'),
        minimum_amount_due        = _find_amount_after(text, 'Minimum Amount Due'),
        credit_limit              = _find_amount_after(text, 'Credit Limit'),
        available_credit          = None,   # not shown
        previous_statement_dues   = _find_amount_after(text, 'Previous Balance'),
        payments_credits_received = _find_amount_after(text, 'Payment & Credits Received'),
        finance_charges           = None,   # bundled with purchases, not shown separately
        total_cashback            = None,
        reward_points             = _find_reward_points(text),
    )
