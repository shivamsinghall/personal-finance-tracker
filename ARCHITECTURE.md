# Personal Finance Tracker — Architecture & Code Walkthrough

This document is a complete deep-dive into how the project is structured, why each
piece is built the way it is, and how everything connects. It is intended as a
reference both for future development and for when the Flutter app layer is added.

---

## Table of Contents

1. [What the system does](#1-what-the-system-does)
2. [Directory structure](#2-directory-structure)
3. [End-to-end data flow](#3-end-to-end-data-flow)
4. [The filename convention](#4-the-filename-convention)
5. [Models](#5-models)
6. [The parser system](#6-the-parser-system)
7. [Shared utilities (parsers/utils.py)](#7-shared-utilities)
8. [Bank parsers — PDF (credit cards)](#8-bank-parsers--pdf-credit-cards)
9. [Bank parsers — Excel (savings accounts)](#9-bank-parsers--excel-savings-accounts)
10. [Database layer](#10-database-layer)
11. [CLI (cli.py)](#11-cli)
12. [Passwords and security](#12-passwords-and-security)
13. [How to add a new parser](#13-how-to-add-a-new-parser)
14. [Known limitations and future work](#14-known-limitations-and-future-work)

---

## 1. What the system does

Banks provide statements in opaque formats (password-protected PDFs, Excel files).
This project parses those formats into a clean, uniform data model and stores them
in a local SQLite database. The end goal is a Flutter mobile app that reads from a
cloud DB (Supabase/Postgres) — this CLI layer is the data pipeline that feeds it.

**Currently supported:**

| Bank | Type        | Format |
|------|-------------|--------|
| HDFC | Credit Card | PDF    |
| SBI  | Credit Card | PDF    |
| SBI  | Savings     | Excel  |
| IDFC | Credit Card | PDF    |
| IDFC | Savings     | Excel  |

---

## 2. Directory structure

```
.
├── cli.py                  # Entry point. Parse → display → optionally save.
├── passwords.py            # (gitignored) Maps (bank, type) → password string.
├── finance.db              # (gitignored) SQLite database.
│
├── models/
│   ├── transaction.py      # Transaction dataclass — one row per bank entry.
│   └── statement_summary.py# StatementSummary dataclass — one row per statement.
│
├── parsers/
│   ├── __init__.py         # Registry: maps (bank, type) → parser function.
│   ├── utils.py            # Shared helpers used by all parsers.
│   ├── hdfc/
│   │   ├── creditcard.py   # HDFC CC transaction parser.
│   │   └── summary.py      # HDFC CC summary parser.
│   ├── sbi/
│   │   ├── creditcard.py   # SBI CC transaction parser.
│   │   ├── summary.py      # SBI CC summary parser.
│   │   └── savings.py      # SBI savings Excel parser (transactions + summary).
│   └── idfc/
│       ├── creditcard.py   # IDFC CC transaction parser.
│       ├── summary.py      # IDFC CC summary parser.
│       └── savings.py      # IDFC savings Excel parser (transactions + summary).
│
└── db/
    ├── store.py            # Write operations: init, insert, duplicate check.
    └── queries.py          # Read operations: monthly spend, by channel, etc.
```

---

## 3. End-to-end data flow

```
User runs:
  python cli.py --file sbi_creditcard_20260602.pdf --save

         │
         ▼
  ┌─────────────┐
  │   cli.py    │  1. Parses filename → (bank='sbi', type='creditcard')
  │             │  2. Looks up password from passwords.py
  └──────┬──────┘
         │
         ▼
  ┌──────────────────┐
  │ parsers/__init__ │  Registry lookup: ('sbi', 'creditcard') → parser function
  └──────┬───────────┘
         │
         ├──────────────────────────────────────────────┐
         ▼                                              ▼
  ┌──────────────────────┐                   ┌─────────────────────────┐
  │ parsers/sbi/         │                   │ parsers/sbi/            │
  │ summary.py           │                   │ creditcard.py           │
  │                      │                   │                         │
  │ → StatementSummary   │                   │ → list[Transaction]     │
  └──────────────────────┘                   └─────────────────────────┘
         │                                              │
         └──────────────────┬───────────────────────────┘
                            ▼
                   ┌─────────────────┐
                   │   cli.py        │  Prints summary table + transaction list
                   │  (display)      │
                   └────────┬────────┘
                            │  (only if --save flag)
                            ▼
                   ┌─────────────────┐
                   │  db/store.py    │  init_db() → already_imported()?
                   │                 │  insert_statement() → insert_transactions()
                   └────────┬────────┘
                            │
                            ▼
                   ┌─────────────────┐
                   │  finance.db     │  statement_summaries + transactions tables
                   └─────────────────┘
```

The two parsers (summary + transactions) both open the same file independently.
This is intentional — it keeps them decoupled. If a summary parser doesn't exist
for a bank yet, transactions still parse fine; `--save` just requires a summary.

---

## 4. The filename convention

Every statement file must be named: `bank_accounttype_date.ext`

Examples:
- `hdfc_creditcard_20260501.pdf`
- `sbi_savings_20260501.xlsx`
- `idfc_creditcard_20260624.pdf`

`cli.py`'s `get_metadata()` splits the stem on `_` and uses the first two parts to
look up the right parser in the registry. The third part (date) is recorded but not
currently used — it is there for your own file organisation.

**Why not detect bank from content?** PDF content is unreliable for this — multiple
banks use similar layouts, and you'd need bank-detection logic before you even know
which parser to use. The filename convention is explicit and zero-ambiguity.

---

## 5. Models

### Transaction (`models/transaction.py`)

Every parsed bank entry — debit or credit — becomes one `Transaction` object.

| Field                | Type            | Description |
|----------------------|-----------------|-------------|
| `date`               | `date`          | Transaction date |
| `time`               | `time`          | Transaction time (00:00 for savings, which have no time) |
| `description`        | `str`           | Raw description from the statement |
| `amount`             | `float`         | Always positive. Direction is captured in `type`. |
| `type`               | `str`           | `'debit'` or `'credit'` |
| `bank`               | `str`           | `'hdfc'`, `'sbi'`, `'idfc'`, etc. |
| `account_type`       | `str`           | `'credit_card'` or `'savings'` |
| `subtype`            | `str`           | See table below |
| `emi_eligible`       | `bool`          | Whether the transaction is EMI-convertible. Detected via `detect_emi_eligible()` in utils (keyword match on description). HDFC additionally checks for an explicit `EMI` marker line in the PDF block. |
| `cashback_percentage`| `Optional[float]`| Set only when `subtype == 'cashback'` |
| `channel`            | `str`           | Payment channel — see table below |

**Subtype values by account type:**

| account_type  | type   | subtype values |
|---------------|--------|----------------|
| credit_card   | debit  | `purchase` |
| credit_card   | credit | `cashback`, `payment`, `reversal` |
| savings       | debit  | `emi`, `withdrawal`, `transfer` |
| savings       | credit | `salary`, `interest`, `refund`, `transfer` |

**Channel values:**

| channel       | When assigned |
|---------------|---------------|
| `upi`         | Description contains 'UPI' |
| `net_banking` | Description contains 'NEFT', 'IMPS', or 'RTGS' |
| `atm`         | Description contains 'ATM' |
| `nach`        | Description contains 'NACH', 'ACH', or 'ECS' |
| `cheque`      | Description contains 'CHQ', 'CHEQUE', 'CLG', 'CLEARING' |
| `cash`        | Description contains 'CASH' |
| `card`        | Default for credit card transactions |
| `transfer`    | Default for savings transactions |

### StatementSummary (`models/statement_summary.py`)

One per imported statement file. Captures the header/summary page of a statement.
All financial fields are `Optional` because not every bank exposes all of them, and
savings accounts don't have CC-specific fields like credit limit or payment due date.

| Field                    | CC | Savings | Notes |
|--------------------------|----|---------|-------|
| `billing_period_start`   | ✓  | ✓       | Savings: derived from min transaction date |
| `billing_period_end`     | ✓  | ✓       | Savings: derived from max transaction date (or header) |
| `statement_date`         | ✓  | ✓       | |
| `payment_due_date`       | ✓  | —       | Savings: always None |
| `total_amount_due`       | ✓  | —       | |
| `minimum_amount_due`     | ✓  | —       | |
| `credit_limit`           | ✓  | —       | |
| `available_credit`       | —  | —       | Extracted but set to None everywhere (unreliable) |
| `previous_statement_dues`| ✓  | —       | |
| `payments_credits_received`| ✓| —       | |
| `finance_charges`        | ✓  | —       | |
| `total_cashback`         | ✓  | —       | |
| `reward_points`          | ✓  | —       | |

---

## 6. The parser system

### The registry pattern (`parsers/__init__.py`)

There are two registries — one for transactions, one for summaries:

```python
REGISTRY = {
    ('hdfc', 'creditcard'): hdfc_credit_card,
    ('sbi',  'creditcard'): sbi_credit_card,
    ('sbi',  'savings'):    sbi_savings,
    ('idfc', 'creditcard'): idfc_credit_card,
    ('idfc', 'savings'):    idfc_savings,
}

SUMMARY_REGISTRY = {
    ('hdfc', 'creditcard'): hdfc_credit_card_summary,
    ...
}
```

`get_parser(bank, account_type)` raises a clear error listing all supported
combinations if the key is not found. `get_summary_parser()` returns `None` instead
of raising — this allows parsers to exist without a summary counterpart.

**Every parser function has the same signature:**
```python
def parse(file_path: str, password: str | None = None) -> list[Transaction]: ...
def parse_summary(file_path: str, password: str | None = None) -> StatementSummary: ...
```

This uniform contract is what makes the registry work. Adding a new bank is just:
write two functions, add them to the registry.

---

## 7. Shared utilities

`parsers/utils.py` is the backbone shared by all parsers. Nothing bank-specific lives here.

### PDF layer

**`open_pdf(path, password)`**
Opens a PyMuPDF (`fitz`) document. If the PDF requires a password, authenticates
before returning. Raises a clear `ValueError` on wrong password rather than silently
returning an empty document.

**`extract_text(doc)`**
Concatenates text from every page. PyMuPDF's `page.get_text()` reads text in the
visual order that appears on screen — left-to-right, top-to-bottom. For two-column
layouts (like SBI CC summary) this means the left column (labels) appears before
the right column (values) in the extracted string, which parsers exploit.

### Excel layer

**`open_excel(path, password)`**
Password-protected `.xlsx` files use Microsoft's OOXML encryption, which openpyxl
cannot handle on its own. The function uses `msoffcrypto` to decrypt the file into
an in-memory `BytesIO` buffer first, then hands that buffer to openpyxl.
`data_only=True` ensures formulas are read as their computed values, not as
`=SUM(...)` strings.

### Amount parsing

**`parse_amount(s)`**
Strips `C` prefix (HDFC), commas (Indian number format: `1,87,000`), and whitespace,
then converts to float. Does not handle the IDFC `r` prefix — that is stripped by
IDFC-specific parsers before calling this.

### Subtype detection

**`detect_subtype(description, txn_type)`** — for credit cards
- Debit → always `'purchase'` (CC debits are purchases by definition)
- Credit → delegates to `detect_credit_subtype()`

**`detect_credit_subtype(description)`**
Checks in order: cashback prefix (`1% ...`) → payment keyword → reversal (catch-all).
Returns a tuple `(subtype, cashback_percentage)`. The percentage is only non-None
for cashback entries.

**`detect_savings_subtype(description, txn_type)`** — for savings accounts
Keyword-based classification. Debit: EMI/loan keywords → `'emi'`, ATM → `'withdrawal'`,
else → `'transfer'`. Credit: salary keywords → `'salary'`, interest → `'interest'`,
refund → `'refund'`, else → `'transfer'`.

### Channel detection

**`detect_channel(description, account_type='credit_card')`**
Scans the description for keywords in order of specificity: UPI → net_banking →
ATM → NACH → cheque → cash → default. The default differs by `account_type`:
`'card'` for credit cards (most CC spends are card swipes), `'transfer'` for savings
(most unidentified savings entries are bank transfers).

---

## 8. Bank parsers — PDF (credit cards)

All three CC parsers follow the same general approach, with bank-specific regex and
layout handling.

### HDFC Credit Card

**Transaction format:**
```
21/05/2026| 14:32    ← date and time, separated by |
ZOMATO ORDER         ← description (may span multiple lines)
C 234.00             ← C prefix = credit; no prefix = debit
l                    ← literal 'l' separator between transactions
```

Key details:
- `C` prefix on amount means credit. No prefix means debit.
- HDFC marks EMI-eligible transactions explicitly in the PDF text. The parser
  captures this flag.
- Time is present and precise (HH:MM).

**Summary format:**
HDFC groups labels before values (labels in left column, values in right column).
PyMuPDF reads left column first, so the text looks like:
```
PREVIOUS STATEMENT DUES
PAYMENTS/CREDITS RECEIVED
PURCHASES/DEBIT
FINANCE CHARGES
C12,500.94
C15,673.44
C4,827.44
C0.00
```
The summary parser finds an anchor label, then collects the next N C-prefixed
amounts. For dates, it searches for patterns like `21 Jun, 2026` after a label.

### SBI Credit Card

**Transaction format:**
```
03 May 26            ← date (DD Mon YY — 2-digit year)
DESCRIPTION TEXT     ← description
1,234.00  D          ← amount + D/C suffix (D=debit, C=credit)
```

Key details:
- 2-digit year in `%d %b %y` format.
- The parser stops parsing when it encounters `SAVINGS AND BENEFITS SECTION` —
  everything after that is rewards data, not transactions.
- No time information — `time(0, 0)` is used.

**Summary format:**
SBI uses a two-column layout. PyMuPDF reads labels (left) then values (right).
The value block is anchored by the text `CKYC No` — everything after that until
the end of the summary section is values. The parser collects all standalone
decimal numbers (amounts) and date strings separately, then assigns them by
known positional order (amounts[0]=TAD, amounts[1]=MAD, amounts[2]=credit_limit,
amounts[6]=payments_received, amounts[8]=previous_dues+finance_charges).

Reward points: SBI's reward summary is also two-column, but values appear
*before* labels in the extracted text. The parser looks for the last standalone
integer in the 500 characters before the text `REWARD SUMMARY`.

### IDFC Credit Card

**Transaction format:**
```
27 May 26            ← date (DD Mon YY — same as SBI)
APPLE CHEMIST        ← description (may span multiple lines)
OTHER DETAIL LINE    ← continuation of description
873.00 DR            ← amount + DR/CR suffix
```

Key details:
- `DR` = debit, `CR` = credit (suffix, not prefix).
- Statements have multiple card sections (primary + add-on cards). The parser
  handles them in a single pass by resetting state at each card section header.
- A `_skip()` helper function filters out section headers, column headers, and
  card number lines that would otherwise be misread as transaction data.

**Summary format:**
IDFC's PDF amount strings use `r` as the rupee prefix (e.g. `r4,518.00`). This is
an artifact of PyMuPDF reading the ₹ symbol as `r`. The IDFC summary parser strips
this prefix. Dates are in `DD/Mon/YYYY` format (e.g. `25/May/2026`). All dates
appear in a predictable order: billing_start, billing_end, payment_due_date.

---

## 9. Bank parsers — Excel (savings accounts)

Both savings parsers follow the same structural approach. The key difference from
PDF parsers is that Excel files have structured rows and columns — no regex needed
to find amounts or dates; they are in known column positions once the header row
is found.

### Common pattern for both savings parsers

**Step 1 — Find the header row:**
The file starts with an account metadata block (name, address, balance summary).
The parser scans rows looking for one where: the first cell contains `'date'` AND
the row also contains cells with `'debit'` and `'credit'`. This two-condition check
avoids false positives on date values that appear in the metadata block.

**Step 2 — Parse data rows:**
After the header row, each row is a transaction. Columns are positional:

| Parser | Col 0 | Col 1 | Col 2 | Col 3 | Col 4 | Col 5 | Col 6 |
|--------|-------|-------|-------|-------|-------|-------|-------|
| SBI savings | date | details | ref/cheque | debit | credit | balance | — |
| IDFC savings | trxn_date | value_date | particular | cheque_no | debit | credit | balance |

Balance is read but not stored — it is useful for manual verification but adds no
value to the model.

**`_cell_amount(v)`:** Excel cells that are empty may contain `None`, `0`, `''`, or
`'-'`. A value of 0 means the column doesn't apply to this transaction (it's the
"other side" column). The function returns `None` for any of these, and a positive
float otherwise.

### SBI savings — specific behaviour

- Date format: `DD/MM/YYYY` (e.g. `01/05/2026`). openpyxl may return this as a
  Python `datetime` object directly if the cell has a date format applied — the
  parser handles both cases.
- Continuation rows: SBI descriptions sometimes span multiple rows in the Excel.
  A continuation row has an empty date cell and empty amount cells. The parser
  detects these and appends the text to the previous transaction's description.
- Password: SBI savings Excel is password-protected. `open_excel()` decrypts it
  via `msoffcrypto` before opening with openpyxl.
- Summary: SBI's Excel has no statement period field. The summary is derived from
  the min and max transaction dates.

### IDFC savings — specific behaviour

- Date format: `DD-Mon-YYYY` (e.g. `01-May-2026`). Multiple fallback formats are
  tried in case the format varies.
- Statement period: IDFC's header block contains a "Statement Period" field with
  a date range (e.g. `01-Apr-2026 to 30-Apr-2026`). The `_extract_statement_period()`
  function scans all header cells for this pattern using regex.
- No password required for IDFC savings Excel.

---

## 10. Database layer

### Schema

**`statement_summaries`** — one row per imported file

```sql
id                        INTEGER PRIMARY KEY AUTOINCREMENT
source_file               TEXT    UNIQUE          -- absolute path to the file (dedup key)
bank                      TEXT
account_type              TEXT
billing_period_start      TEXT                    -- ISO date string
billing_period_end        TEXT
statement_date            TEXT
payment_due_date          TEXT
total_amount_due          REAL
minimum_amount_due        REAL
credit_limit              REAL
previous_statement_dues   REAL
payments_credits_received REAL
finance_charges           REAL
total_cashback            REAL
reward_points             INTEGER
imported_at               TEXT                    -- localtime timestamp
```

**`transactions`** — one row per transaction

```sql
id                  INTEGER PRIMARY KEY AUTOINCREMENT
statement_id        INTEGER REFERENCES statement_summaries(id)
date                TEXT                    -- ISO date string
time                TEXT                    -- HH:MM:SS
description         TEXT
amount              REAL
type                TEXT                    -- 'debit' | 'credit'
bank                TEXT
account_type        TEXT
subtype             TEXT
channel             TEXT
emi_eligible        INTEGER                 -- 0 or 1 (SQLite has no BOOL)
cashback_percentage REAL
```

Indexes are on `date`, `(bank, account_type)`, `channel`, and `(type, subtype)` —
the four most likely filter axes for reporting queries.

### Duplicate handling

`source_file` is the dedup key. It stores the absolute file path. Importing the
same file twice is detected by `already_imported()` before any insert is attempted.
The `INSERT OR IGNORE` on `statement_summaries` provides a safety net at the DB
level as well. Transactions are never inserted without a statement record.

### `db/store.py` — write functions

**`init_db(db_path)`**
Creates tables and indexes using `CREATE TABLE IF NOT EXISTS`. Safe to call on every
run — it is a no-op if the DB already exists.

**`insert_statement(summary, source_file, db_path)`**
Inserts one row into `statement_summaries`. Returns the new row ID on success, or
`None` if the file was already imported (due to `INSERT OR IGNORE`). The caller
checks the return value before proceeding to insert transactions.

**`insert_transactions(transactions, statement_id, db_path)`**
Bulk inserts all transactions using `executemany` — one SQL round-trip regardless
of how many rows there are. Returns the count inserted.

**`already_imported(source_file, db_path)`**
Simple `SELECT 1` existence check. Called before `insert_statement` as an early
bail-out with a user-friendly message, before any inserts are attempted.

### `db/queries.py` — read functions

All query functions accept optional `db_path` (defaults to `finance.db` in the
project root). All return plain `list[dict]` — no dataclasses — for easy printing
and future JSON serialisation.

| Function | What it returns |
|----------|-----------------|
| `monthly_spend(year, month, bank?)` | Debit and credit totals grouped by bank/account_type for a given month |
| `spend_by_channel(start?, end?)` | Debit totals grouped by channel, with optional date range filter |
| `spend_by_bank(start?, end?)` | Debit totals grouped by bank, with optional date range filter |
| `recent_transactions(limit, bank?)` | Most recent N transactions across all banks |
| `imported_statements()` | All statement records with their key summary fields |

---

## 11. CLI

`cli.py` is the only user-facing entry point. It does five things in order:

1. **Parse arguments.** `--file` is the only required arg. `--password` overrides
   `passwords.py`. `--out` dumps JSON. `--save` triggers DB persistence. `--db`
   overrides the default DB path.

2. **Extract metadata from filename.** `get_metadata()` splits the filename stem on
   `_` and reads bank + account_type. This drives all subsequent lookups.

3. **Run the summary parser** (if one exists for this bank/type). Prints the summary
   table. For savings accounts this shows the derived billing period and N/A for
   CC-only fields.

4. **Run the transaction parser.** Prints the full transaction list with a header row.

5. **Save to DB** (only if `--save`). Calls `init_db`, checks for duplicates, then
   inserts in order: statement first (to get the ID), transactions second (using
   that ID as foreign key).

The `--save` flow has two explicit bail-outs with user messages:
- "Already imported" if `source_file` is already in the DB.
- "No summary parser" if the bank/type has a transaction parser but no summary
  parser yet — saving is blocked because transactions require a statement record.

---

## 12. Passwords and security

`passwords.py` is gitignored and never committed. It contains:

```python
PASSWORDS = {
    ('hdfc', 'creditcard'): 'your_password',
    ('sbi',  'creditcard'): 'your_password',
    ('sbi',  'savings'):    'your_password',
    ('idfc', 'creditcard'): 'your_password',
}
```

Password resolution order: `--password` CLI arg > `passwords.py` entry > `None`
(works for unprotected files).

The key is always `(bank, account_type)` — the same tuple used in the parser
registry — so the two systems stay in sync automatically.

---

## 13. How to add a new parser

Example: adding ICICI credit card.

**Step 1 — Create the files:**
```
parsers/icici/__init__.py    (empty)
parsers/icici/creditcard.py
parsers/icici/summary.py
```

**Step 2 — Implement the contract in `creditcard.py`:**
```python
from parsers.utils import open_pdf, extract_text, detect_subtype, parse_amount, detect_channel
from models.transaction import Transaction
import re
from datetime import datetime, time

def parse(pdf_path: str, password: str | None = None) -> list[Transaction]:
    doc  = open_pdf(pdf_path, password)
    text = extract_text(doc)
    # bank-specific parsing logic here
    return transactions
```

**Step 3 — Implement `summary.py`** with `parse_summary()` returning a `StatementSummary`.

**Step 4 — Register in `parsers/__init__.py`:**
```python
from parsers.icici.creditcard import parse as icici_credit_card
from parsers.icici.summary import parse_summary as icici_credit_card_summary

REGISTRY[('icici', 'creditcard')] = icici_credit_card
SUMMARY_REGISTRY[('icici', 'creditcard')] = icici_credit_card_summary
```

**Step 5 — Add password to `passwords.py`:**
```python
('icici', 'creditcard'): 'your_password',
```

**Step 6 — Name the file correctly and run:**
```bash
python cli.py --file icici_creditcard_20260501.pdf
```

No changes needed to `cli.py`, `models/`, or `db/` — the registry handles dispatch
automatically.

---

## 14. Known limitations and future work

**Redundancy in savings parsers:** `_cell_amount()`, `_find_header_row()`, and the
Excel date parser are duplicated between `sbi/savings.py` and `idfc/savings.py`.
These should be moved to `parsers/utils.py` in the next cleanup pass.

**`available_credit` is always None:** Every bank's summary parser extracts (or
attempts to extract) available credit but sets it to `None`. The value is unreliable
because it changes in real-time and doesn't accurately reflect the statement period.
The field exists in the model and DB schema in case it becomes useful later.

**CC summary display for savings accounts:** `_print_summary()` in `cli.py` shows
CC-specific fields (TAD, MAD, credit limit) for all account types, printing `N/A`
for savings. This is cosmetically awkward. A future improvement is branching the
display on `account_type`.

**`time` for savings is always `00:00:00`:** Savings statements don't include
transaction time. The field exists for CC parity and will matter more when the
Flutter app adds time-of-day filtering.

**Supabase migration:** When the Flutter app is built, `db/store.py` will need a
Supabase counterpart. The schema translates 1:1 to Postgres — `INTEGER` becomes
`BIGSERIAL`, `TEXT` stays `TEXT`, `REAL` becomes `NUMERIC`. `INSERT OR IGNORE`
becomes `INSERT ... ON CONFLICT (source_file) DO NOTHING`. `db/queries.py` SQL will
need minimal changes since SQLite and Postgres share most syntax.

**Merchant categorisation:** Descriptions are raw bank strings (e.g.
`APPLE CHEMIST AND DRUG`). There is no category field yet. The planned approach is
an Ollama LLM layer that maps descriptions to categories (food, health, transport,
utilities, etc.) and writes back to a `category` column in `transactions`. This
unlocks budget tracking.

**No test suite yet:** Each parser has been manually verified against real statements
but there are no automated tests. Before adding the Supabase layer or the Flutter
app, adding `pytest` fixtures with anonymised statement excerpts would make
refactoring much safer.
