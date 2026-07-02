# Parsers Layer - Deep Dive

> **File location:** `parsers/` — Extracts structured financial data from bank statement files (PDF and Excel)

This document explains the parsing architecture: how different banks' statements are converted into validated `Transaction` and `StatementSummary` objects.

---

## Overview: From File to Objects

```
PDF/Excel (encrypted, raw text)
    ▼
parsers/ (state machine + regex)
    ▼
[Transaction, StatementSummary] (validated)
    ▼
db/store or supabase_store (persisted)
```

**Key principle:** Parsers are **pure extractors** — no DB access, no network, no mutation of source files. Test them with a single statement file in isolation.

---

## `parsers/__init__.py` — Parser Registry

### Purpose

Provides a lookup table: `(bank, account_type)` → parser function. Enables dynamic parser selection based on filename.

### Full Code Walkthrough

```python
from parsers.hdfc.creditcard import parse as hdfc_credit_card
from parsers.hdfc.summary import parse_summary as hdfc_credit_card_summary
# ... (all bank imports)

REGISTRY = {
    ('hdfc',    'creditcard'): hdfc_credit_card,
    ('sbi',     'creditcard'): sbi_credit_card,
    ('sbi',     'savings'):    sbi_savings,
    ('idfc',    'creditcard'): idfc_credit_card,
    ('idfc',    'savings'):    idfc_savings,
    ('yesbank', 'creditcard'): yesbank_credit_card,
}

SUMMARY_REGISTRY = {
    ('hdfc',    'creditcard'): hdfc_credit_card_summary,
    ('sbi',     'creditcard'): sbi_credit_card_summary,
    ('sbi',     'savings'):    sbi_savings_summary,
    ('idfc',    'creditcard'): idfc_credit_card_summary,
    ('idfc',    'savings'):    idfc_savings_summary,
    ('yesbank', 'creditcard'): yesbank_credit_card_summary,
}

def get_parser(bank: str, account_type: str):
    key = (bank.lower(), account_type.lower())
    if key not in REGISTRY:
        supported = ', '.join(f"{b}/{t}" for b, t in REGISTRY)
        raise ValueError(f"No parser for '{bank}/{account_type}'. Supported: {supported}")
    return REGISTRY[key]

def get_summary_parser(bank: str, account_type: str):
    key = (bank.lower(), account_type.lower())
    if key not in SUMMARY_REGISTRY:
        return None
    return SUMMARY_REGISTRY[key]
```

### Design Decisions

#### Two Separate Registries

```python
REGISTRY          # parse(path, password) → [Transaction]
SUMMARY_REGISTRY  # parse_summary(path, password) → StatementSummary
```

**Why split?** Incremental support:
- A bank can have transaction parser but no summary parser yet
- Some statements can be parsed for detail but not saved (no statement row)
- Enables "print only" mode before summary logic is ready

#### `get_parser()` — Lookup with Validation

```python
def get_parser(bank: str, account_type: str):
    key = (bank.lower(), account_type.lower())
    if key not in REGISTRY:
        supported = ', '.join(f"{b}/{t}" for b, t in REGISTRY)
        raise ValueError(f"No parser for '{bank}/{account_type}'. Supported: {supported}")
    return REGISTRY[key]
```

**Fails fast:** If parser doesn't exist, raise `ValueError` with helpful message listing all supported banks. Better than silently doing nothing.

#### `get_summary_parser()` — Optional Support

```python
def get_summary_parser(bank: str, account_type: str):
    key = (bank.lower(), account_type.lower())
    if key not in SUMMARY_REGISTRY:
        return None  # OK to not have summary parser yet
    return SUMMARY_REGISTRY[key]
```

Returns `None` instead of raising. Summary parsing is optional; transactions can be printed without saving.

---

## `parsers/utils.py` — Shared Helpers

### PDF Operations

#### `open_pdf(pdf_path, password)`
- Opens a PDF (encrypted or not)
- Authenticates if password-protected
- Raises descriptive errors (missing password, wrong password)
- Returns `fitz.Document` for text extraction

#### `extract_text(doc)`
- Concatenates all pages into one string
- Transactions may span pages; single string makes regex simpler
- Returns 10k–50k character string for typical statement

### Excel Operations

#### `open_excel(path, password)`
- Decrypts Excel file if password provided
- Uses `msoffcrypto` library for decryption
- Opens with `data_only=True` (resolves formulas to values)
- Returns `openpyxl.Workbook`

#### `parse_excel_date(v)`
- Handles three formats: datetime objects, date objects, strings
- Tries three Indian date formats: DD-Mon-YYYY, DD/MM/YYYY, DD-MM-YYYY
- Returns `None` if unparseable

#### `excel_cell_amount(v)`
- Handles empty cells: `None`, `''`, `'-'`, `0` all return `None`
- Removes commas and spaces: `'1,87,000.00'` → `187000.0`
- Only returns positive amounts

#### `find_excel_header_row(ws)`
- Scans Excel worksheet for transaction header row
- Looks for row with 'date' in first column AND 'debit'/'credit' in row
- Two-condition check avoids false positives in metadata

### Amount Parsing

#### `parse_amount(s)`
```python
def parse_amount(s: str) -> float:
    return float(re.sub(r'[C,\s]', '', s))
```

Strips currency prefix (`C` for HDFC), commas, and whitespace. Converts Indian format `'1,87,000.00'` → `187000.0`.

### Detection Functions

#### `detect_emi_eligible(description)`
- Regex: `\bEMI\b` (word boundary prevents matching "SEMI")
- Returns `True` if description mentions EMI

#### `detect_credit_subtype(description)`
- Checks if starts with percentage: `'1.5% Cashback'` → `('cashback', 1.5)`
- Checks if contains 'PAYMENT': `'PAYMENT RECEIVED'` → `('payment', None)`
- Default: `('reversal', None)` (merchant refund, bank verification, etc.)

#### `detect_subtype(description, txn_type)`
- Debit → always `'purchase'`
- Credit → calls `detect_credit_subtype()`

#### `detect_channel(description, account_type)`
- Checks description for channel keywords in order:
  - UPI, NEFT/IMPS/RTGS, ATM, NACH/ACH/ECS, CHEQUE/CLG, CASH
- Defaults to 'card' (credit_card) or 'transfer' (savings)

#### `detect_savings_subtype(description, txn_type)`
- Credit: 'salary', 'interest', 'refund', or 'transfer'
- Debit: 'emi', 'withdrawal', or 'transfer'

#### `safe_get(lst, index)`
- Returns `lst[index]` or `None` if index out of range
- Prevents IndexError when accessing optional fields

---

## Parser Pattern: PDF State Machine

All PDF parsers use a line-by-line state machine pattern:

### Algorithm

```
1. Open PDF, extract all text, split into lines
2. For each line:
   - If line matches DATE_RE → start new transaction
   - Elif line matches AMOUNT_RE → end current transaction with amount
   - Else → accumulate as description line
3. When finishing a transaction, parse components and build Transaction object
```

### Example Flow: Transaction Spanning Lines

```
Raw PDF text:
    "15-May-2026 SWIGGY"
    "FOOD DELIVERY"
    "C245.50"
    "16-May-2026 1% CASHBACK"
    "C2.45"

Parsing:
1. Match "15-May-2026" with DATE_RE
   → Start txn: {date: 2026-05-15, desc: []}

2. "SWIGGY" and "FOOD DELIVERY" don't match DATE_RE or AMOUNT_RE
   → Accumulate in description: {date: 2026-05-15, desc: ['SWIGGY', 'FOOD DELIVERY']}

3. Match "C245.50" with AMOUNT_RE
   → End txn with amount: {date: 2026-05-15, desc: ['SWIGGY', 'FOOD DELIVERY'], amount_line: 'C245.50'}
   → Build: Transaction(date=2026-05-15, type='debit', amount=245.50, description='SWIGGY FOOD DELIVERY', ...)

4. Match "16-May-2026" with DATE_RE
   → Start new txn: {date: 2026-05-16, desc: []}

5. "1% CASHBACK" → accumulate

6. Match "C2.45" with AMOUNT_RE
   → End txn: {date: 2026-05-16, desc: ['1% CASHBACK'], amount_line: 'C2.45'}
   → Build: Transaction(date=2026-05-16, type='credit', subtype='cashback', amount=2.45, cashback_percentage=1.0, ...)
```

### Why This Pattern?

1. **Handles multi-line descriptions** — no need to know line breaks in advance
2. **Works with varying statement layouts** — only regex patterns differ between banks
3. **Stateless per-line processing** — easy to debug with print statements
4. **Minimal lookahead** — don't need to read entire statement into memory first

---

## Parser Pattern: Excel Row-by-Row

Savings account parsers (SBI, IDFC) use Excel files with fixed column structure.

### Algorithm

```
1. Open Excel file, find header row
2. From header row onward, read each row:
   - Column A = date
   - Column B = description
   - Column C = reference
   - Column D = debit amount (or None)
   - Column E = credit amount (or None)
   - Column F = balance
3. If description lacks date but previous row has it, merge (continuation row)
4. Build Transaction for each row
```

### Example: SBI Savings Statement

```
Row 1: (metadata, account number, etc.)
Row 2: (empty)
Row 3: "Date | Particulars | Ref | Debit | Credit | Balance"  ← Header row (find_excel_header_row)
Row 4: "15-May-2026 | SALARY /SAL/456 | 123456 | | 150000.00 | 250000.00"
Row 5: "16-May-2026 | ATM WITH | 654321 | 5000.00 | | 245000.00"
Row 6: "16-May-2026 | NEFT TO ALICE | | | 10000.00 | 235000.00"

Parsing:
Row 4: date='15-May-2026', desc='SALARY /SAL/456', debit=None, credit=150000
       → subtype='salary', type='credit'

Row 5: date='16-May-2026', desc='ATM WITH', debit=5000, credit=None
       → channel='atm', type='debit'

Row 6: date='16-May-2026', desc='NEFT TO ALICE', debit=None, credit=10000
       → channel='net_banking', type='credit', subtype='transfer'
```

### Continuation Row Handling (SBI-Specific)

Some transactions span multiple rows:
```
Row N:   "15-May-2026 | PURCHASE AT | 12345 | 500.00 | | balance"
Row N+1: "| AMAZON.COM | 54321 | | | balance"  ← No date; continuation

Merged: "PURCHASE AT AMAZON.COM"
```

---

## Summary Parser Pattern

Summary parsers extract key statement fields (totals, dates, limits) from static text blocks.

### Challenge

Each bank lays out the summary differently:
- **HDFC:** Label–value pairs in specific positions
- **SBI:** Two-column left/right layout
- **IDFC:** Nested groups
- **Yes Bank:** Mixed formats

### Approach

Parsers use **hardcoded indices and text searches** calibrated against real statements:

```python
# Example: HDFC summary
statement_text_lines = text.split('\n')
total_due_line = [line for line in lines if 'Total Amount Due' in line][0]
amount = parse_amount(total_due_line.split()[-1])
```

**Caveat:** If statement layout changes, parser breaks. Solution: provide a sample statement and recalibrate.

---

## Adding a New Bank

### Steps

1. **Create parser directory:**
   ```
   parsers/<bank>/
     __init__.py
     creditcard.py  (and/or savings.py)
     summary.py
   ```

2. **Implement `parse(path, password)`:**
   ```python
   def parse(pdf_path: str, password: str | None = None) -> list[Transaction]:
       doc = utils.open_pdf(pdf_path, password)
       text = utils.extract_text(doc)
       
       transactions = []
       # ... state machine logic ...
       
       return transactions
   ```

3. **Implement `parse_summary(path, password)`:**
   ```python
   def parse_summary(pdf_path: str, password: str | None = None) -> StatementSummary:
       doc = utils.open_pdf(pdf_path, password)
       text = utils.extract_text(doc)
       
       # Extract fields from text
       # Return StatementSummary(...)
   ```

4. **Register in `parsers/__init__.py`:**
   ```python
   from parsers.<bank>.creditcard import parse as <bank>_credit_card
   from parsers.<bank>.summary import parse_summary as <bank>_credit_card_summary
   
   REGISTRY[('<bank>', 'creditcard')] = <bank>_credit_card
   SUMMARY_REGISTRY[('<bank>', 'creditcard')] = <bank>_credit_card_summary
   ```

5. **Add password to `passwords.py` (gitignored):**
   ```python
   PASSWORDS = {
       ('<bank>', 'creditcard'): 'password_here',
   }
   ```

6. **Test with a real statement:**
   ```bash
   python cli.py --file <bank>_creditcard_20260515.pdf
   ```

### Testing

```python
# test_parsers.py
from parsers import get_parser
from models.transaction import Transaction

def test_bank_parser():
    parser = get_parser('hdfc', 'creditcard')
    txns = parser('path/to/sample.pdf', password='...')
    
    assert len(txns) > 0
    assert all(isinstance(t, Transaction) for t in txns)
    assert all(t.type in ['debit', 'credit'] for t in txns)
```

---

## Common Mistakes

### 1. **Regex Pattern Too Greedy**
```python
# ❌ Bad: matches too much
DATE_RE = r'\d+.*\d+'

# ✅ Good: specific format
DATE_RE = r'\d{2}-\w{3}-\d{4}'  # 15-May-2026
```

### 2. **Assuming Fixed Column Positions**
```python
# ❌ Bad: hardcoded index
amount = amounts[8]  # What if statement layout changes?

# ✅ Good: find header, map columns
header_idx = find_excel_header_row(ws)
debit_col = get_column_index(ws, header_idx, 'debit')
amount = ws.cell(row=row_num, column=debit_col).value
```

### 3. **Not Handling Continuation Rows**
Some multi-line transactions in Excel don't repeat the date. Skip them or merge with previous:
```python
for row in data_rows:
    if parse_excel_date(row[0]) is None:
        # Continuation row; merge with previous
        prev_txn['description'] += ' ' + row[1]
    else:
        # New transaction
        ...
```

### 4. **Forgetting Password is Optional**
```python
# ❌ Bad: crashes on unprotected file
doc.authenticate(password)

# ✅ Good: check if needed first
if doc.needs_pass:
    if password is None:
        raise ValueError("Password required")
    doc.authenticate(password)
```

### 5. **Inconsistent Bank/Account Type**
The parser hardcodes bank and type:
```python
# hdfc/creditcard.py
bank = 'hdfc'
account_type = 'credit_card'
```

**Must match filename:** `hdfc_creditcard_20260515.pdf` → (`hdfc`, `creditcard`)

Mismatch = silent data corruption.

---

## Supported Banks

| Bank | Type | Format | Status |
|------|------|--------|--------|
| HDFC | Credit Card | PDF | ✅ Complete |
| SBI | Credit Card | PDF | ✅ Complete |
| SBI | Savings | Excel | ✅ Complete |
| IDFC | Credit Card | PDF | ✅ Complete |
| IDFC | Savings | Excel | ✅ Complete |
| Yes Bank (Kiwi) | Credit Card | PDF | ✅ Complete |

### Known Limitations

**SBI Summary Parser:** `previous_statement_dues` and `finance_charges` both map to `amounts[8]`. Only correct for fully-paid statements. Verify against a statement with non-zero balance before using.

---

## Summary

**Parsers are stateless extractors:**
- Input: file path + password
- Output: validated `[Transaction]` + `StatementSummary`
- No DB, no network, no side effects

**Two patterns:**
- **PDF:** Line-by-line state machine (date → desc → amount)
- **Excel:** Column-based row iteration with header detection

**Shared helpers** in `utils.py` handle PDF/Excel I/O, amount parsing, channel/subtype detection.

**Registry pattern** enables dynamic parser selection without hardcoding logic in `cli.py`.

**Extension:** Adding a bank = implement two functions + register. Other code is agnostic.
