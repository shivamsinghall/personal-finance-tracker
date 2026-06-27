"""
SBI Credit Card Statement Transaction Parser

Each transaction block in raw PDF text looks like:
    DD Mon YY
    Description line(s)
    Amount                    ← Indian format e.g. 3,270.20
    C or D                    ← credit / debit indicator

Notes:
    - No time field in SBI CC statements; defaults to 00:00
    - Section headers ('TRANSACTIONS FOR ...', 'SAVINGS AND BENEFITS SECTION')
      are skipped
    - Amount comes before the C/D type indicator

Subtype detection (via shared utils.detect_subtype):
    purchase  — all debits
    payment   — credits containing 'PAYMENT'
    reversal  — all other credits
"""

import re
from datetime import datetime, time
from parsers.utils import open_pdf, extract_text, detect_subtype, parse_amount, detect_channel, detect_emi_eligible
from models.transaction import Transaction


DATE_RE   = re.compile(r'^\d{1,2}\s+\w{3}\s+\d{2}$')
AMOUNT_RE = re.compile(r'^\d{1,3}(?:,\d{2,3})*(?:\.\d{2})?$')
TYPE_RE   = re.compile(r'^[CD]$')


def parse(pdf_path: str, password: str | None = None) -> list[Transaction]:
    """
    Parse an SBI credit card PDF statement.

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

        if 'SAVINGS AND BENEFITS SECTION' in line:
            break

        if not line or line.startswith('TRANSACTIONS FOR'):
            i += 1
            continue

        if not DATE_RE.match(line):
            i += 1
            continue

        txn_date = datetime.strptime(line, '%d %b %y').date()
        i += 1

        desc_lines:    list[str]   = []
        amount:        float | None = None
        txn_type_char: str | None  = None

        while i < len(lines):
            line = lines[i]

            if 'SAVINGS AND BENEFITS SECTION' in line:
                break

            if TYPE_RE.match(line) and amount is not None:
                txn_type_char = line
                i += 1
                break

            if AMOUNT_RE.match(line):
                amount = parse_amount(line)
            elif DATE_RE.match(line):
                break
            elif line:
                desc_lines.append(line)

            i += 1

        if amount is None or txn_type_char is None:
            continue

        description     = ' '.join(desc_lines)
        txn_type        = 'credit' if txn_type_char == 'C' else 'debit'
        subtype, cb_pct = detect_subtype(description, txn_type)

        transactions.append(Transaction(
            date                = txn_date,
            time                = time(0, 0),
            description         = description,
            amount              = amount,
            type                = txn_type,
            bank                = 'sbi',
            account_type        = 'credit_card',
            subtype             = subtype,
            emi_eligible        = detect_emi_eligible(description),
            channel             = detect_channel(description) if txn_type == 'debit' else 'n/a',
            cashback_percentage = cb_pct,
        ))

    return transactions
