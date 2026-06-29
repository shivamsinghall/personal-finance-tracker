"""
SBI Credit Card Statement Summary Extractor

Page 1 has a two-column layout:
  Left  column: labels  (Minimum Amount Due, Total Amount Due, Credit Limit, ...)
  Right column: values  (amounts + dates)

PyMuPDF reads left column then right column, so all values appear as a
contiguous block after the CKYC No. section in the extracted text.

Observed right-column order (confirmed against user statement):
  amounts[0] : Total Amount Due (TAD)
  amounts[1] : Minimum Amount Due (MAD)
  amounts[2] : Credit Limit
  amounts[3] : Cash Limit              (skipped)
  amounts[4] : Available Credit Limit
  amounts[5] : Available Cash Limit    (skipped)
  amounts[6] : Payments, Reversals & other Credits
  amounts[7] : Purchases & Other Debits (skipped)
  amounts[8] : Previous Balance / Finance Charges (both 0 when fully paid)
  dates[0]   : Statement Date
  dates[1]   : Payment Due Date
"""

import re
from datetime import datetime, date
from typing import Optional

from parsers.utils import open_pdf, extract_text, parse_amount, safe_get
from models.statement_summary import StatementSummary


def _parse_date_short(s: str) -> date:
    """Parse '03 May 26' (2-digit year) -> date."""
    return datetime.strptime(s.strip(), '%d %b %y').date()


def _parse_date_long(s: str) -> date:
    """Parse '02 Jun 2026' (4-digit year) -> date."""
    return datetime.strptime(s.strip(), '%d %b %Y').date()


def _find_billing_period(text: str) -> tuple[Optional[date], Optional[date]]:
    """Parse 'for Statement Period: 03 May 26 to 02 Jun 26'."""
    m = re.search(
        r'for Statement Period:\s*(\d{1,2}\s+\w{3}\s+\d{2})\s+to\s+(\d{1,2}\s+\w{3}\s+\d{2})',
        text, re.IGNORECASE
    )
    if not m:
        return None, None
    return _parse_date_short(m.group(1)), _parse_date_short(m.group(2))


def _extract_value_block(text: str) -> tuple[list[float], list[date]]:
    """
    Locate the right-column value block (appears after 'CKYC No.' in extracted text)
    and collect all standalone amounts and dates line by line.
    """
    idx   = text.find('CKYC No')
    after = text[idx:] if idx != -1 else text

    amounts: list[float] = []
    dates:   list[date]  = []

    for line in after.splitlines():
        line = line.strip()
        if not line:
            continue
        if re.match(r'^\d{1,3}(?:,\d{2,3})*(?:\.\d{2})?$', line):
            amounts.append(parse_amount(line))
        elif re.match(r'^\d{1,2}\s+\w{3}\s+\d{4}$', line):
            try:
                dates.append(_parse_date_long(line))
            except ValueError:
                pass

    return amounts, dates


def _find_total_cashback(text: str) -> Optional[float]:
    """
    Look for an explicit cashback total line, e.g. 'Total Cash Back  123.00'.
    Returns None if no cashback section is found.
    """
    m = re.search(
        r'Total\s+Cash\s*[Bb]ack\s+(\d{1,3}(?:,\d{2,3})*(?:\.\d{2})?)',
        text
    )
    return parse_amount(m.group(1)) if m else None


def _find_reward_points(text: str) -> Optional[int]:
    """
    SBI reward summary is two-column: values appear before labels in extracted
    text, followed by 'REWARD SUMMARY'. The Closing Balance is the last
    standalone integer in the 500 chars before 'REWARD SUMMARY'.
    """
    idx = text.find('REWARD SUMMARY')
    if idx == -1:
        return None
    before = text[max(0, idx - 500): idx]
    nums   = re.findall(r'(?m)^\s*(\d+)\s*$', before)
    return int(nums[-1]) if nums else None


def parse_summary(pdf_path: str, password: str | None = None) -> StatementSummary:
    """
    Extract statement-level summary from an SBI credit card PDF.

    Args:
        pdf_path : absolute path to the PDF
        password : PDF password, or None if unencrypted

    Returns:
        StatementSummary object.
    """
    doc  = open_pdf(pdf_path, password)
    text = extract_text(doc)

    billing_start, billing_end = _find_billing_period(text)
    amounts, dates              = _extract_value_block(text)

    return StatementSummary(
        bank                      = 'sbi',
        account_type              = 'credit_card',
        billing_period_start      = billing_start,
        billing_period_end        = billing_end,
        statement_date            = safe_get(dates, 0) or billing_end,
        payment_due_date          = safe_get(dates, 1),
        total_amount_due          = safe_get(amounts, 0),
        minimum_amount_due        = safe_get(amounts, 1),
        credit_limit              = safe_get(amounts, 2),
        available_credit          = None,   # not shown
        previous_statement_dues   = safe_get(amounts, 8),
        payments_credits_received = safe_get(amounts, 6),
        # KNOWN LIMITATION: previous_statement_dues and finance_charges both read
        # amounts[8]. This was calibrated against a fully-paid statement where both
        # values are 0 and indistinguishable in the value block. On a statement
        # with a non-zero previous balance or finance charge they will be wrong /
        # equal. Re-derive the correct indices against such a statement before
        # relying on these two fields. See audits/02_parsers.md.
        finance_charges           = safe_get(amounts, 8),
        total_cashback            = _find_total_cashback(text),
        reward_points             = _find_reward_points(text),
    )
