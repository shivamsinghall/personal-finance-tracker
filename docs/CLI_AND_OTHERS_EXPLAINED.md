# CLI & Other Components - Deep Dive

> **File location:** Project root and supporting files — The command-line entry point and auxiliary modules

This document covers the Python CLI, supporting files, and architectural concepts tying everything together.

---

## `cli.py` — The Command-Line Entry Point

### Purpose

The main orchestrator:
1. Accepts a statement file (PDF or Excel)
2. Derives bank and account type from filename
3. Looks up the appropriate parser
4. Parses the file
5. Saves to SQLite or Supabase

### Design

```
filename: hdfc_creditcard_20260515.pdf
    ↓
Extract: bank='hdfc', type='creditcard'
    ↓
get_parser('hdfc', 'creditcard')
    ↓
Parse PDF → [Transaction, StatementSummary]
    ↓
Validate (checks happen in __post_init__)
    ↓
Save to DB (or print if --backend not specified)
```

### Filename Convention (Mandatory)

```
<bank>_<accounttype>_YYYYMMDD.<ext>
```

Examples:
- `hdfc_creditcard_20260515.pdf`
- `sbi_savings_20260430.xlsx`
- `idfc_creditcard_20260601.pdf`

**Why strict format?** The filename is the primary signal for which parser to use. No guessing, no config files. Enforces consistency across users.

### Usage Examples

```bash
# Print transactions to stdout
python cli.py --file hdfc_creditcard_20260515.pdf

# Provide password via flag
python cli.py --file hdfc_creditcard_20260515.pdf --password mypassword

# Save to SQLite (default)
python cli.py --file hdfc_creditcard_20260515.pdf --save

# Save to Supabase
python cli.py --file hdfc_creditcard_20260515.pdf --save --backend supabase
```

### Entry Point Structure

```python
if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Parse bank statements')
    parser.add_argument('--file', required=True, help='Statement file path')
    parser.add_argument('--password', help='PDF password (optional)')
    parser.add_argument('--save', action='store_true', help='Save to database')
    parser.add_argument('--backend', choices=['sqlite', 'supabase'], default='sqlite')
    
    args = parser.parse_args()
    
    # 1. Derive bank and type from filename
    bank, account_type = parse_filename(args.file)
    
    # 2. Load password from passwords.py if not provided
    password = args.password or get_password(bank, account_type)
    
    # 3. Get parser
    parser_fn = get_parser(bank, account_type)
    summary_parser_fn = get_summary_parser(bank, account_type)
    
    # 4. Parse
    transactions = parser_fn(args.file, password)
    summary = summary_parser_fn(args.file, password) if summary_parser_fn else None
    
    # 5. Print or save
    if args.save and summary:
        if args.backend == 'supabase':
            from db import supabase_store
            backend = supabase_store
        else:
            from db import store
            backend = store
        
        source_file = str(Path(args.file).resolve())
        
        if backend.already_imported(source_file):
            print(f"Already imported: {source_file}")
        else:
            sid = backend.insert_statement(summary, source_file)
            count = backend.insert_transactions(transactions, sid)
            print(f"Imported {count} transactions")
    else:
        # Print to stdout
        for txn in transactions:
            print(f"{txn.date} {txn.amount} {txn.description}")
```

### Error Handling

**Validation happens at model construction:**
```python
try:
    txn = Transaction(
        date=...,
        amount=-100,  # ❌ Invalid
        ...
    )
except ValueError as e:
    print(f"Validation error: {e}")
    sys.exit(1)
```

**Parser exceptions bubble up:**
```python
try:
    transactions = parser_fn(args.file, password)
except ValueError as e:
    print(f"Parser error: {e}")  # e.g., "PDF is password-protected"
    sys.exit(1)
```

---

## `query.py` — CLI Query Tool

### Purpose

Read-only CLI for querying the local SQLite database. Used for exploring data, debugging, or analytics.

### Examples

```bash
# Monthly spending for May 2026
python query.py --month 2026-05

# Spending by channel (debit only)
python query.py --by-channel

# Spending by bank for the year
python query.py --by-bank --year 2026

# Recent transactions
python query.py --recent --limit 50
```

### Typical Output

```
$ python query.py --by-bank --month 2026-05

Bank         | Type        | Count | Total
-------------|-------------|-------|----------
hdfc         | credit_card |   23  | 12,450.50
sbi          | savings     |    2  |  1,500.00
idfc         | credit_card |    8  |  3,200.00
```

### Common Queries

#### Monthly Spend (with delta)
```python
# May 2026
may_spend = queries.monthly_spend(2026, 5)

# April 2026
april_spend = queries.monthly_spend(2026, 4)

# Calculate delta
may_total = sum(row['total'] for row in may_spend if row['type'] == 'debit')
april_total = sum(row['total'] for row in april_spend if row['type'] == 'debit')
delta_pct = (may_total - april_total) / april_total * 100
print(f"Spending up {delta_pct:.1f}% vs previous month")
```

#### Top Spending Categories
```python
spend_by_channel = queries.spend_by_channel()
for row in sorted(spend_by_channel, key=lambda r: r['total'], reverse=True):
    print(f"{row['channel']}: ₹{row['total']:.2f}")
```

#### Recent Transactions for a Bank
```python
recent = queries.recent_transactions(limit=20, bank='hdfc')
for txn in recent:
    print(f"{txn['date']} | {txn['amount']:>8.2f} | {txn['description']}")
```

---

## `passwords.py` — Gitignored Secrets

### Purpose

Stores bank statement passwords by `(bank, account_type)` key.

### Format

```python
# passwords.py (GITIGNORED — never commit)
PASSWORDS = {
    ('hdfc', 'creditcard'): 'your_hdfc_password_here',
    ('sbi', 'creditcard'): 'your_sbi_password_here',
    ('sbi', 'savings'): 'your_sbi_savings_password_here',
    ('idfc', 'creditcard'): 'your_idfc_password_here',
}
```

### Usage

```python
from passwords import PASSWORDS

def get_password(bank, account_type):
    return PASSWORDS.get((bank, account_type))

# In cli.py:
password = args.password or get_password(bank, account_type)
```

### Security

1. **Gitignored** — Never committed to repo
2. **Local only** — Passwords never sent to Supabase or shared
3. **Optional** — Can provide via `--password` flag instead
4. **Not logged** — Passwords are not printed or logged

---

## `requirements.txt` — Python Dependencies

### Dependencies

```
PyMuPDF==1.23.8          # PDF parsing (fitz)
openpyxl==3.10.1         # Excel reading
msoffcrypto-tool==4.12.0 # Excel decryption
supabase==2.0.3          # Supabase client
python-dotenv==1.0.0     # Load .env file
```

### Why Each?

| Package | Purpose |
|---------|---------|
| PyMuPDF (fitz) | Extract text from password-protected PDFs |
| openpyxl | Read Excel files with formulas |
| msoffcrypto-tool | Decrypt password-protected Excel files |
| supabase | Python client for Supabase (auth + database) |
| python-dotenv | Load `SUPABASE_*` env vars from `.env` file |

### Installation

```bash
python -m venv financeproject
source financeproject/bin/activate
pip install -r requirements.txt
```

---

## `.env` File — Environment Configuration

### Purpose

Stores secrets and configuration that shouldn't be committed.

### Format

```env
# Supabase configuration (.env, GITIGNORED)
SUPABASE_URL=https://uyehbdhjtxihqyfogibd.supabase.co
SUPABASE_SERVICE_KEY=eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...
SUPABASE_USER_ID=550e8400-e29b-41d4-a716-446655440000
```

### Loading

```python
# In cli.py
from dotenv import load_dotenv
import os

load_dotenv()  # Load .env file into os.environ

url = os.environ.get('SUPABASE_URL')
key = os.environ.get('SUPABASE_SERVICE_KEY')
user_id = os.environ.get('SUPABASE_USER_ID')
```

### Keys

**SUPABASE_URL**
- Project URL from Supabase Dashboard → Settings → API
- Format: `https://[project-ref].supabase.co`

**SUPABASE_SERVICE_KEY**
- Service role key (bypasses RLS)
- Found in Supabase Dashboard → Settings → API → Service role (secret)
- **Keep secret** — only in `.env`, never in code

**SUPABASE_USER_ID**
- UUID of the user account to import data for
- Find in Supabase Dashboard → Authentication → Users
- Example: `550e8400-e29b-41d4-a716-446655440000`

---

## Database Migrations

### Purpose

Evolve the Supabase schema over time without losing data.

### Files

```
migrations/
  001_accounts_and_txn_enrichment.sql  # Add accounts table + enrichment columns
  002_unique_constraints.sql           # Add UNIQUE constraints for import dedup
  003_check_constraints.sql            # Add optional CHECK constraints
```

### Applying Migrations

**In Supabase SQL Editor (dashboard):**
1. Open project → SQL Editor
2. Paste content of each migration file
3. Run them in order: 001 → 002 → 003

**They're idempotent:**
```sql
CREATE TABLE IF NOT EXISTS accounts (...)  -- Skipped if exists
ALTER TABLE ... ADD CONSTRAINT ... NOT DEFERRABLE INITIALLY IMMEDIATE;  -- Skipped if exists
```

Safe to run repeatedly.

### Example: Migration 001

```sql
-- Create accounts table
CREATE TABLE accounts (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id         UUID NOT NULL REFERENCES auth.users(id),
    bank            TEXT NOT NULL,
    account_type    TEXT NOT NULL,
    nickname        TEXT,
    last_four       TEXT,
    credit_limit    REAL,
    due_date_day    INTEGER,
    current_balance REAL,
    is_active       BOOLEAN NOT NULL DEFAULT true,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Enable RLS
ALTER TABLE accounts ENABLE ROW LEVEL SECURITY;

-- RLS policy: users can only see their own accounts
CREATE POLICY "users can see own accounts" ON accounts
    FOR SELECT USING (auth.uid() = user_id);

-- Add enrichment columns to transactions
ALTER TABLE transactions ADD COLUMN merchant TEXT;
ALTER TABLE transactions ADD COLUMN is_reversed BOOLEAN DEFAULT false;
ALTER TABLE transactions ADD COLUMN tags TEXT[];
```

### Constraints (Migration 002)

```sql
-- Unique constraint for account upsert
ALTER TABLE accounts ADD CONSTRAINT unique_user_bank_type
    UNIQUE(user_id, bank, account_type);

-- Unique constraint for statement dedup (per user)
ALTER TABLE statement_summaries ADD CONSTRAINT unique_user_source_file
    UNIQUE(user_id, source_file);
```

### Check Constraints (Migration 003, Optional)

```sql
-- Server-side validation
ALTER TABLE transactions ADD CONSTRAINT check_type
    CHECK (type IN ('debit', 'credit'));

ALTER TABLE statement_summaries ADD CONSTRAINT check_account_type
    CHECK (account_type IN ('credit_card', 'savings', 'loan'));
```

---

## Architecture Decisions & Trade-Offs

### Decision 1: Filename-Driven Parser Selection

**Why not a config file?**
- Config file = another thing to manage, version, distribute
- Filename is immediate feedback ("wrong filename?" vs parsing error)
- Enforces consistency (same format across users)

**Why not let users specify bank/type?**
```bash
# ❌ Flexible but error-prone
python cli.py --file statement.pdf --bank hdfc --type creditcard

# ✅ Self-evident from filename
python cli.py --file hdfc_creditcard_20260515.pdf
```

### Decision 2: Dual SQLite + Supabase Backends

**Why not just Supabase?**
- Local SQLite for development (no network required)
- Can query locally without Supabase
- Debugging easier (can inspect DB directly)
- No lock-in on Supabase

**Why not just SQLite?**
- Single-user (no auth)
- No RLS (can't share read views safely)
- No mobile-friendly (flutter app needs Supabase)

**Solution:** Swap backend with a CLI flag. Same interface, different persistence.

### Decision 3: Client-Side Aggregation

**Why not aggregate in Supabase?**
```sql
-- Could be done server-side
SELECT bank, SUM(amount) as total
FROM transactions
WHERE user_id = '...' AND date BETWEEN ... AND ...
GROUP BY bank
```

**Why we don't:**
- Network latency (already fetched transactions)
- Supabase bandwidth cost (sum locally)
- Simpler logic (app already has data)

### Decision 4: Validation at Model Construction

**Why validate in `__post_init__` instead of parser?**
- Single source of truth (model defines valid data)
- Applies to all parsers (one HDFC parser update fixes all banks)
- Applies to all sources (API, manual insert, etc.)
- Parser doesn't need to know validation rules

---

## Testing Approach

### Unit Tests: Parsers

Test each bank's parser with real statement files:

```python
def test_hdfc_credit_card_parser():
    txns = parse('tests/statements/hdfc_creditcard_20260515.pdf', password='test123')
    
    assert len(txns) > 0
    assert all(isinstance(t, Transaction) for t in txns)
    assert all(t.type in ['debit', 'credit'] for t in txns)
    assert all(t.amount > 0 for t in txns)
    assert all(t.bank == 'hdfc' for t in txns)
```

### Integration Tests: End-to-End

Test parser → model → database:

```python
def test_import_to_sqlite():
    db_path = 'test_finance.db'
    
    # Initialize DB
    store.init_db(db_path)
    
    # Parse and save
    txns = hdfc_parse('tests/statements/hdfc_creditcard_20260515.pdf', 'test123')
    summary = hdfc_parse_summary('tests/statements/hdfc_creditcard_20260515.pdf', 'test123')
    
    sid = store.insert_statement(summary, 'tests/statements/hdfc_creditcard_20260515.pdf', db_path)
    count = store.insert_transactions(txns, sid, db_path)
    
    # Verify
    assert count == len(txns)
    assert store.already_imported('tests/statements/hdfc_creditcard_20260515.pdf', db_path)
    
    # Query
    recent = queries.recent_transactions(limit=20, db_path=db_path)
    assert len(recent) > 0
```

### Manual Testing

```bash
# Parse and print
python cli.py --file tests/statements/hdfc_creditcard_20260515.pdf

# Save to test DB
python cli.py --file tests/statements/hdfc_creditcard_20260515.pdf --save

# Query
python query.py --recent --limit 10
```

---

## Deployment Checklist (Future)

For when this is ready for production:

- [ ] Email confirmation enabled in Supabase
- [ ] Deep linking configured (for password reset)
- [ ] Social auth setup (Google, Apple)
- [ ] App signing certificates (iOS, Android)
- [ ] Privacy policy written
- [ ] Terms of service written
- [ ] Supabase backups scheduled
- [ ] Error tracking (Sentry / Rollbar)
- [ ] Analytics setup
- [ ] Rate limiting on APIs
- [ ] Audit logging for data access
- [ ] Security audit (penetration testing)
- [ ] Load testing for Supabase queries

---

## Summary Table

| Component | Purpose | Technology | Status |
|-----------|---------|-----------|--------|
| `cli.py` | Parse and import statements | argparse, parsers | ✅ Complete |
| `query.py` | Local data querying | sqlite3 | ✅ Complete |
| `passwords.py` | Store secrets | (plain Python) | ✅ Complete |
| `requirements.txt` | Dependency management | pip | ✅ Complete |
| `.env` | Runtime configuration | python-dotenv | ✅ Complete |
| Migrations | Schema evolution | SQL | ✅ Complete |

**Frontend:** Flutter app (Sage)  
**Backend:** Supabase (Postgres + auth)  
**Local:** SQLite  
**Import:** Python CLI (this project)

All parts work together to form a complete personal finance tracking system.
