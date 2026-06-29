# Audit 02 — Parsers

**Date:** 2026-06-29
**Scope:** `parsers/` — registry, `utils.py`, all bank parsers (HDFC, SBI, IDFC, Yes Bank) and summaries
**Module reference doc:** [`parsers/PARSERS.md`](../parsers/PARSERS.md)

---

## What the module is and why it exists

The front of the pipeline. It turns a password-protected bank statement (PDF or
Excel) into validated `Transaction` + `StatementSummary` objects. Pure read-only
extraction — no DB, no network, no mutation of the source file. A registry maps
`(bank, account_type)` → parser function, so adding a bank is a local change.

Overall quality is high: clear per-file docstrings documenting each statement's
layout, shared helpers factored into `utils.py`, consistent parser signatures, and
no security smells. Most findings are minor; one is a real latent correctness bug.

---

## Data flow

`cli.py` derives `(bank, account_type)` from the filename → `get_parser` /
`get_summary_parser` look up the function → parser opens the file (password from
`passwords.py` or `--password`) → extracts text/cells → line-oriented state
machine / column reads → builds validated model objects → returns to `cli.py`.

---

## Issues found

| # | Severity | Location | Issue |
|---|----------|----------|-------|
| 1 | **Medium-High (latent)** | `sbi/summary.py` | `previous_statement_dues` and `finance_charges` both read `amounts[8]`. Calibrated on a fully-paid statement (both 0); wrong on a statement with a balance or finance charge. |
| 2 | Low (correctness) | `idfc/savings.py` | Off-by-one in the statement-period scan: the param received `header_row - 1` then scanned `max_row - 1`, missing the row directly above the table. **Fixed.** |
| 3 | Low (fragility) | `idfc/summary.py` | Billing dates taken positionally as the first 3 dates in document order — any stray earlier date would shift them. Documented assumption; left as-is. |
| 4 | Low (consistency) | `idfc/summary.py` vs others | Used `finance_charges = 0.0` / `total_cashback or 0.0` for "not shown", where other banks use `None`. **Fixed** → now `None` everywhere. |
| 5 | Low (design) | `utils.parse_amount` | Strips a literal `C` (HDFC currency prefix) in a "shared" helper. Safe (only applied to numeric tokens) but bank-specific. Noted in `PARSERS.md`. |
| 6 | Info (dead assignment) | `hdfc/summary.py` | `_available_credit` was extracted from the grouped block then discarded. **Fixed** → now wired into `StatementSummary.available_credit`. |

---

## What changed

- **`idfc/savings.py`** — fixed the off-by-one period scan (#2): renamed the helper
  param `header_row → stop_row`, documented it scans every row above the table, and
  pass the real header row (fallback 21 → scans rows 1–20).
- **`sbi/summary.py`** — added an explicit in-code `KNOWN LIMITATION` comment on the
  shared `amounts[8]` mapping (#1), pointing here. **Behaviour unchanged** — the
  correct indices can't be determined without a statement that has non-zero values,
  which only you have.

Nothing else was changed. The parsers are well-written; over-consolidating the
per-bank amount regexes or rewriting the positional date logic would add regression
risk without a sample-statement test suite to catch breakage.

---

## Before / after

| | Before | After |
|--|--------|-------|
| IDFC savings period scan | Missed the row above the table (off-by-one) | Scans the full header block |
| SBI finance-charge bug | Silent | Flagged in code + audit for you to verify |
| Module docs | Per-file docstrings only | + `parsers/PARSERS.md` reference doc |

---

## Security verified

- Passwords never logged or written to disk; passed straight to `open_pdf` / `open_excel`.
- Statement files (`*.pdf`, `*.xlsx`) gitignored.
- No code execution on file contents — regex + openpyxl reads only. No `eval`, shell, or SQL.
- Error messages are generic and never echo statement contents.

---

## Verification performed

- `py_compile` on `parsers/__init__.py`, `utils.py`, and all bank parsers — clean.
- Registry resolves all 6 `(bank, account_type)` pairs; unknown bank raises
  `ValueError`; unknown summary returns `None`.
- Spot-checked `utils` classifiers: cashback %, payment subtype, UPI channel,
  Indian-format `C`-prefix amount — all correct.
- Confirmed every emitted `type` / `account_type` literal is within the model's
  validation sets, so the new model validation won't reject valid parser output.

---

## Action / decisions for you

1. **SBI summary (#1):** verify `previous_statement_dues` vs `finance_charges`
   indices against an SBI statement that has a non-zero previous balance or finance
   charge, then correct the two indices in `sbi/summary.py`. *(Still open — needs a
   sample statement only you have.)*
2. ~~IDFC `0.0` vs `None` (#4)~~ — **done**, standardized to `None`.
3. ~~HDFC available credit (#6)~~ — **done**, wired through.

---

## Technical debt remaining

- Summary parsers are positional/layout-dependent (inherent to scraping PDFs); they
  have no automated tests because that needs real statement fixtures. A small set of
  redacted sample files would let us lock parser behaviour with unit tests — the
  single highest-value follow-up for this module.
