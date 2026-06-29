# Parsers

Turns a bank statement file (password-protected PDF or Excel) into structured
Python objects: a `StatementSummary` and a list of `Transaction`. This is the
front of the pipeline — everything the data layer stores comes from here.

> Adding a bank = implement two functions and register them. Nothing else in the
> system needs to change. See *Adding a bank* below.

---

## Purpose & role

```
statement file ──parser──▶ StatementSummary + [Transaction] ──data layer──▶ DB
   (PDF/Excel)                  (models/)
```

Parsers are **pure read-only extractors**: open file → pull text/cells → match
patterns → build validated model objects → return. No DB access, no network, no
mutation of the source file. Each parser is independent and testable in isolation
with a single statement file.

---

## Layout

```
parsers/
  __init__.py        registry: (bank, account_type) → parser function
  utils.py           shared helpers (PDF/Excel I/O, amount/date/subtype/channel detection)
  hdfc/
    creditcard.py    parse(path, pwd) → [Transaction]
    summary.py       parse_summary(path, pwd) → StatementSummary
  sbi/
    creditcard.py, summary.py, savings.py
  idfc/
    creditcard.py, summary.py, savings.py
  yesbank/
    creditcard.py, summary.py
```

Every parser exposes the **same signature**:

```python
parse(path: str, password: str | None = None) -> list[Transaction]
parse_summary(path: str, password: str | None = None) -> StatementSummary
```

(For Excel savings files, `parse` and `parse_summary` live in the same `savings.py`.)

---

## The registry — `parsers/__init__.py`

Two dicts keyed by `(bank, account_type)`:

- `REGISTRY` → transaction parser (`parse`)
- `SUMMARY_REGISTRY` → summary parser (`parse_summary`)

```python
get_parser(bank, account_type)          # raises ValueError if unsupported
get_summary_parser(bank, account_type)  # returns None if no summary parser yet
```

The asymmetry is deliberate: a bank can have a transaction parser without a
summary parser. `cli.py` treats a missing summary as "print transactions but
don't save" (a statement row is required to save).

| Bank | credit_card | savings |
|------|:-----------:|:-------:|
| HDFC | PDF | — |
| SBI  | PDF | Excel |
| IDFC | PDF | Excel |
| Yes Bank (Kiwi) | PDF | — |

---

## Shared helpers — `parsers/utils.py`

| Helper | What it does |
|--------|--------------|
| `open_pdf(path, pwd)` | Open + authenticate a PDF (raises on missing/wrong password) |
| `extract_text(doc)` | Concatenate all page text |
| `open_excel(path, pwd)` | Open + decrypt (`msoffcrypto`) an `.xlsx`, `data_only=True` |
| `parse_excel_date(v)` | Excel cell → `date` (datetime/date/string forms) |
| `excel_cell_amount(v)` | Excel cell → positive `float` or `None` (treats 0/`-`/empty as None) |
| `find_excel_header_row(ws)` | Locate the transaction table header row |
| `parse_amount(s)` | Amount string → `float` (strips `C` prefix, commas, spaces) |
| `detect_emi_eligible(desc)` | `True` if description mentions EMI |
| `detect_subtype(desc, type)` | CC: purchase / cashback / payment / reversal (+ cashback %) |
| `detect_savings_subtype(desc, type)` | Savings: salary / interest / refund / emi / withdrawal / transfer |
| `detect_channel(desc, account_type)` | upi / net_banking / atm / nach / cheque / cash / card / transfer |
| `safe_get(lst, i)` | `lst[i]` or `None` |

**Note:** `parse_amount` strips a literal `C` (HDFC's currency prefix). It's only
ever applied to numeric tokens, so it's safe, but it's an HDFC-ism living in a
"shared" helper. Banks with a different prefix (IDFC `r`, Yes Bank `Rs.`) have
their own local amount parser inside their `summary.py`.

---

## How each parser works (pattern)

PDF transaction parsers are **line-oriented state machines**:

1. `extract_text` → split into stripped lines.
2. Walk lines; when a line matches the bank's `DATE_RE`, start a transaction.
3. Accumulate description lines until an amount line (`AMOUNT_RE`) or the next date.
4. The amount line carries the debit/credit indicator (`C`/`+`, `DR`/`CR`, `Dr`/`Cr`).
5. Build a `Transaction`; `detect_subtype` / `detect_channel` / `detect_emi_eligible`
   classify it.

Excel savings parsers find the header row, then read fixed columns
(`date | details | ref | debit | credit | balance`). SBI savings additionally
merges *continuation rows* (no date/amount) into the previous transaction's
description.

Summary parsers are bank-specific text scrapes — each statement lays out totals
differently (grouped label/value blocks, two-column left/right ordering, etc.).
The per-file docstrings document the exact observed layout.

---

## Inputs / outputs / dependencies

- **Input:** absolute file path + optional password. Password comes from
  `cli.py` (`--password` flag) or `passwords.py` (gitignored), keyed by
  `(bank, account_type)`.
- **Output:** validated `Transaction` / `StatementSummary` objects. Construction
  validates `type`, `account_type`, and non-negative `amount` (see `models/`), so
  a malformed parse fails fast rather than reaching the DB.
- **Dependencies:** `PyMuPDF` (fitz) for PDF, `openpyxl` + `msoffcrypto-tool` for
  Excel. No DB, no network.

---

## Security & privacy

- **Passwords** are never logged and never written to disk by parsers. They come
  from the gitignored `passwords.py` or the CLI flag and are passed straight to
  `open_pdf` / `open_excel`.
- **Statement files** (`*.pdf`, `*.xlsx`) are gitignored.
- **No code execution** on file contents — only regex and openpyxl reads. No
  `eval`, no shell, no SQL. Statement text cannot inject anything.
- Error messages are generic ("Incorrect password", "Could not locate header
  row") and never echo statement contents.

---

## Common mistakes when modifying

- **Don't change a bank's regex/index mapping without a real sample statement.**
  Summary parsers depend on the exact PDF text layout; an index that's right for a
  fully-paid statement can be wrong for one with a balance (see the SBI known
  limitation below).
- **Keep the signature identical** across parsers — the registry and `cli.py`
  rely on `(path, password)` in, `[Transaction]` / `StatementSummary` out.
- **Register both** the transaction parser and (if available) the summary parser
  in `__init__.py`. Forgetting the summary means imports won't save.
- **Emit only valid enum values** — `type ∈ {debit, credit}`,
  `account_type ∈ {credit_card, savings, loan}`, `amount ≥ 0`. The model now
  enforces this; a bad literal raises `ValueError` at parse time.
- **Filename drives routing** — `bank_accounttype_YYYYMMDD.ext`. The parser also
  hardcodes its own `bank`/`account_type`; keep them consistent with the filename.

---

## Known limitation (flagged, not auto-fixed)

`sbi/summary.py` maps **both** `previous_statement_dues` and `finance_charges` to
`amounts[8]`. It was calibrated against a fully-paid statement where both are 0
and indistinguishable. On a statement with a non-zero previous balance or finance
charge, these two fields will be wrong/equal. Re-derive the correct indices
against such a statement. Tracked in `audits/02_parsers.md`.

---

## Adding a bank

1. Create `parsers/<bank>/creditcard.py` (and/or `savings.py`) implementing
   `parse` (and `parse_summary`).
2. Reuse `utils.py` helpers; add a local amount parser only if the currency
   prefix differs.
3. Register in `parsers/__init__.py` (`REGISTRY` + `SUMMARY_REGISTRY`).
4. Add the password to `passwords.py` if the file is protected.
5. Test against a real statement before saving to the DB.

---

## Related modules

- `models/` — the `Transaction` / `StatementSummary` objects parsers build (+ validation).
- `cli.py` — resolves bank/type from filename, looks up the parser, runs it.
- `db/` — stores what parsers produce (see `db/DATA_LAYER.md`).
- `passwords.py` — gitignored `(bank, account_type) → password` map.
