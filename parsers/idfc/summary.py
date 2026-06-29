"""
IDFC Credit Card Statement Summary Extractor

Page layout notes:
  - Two-column: labels (left) then values (right) in extracted text
  - Date format  : DD/Mon/YYYY  e.g. '25/May/2026', '09/Jul/2026'
  - Amount prefix: 'r' (rupee symbol extracted as 'r')
  - DR suffix    : indicates a debit/owed balance e.g. 'r4,758.00 DR'
  - No explicit statement date — falls back to billing period end
  - No explicit available credit in summary — set to None

All dates in the statement share the same DD/Mon/YYYY format:
  dates[0] = billing_start, dates[1] = billing_end, dates[2] = payment_due_date
"""

import re
from datetime import datetime, date
from typing import Optional

from parsers.utils import open_pdf, extract_text
from models.statement_summary import StatementSummary


# -- Primitives --------------------------------------------------------------

def _parse_date(s: str) -> date:
    """Parse '25/May/2026' -> date."""
    return datetime.strptime(s.strip(), '%d/%b/%Y').date()


def _parse_amount(s: str) -> float:
    """
    Parse IDFC amount strings.
    Handles: 'r4,518.00', 'r4,758.00 DR', 'r2,50,000'
    Strips: r prefix, DR/CR suffix, commas, whitespace.
    """
    s = re.sub(r'(?i)\b(DR|CR)\b', '', s)
    return float(re.sub(r'[r,\s]', '', s, flags=re.IGNORECASE))


# -- Field extractors --------------------------------------------------------

_DATE_RE   = re.compile(r'\d{1,2}/\w{3}/\d{4}')
_AMOUNT_RE = re.compile(r'r\s*[\d,]+(?:\.\d+)?', re.IGNORECASE)


def _find_all_dates(text: str) -> list[date]:
    """Extract all DD/Mon/YYYY dates in document order."""
    dates = []
    for m in _DATE_RE.finditer(text):
        try:
            dates.append(_parse_date(m.group()))
        except ValueError:
            pass
    return dates


def _find_amount_after(text: str, label: str) -> Optional[float]:
    """Return the first r-prefixed amount following a label."""
    m = re.compile(
        re.escape(label) + r'.*?(r\s*[\d,]+(?:\.\d+)?)',
        re.DOTALL | re.IGNORECASE
    ).search(text)
    return _parse_amount(m.group(1)) if m else None


def _find_reward_points(text: str) -> Optional[int]:
    """
    IDFC reward section: values appear after 'Rewards Summary' label in text.
    First standalone integer = Total Reward Points Available (closing balance).
    """
    idx = text.find('Rewards Summary')
    if idx == -1:
        return None
    after = text[idx:]
    nums  = re.findall(r'(?m)^\s*(\d+)\s*$', after)
    return int(nums[0]) if nums else None


def _find_total_cashback(text: str) -> Optional[float]:
    """Look for explicit cashback total. Returns None if not found."""
    m = re.search(
        r'Total\s+Cash\s*[Bb]ack\s+(r\s*[\d,]+(?:\.\d+)?)',
        text
    )
    return _parse_amount(m.group(1)) if m else None


# -- Main entry point --------------------------------------------------------

def parse_summary(pdf_path: str, password: str | None = None) -> StatementSummary:
    """
    Extract statement-level summary from an IDFC credit card PDF.

    Args:
        pdf_path : absolute path to the PDF
        password : PDF password, or None if unencrypted

    Returns:
        StatementSummary object.
    """
    doc  = open_pdf(pdf_path, password)
    text = extract_text(doc)

    # All dates in the statement share DD/Mon/YYYY format
    # Typical order: billing_start, billing_end, payment_due_date
    dates = _find_all_dates(text)

    billing_start   = dates[0] if len(dates) > 0 else None
    billing_end     = dates[1] if len(dates) > 1 else None
    payment_due     = dates[2] if len(dates) > 2 else None

    return StatementSummary(
        bank                      = 'idfc',
        account_type              = 'credit_card',
        billing_period_start      = billing_start,
        billing_period_end        = billing_end,
        statement_date            = billing_end,
        payment_due_date          = payment_due,
        total_amount_due          = _find_amount_after(text, 'Total Amount Due'),
        minimum_amount_due        = _find_amount_after(text, 'Minimum Amount Due'),
        credit_limit              = _find_amount_after(text, 'Credit Limit'),
        available_credit          = None,   # not shown in IDFC summary page
        previous_statement_dues   = _find_amount_after(text, 'Opening Balance'),
        payments_credits_received = _find_amount_after(text, 'Payments & Refunds'),
        # None = "not shown / unknown" (matches every other bank). Don't use 0.0,
        # which would read as a real zero in the app.
        finance_charges           = None,
        total_cashback            = _find_total_cashback(text),
        reward_points             = _find_reward_points(text),
    )
