"""
IDFC Credit Card Statement Transaction Parser

Each transaction block in raw PDF text looks like:
    DD Mon YY
    Description line(s)           ← may span multiple lines
     amount DR/CR                  ← leading space common; DR=debit, CR=credit

Multiple card sections appear in one statement (Card Number: XXXX PQRS / ABCD).
Section headers and column headers are skipped; all card transactions are captured.

Subtype detection (via shared utils.detect_subtype):
    purchase  — all debits
    payment   — credits containing 'PAYMENT'
    reversal  — all other credits

Date format matches SBI: DD Mon YY -> %d %b %y
"""

import re
from datetime import datetime, time
from parsers.utils import open_pdf, extract_text, detect_subtype, parse_amount, detect_channel, detect_emi_eligible
from models.transaction import Transaction


DATE_RE   = re.compile(r'^\d{1,2}\s+\w{3}\s+\d{2}$')
AMOUNT_RE = re.compile(r'^([\d,]+(?:\.\d+)?)\s+(DR|CR)$')

# Lines to skip — section/column headers that appear between transaction blocks
_SKIP = {
    'YOUR CARD INFORMATION', 'YOUR TRANSACTIONS', 'Credit Card Statement',
    'Transaction', 'Transaction Details', 'Date', 'Amount',
    'EMI', 'Eligibility', '(In INR)', 'FX', 'Transactions',
    'Purchases, EMIs & Other Debits', 'Payments & Other Credits',
    'Statement Date:', 'Relationship No.',
}


def _skip(line: str) -> bool:
    return (
        not line
        or line in _SKIP
        or line.startswith('Card Number:')
        or line.startswith('CKYC')
        or line.startswith('Relationship')
        or line.startswith('Statement Date')
    )


def parse(pdf_path: str, password: str | None = None) -> list[Transaction]:
    """
    Parse an IDFC credit card PDF statement.

    Args:
        pdf_path : absolute path to the PDF file
        password : PDF password, or None if unencrypted

    Returns:
        List of Transaction objects.
    """
    doc   = open_pdf(pdf_path, password)
    text  = extract_text(doc)
    lines = [re.sub(r'\s+', ' ', line).strip() for line in text.splitlines()]

    transactions = []
    i = 0

    while i < len(lines):
        line = lines[i]

        if _skip(line) or not DATE_RE.match(line):
            i += 1
            continue

        txn_date = datetime.strptime(line, '%d %b %y').date()
        i += 1

        desc_lines: list[str]  = []
        amount:     float | None = None
        txn_type:   str | None  = None

        while i < len(lines):
            line = lines[i]
            amount_match = AMOUNT_RE.match(line)

            if amount_match:
                amount   = parse_amount(amount_match.group(1))
                txn_type = 'credit' if amount_match.group(2) == 'CR' else 'debit'
                i += 1
                break
            elif DATE_RE.match(line):
                break   # next transaction started without finding an amount
            elif not _skip(line):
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
            bank                = 'idfc',
            account_type        = 'credit_card',
            subtype             = subtype,
            emi_eligible        = detect_emi_eligible(description),
            cashback_percentage = cb_pct,
            channel             = detect_channel(description) if txn_type == 'debit' else 'n/a',
        ))

    return transactions
