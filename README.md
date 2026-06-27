# Personal Finance Tracker

A Python CLI tool that parses bank statements (PDF and Excel) into structured transaction data and stores them in a local SQLite database.

Built for personal/family use across multiple bank accounts and credit cards.

## Supported banks

| Bank | Account type | Format |
|------|-------------|--------|
| HDFC | Credit Card | PDF    |
| SBI  | Credit Card | PDF    |
| SBI  | Savings     | Excel  |
| IDFC | Credit Card | PDF    |
| IDFC | Savings     | Excel  |

## Setup

```bash
python -m venv financeproject
source financeproject/bin/activate        # Windows: financeproject\Scripts\activate
pip install -r requirements.txt
```

Create `passwords.py` in the project root (gitignored):

```python
PASSWORDS = {
    ('hdfc', 'creditcard'): 'your_password',
    ('sbi',  'creditcard'): 'your_password',
    ('sbi',  'savings'):    'your_password',
    ('idfc', 'creditcard'): 'your_password',
}
```

## Usage

Statement files must be named `bank_accounttype_date.ext`:

```bash
# Parse and display
python cli.py --file hdfc_creditcard_20260501.pdf
python cli.py --file sbi_savings_20260501.xlsx

# Parse and save to SQLite (skips silently if already imported)
python cli.py --file hdfc_creditcard_20260501.pdf --save

# Override password on the fly
python cli.py --file sbi_creditcard_20260501.pdf --password XXXX

# Dump output to JSON
python cli.py --file idfc_creditcard_20260501.pdf --out output.json

# Use a custom DB path
python cli.py --file hdfc_creditcard_20260501.pdf --save --db ~/finance.db
```

## Architecture

See [ARCHITECTURE.md](ARCHITECTURE.md) for a full deep-dive into the data flow,
parser system, DB schema, and how to add new bank parsers.

## Project structure

```
cli.py                  # Entry point
passwords.py            # (gitignored) Bank statement passwords
models/                 # Transaction and StatementSummary dataclasses
parsers/                # Bank-specific parsers + shared utilities
  utils.py              # Shared helpers (PDF/Excel open, amount parsing, channel detection)
  hdfc/                 # HDFC CC parser
  sbi/                  # SBI CC + savings parsers
  idfc/                 # IDFC CC + savings parsers
db/
  store.py              # Write: init, insert, duplicate check
  queries.py            # Read: monthly spend, by channel, by bank, recent transactions
```
