"""
Yes Bank (Kiwi) Credit Card Statement Transaction Parser

Each transaction block in raw PDF text looks like:
    DD/MM/YYYY <description with ref no>   ← date + description on same line
    [Merchant Category]                    ← optional, may be on same or next line
    X,XX,XXX.XX Dr/Cr                      ← amount (Indian format) + Dr/Cr suffix

Notes:
  - Date format: DD/MM/YYYY
  - Amount: Indian comma format, no Rs. prefix (unlike summary section)
  - Dr = debit, Cr = credit
  - Merchant category (e.g. 'Miscellaneous Stores') is folded into description
  - Parsing stops at the reward points section ('Opening reward') or end-of-statement marker
"""

import re
from datetime import datetime, time
from parsers.utils import open_pdf, extract_text, detect_subtype, detect_channel, detect_emi_eligible
from models.transaction import Transaction


# DD/MM/YYYY followed by the description on the same line
DATE_RE   = re.compile(r'^(\d{2}/\d{2}/\d{4})\s+(.+)')

# Indian-format amount + Dr/Cr — e.g. '130.00 Dr', '3,495.36 Cr'
AMOUNT_RE = re.compile(r'^([\d,]+\.\d{2})\s+(Dr|Cr)$')

# Lines that signal the end of the transaction section
_STOP_PATTERNS = ('Opening reward', 'End of the Statement')

# Table column headers to skip (not transactions, not amounts)
_SKIP = {'Date', 'Transaction Details', 'Merchant Category', 'Amount (Rs.)'}


def _parse_amount(s: str) -> float:
    """Parse '3,495.36' → 3495.36"""
    return float(s.replace(',', ''))


def parse(pdf_path: str, password: str | None = None) -> list[Transaction]:
    """
    Parse a Yes Bank (Kiwi) credit card PDF statement.

    Args:
        pdf_path : absolute path to the PDF file
        password : PDF password, or None if unencrypted

    Returns:
        List of Transaction objects.
    """
    doc   = open_pdf(pdf_path, password)
    text  = extract_text(doc)
    lines = [line.strip() for line in text.splitlines()]

    transactions = []
    i = 0

    while i < len(lines):
        line = lines[i]

        if any(p in line for p in _STOP_PATTERNS):
            break

        if not line or line in _SKIP:
            i += 1
            continue

        date_match = DATE_RE.match(line)
        if not date_match:
            i += 1
            continue

        txn_date   = datetime.strptime(date_match.group(1), '%d/%m/%Y').date()
        desc_lines = [date_match.group(2)]
        amount     = None
        txn_type   = None
        i += 1

        while i < len(lines):
            line = lines[i]

            if any(p in line for p in _STOP_PATTERNS):
                break

            amount_match = AMOUNT_RE.match(line)
            if amount_match:
                amount   = _parse_amount(amount_match.group(1))
                txn_type = 'credit' if amount_match.group(2) == 'Cr' else 'debit'
                i += 1
                break
            elif DATE_RE.match(line):
                break   # next transaction started without finding an amount
            elif line and line not in _SKIP:
                desc_lines.append(line)

            i += 1

        if amount is None or txn_type is None:
            continue

        description     = ' '.join(desc_lines)
        subtype, cb_pct = detect_subtype(description, txn_type)

        transactions.append(Transaction(
            date                = txn_date,
            time                = time(0, 0),
            description         = description,
            amount              = amount,
            type                = txn_type,
            bank                = 'yesbank',
            account_type        = 'credit_card',
            subtype             = subtype,
            emi_eligible        = detect_emi_eligible(description),
            cashback_percentage = cb_pct,
            channel             = detect_channel(description) if txn_type == 'debit' else 'n/a',
        ))

    return transactions
