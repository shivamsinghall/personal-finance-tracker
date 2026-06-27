"""
HDFC Credit Card Statement Parser

Each transaction block in raw PDF text looks like:
    DD/MM/YYYY| HH:MM
    [EMI]                     ← optional, marks transaction as EMI-eligible
    Description line(s)
    [+]  C amount             ← '+' = credit (cashback / refund / payment)
    l                         ← row separator

Subtype detection (via shared utils.detect_subtype):
    cashback  — description starts with a percentage e.g. '1% Swiggy CashBack'
    payment   — description contains 'PAYMENT'
    reversal  — all other credits
    purchase  — all debits
"""

import re
from datetime import datetime
from parsers.utils import open_pdf, extract_text, detect_subtype, parse_amount, detect_channel, detect_emi_eligible
from models.transaction import Transaction


# 01/05/2026| 00:00  or  1/05/2026| 22:44
DATE_RE = re.compile(r'^(\d{1,2}/\d{2}/\d{4})\|\s*(\d{2}:\d{2})')

# +  C 2,844.34  or   C 168.00
AMOUNT_RE = re.compile(r'^(\+)?\s*C\s*([\d,]+\.?\d*)')


def parse(pdf_path: str, password: str | None = None) -> list[Transaction]:
    """
    Parse an HDFC credit card PDF statement.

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
        date_match = DATE_RE.match(lines[i])
        if not date_match:
            i += 1
            continue

        txn_date = datetime.strptime(date_match.group(1), '%d/%m/%Y').date()
        txn_time = datetime.strptime(date_match.group(2), '%H:%M').time()
        i += 1

        desc_lines   = []
        amount       = None
        txn_type     = 'debit'
        emi_eligible = False

        while i < len(lines) and lines[i] != 'l':
            amount_match = AMOUNT_RE.match(lines[i])
            if amount_match:
                txn_type = 'credit' if amount_match.group(1) == '+' else 'debit'
                amount   = parse_amount(amount_match.group(2))
            elif lines[i] == 'EMI':
                emi_eligible = True
            elif lines[i]:
                desc_lines.append(lines[i])
            i += 1

        if amount is None:
            i += 1
            continue

        description     = ' '.join(desc_lines)
        subtype, cb_pct = detect_subtype(description, txn_type)

        transactions.append(Transaction(
            date                = txn_date,
            time                = txn_time,
            description         = description,
            amount              = amount,
            type                = txn_type,
            bank                = 'hdfc',
            account_type        = 'credit_card',
            subtype             = subtype,
            emi_eligible        = emi_eligible or detect_emi_eligible(description),
            channel             = detect_channel(description) if txn_type == 'debit' else 'n/a',
            cashback_percentage = cb_pct,
        ))

        i += 1

    return transactions
