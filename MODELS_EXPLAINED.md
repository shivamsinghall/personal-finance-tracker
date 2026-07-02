# Models Layer - Deep Dive

> **File location:** `models/` — Python dataclasses that represent structured financial data

This document explains the data models that form the contract between the parser layer and the persistence layer.

---

## Overview

The models layer consists of two dataclasses:
1. **`Transaction`** — a single financial transaction (purchase, payment, cashback, etc.)
2. **`StatementSummary`** — aggregate data from a bank statement (totals, dates, limits)

These are **pure data containers** with validation logic. They know nothing about parsing or storage — the parser builds them, the DB stores them.

```
PDF/Excel ──parser builds──▶ Transaction + StatementSummary ──db stores──▶ SQLite / Supabase
```

---

## `models/transaction.py` — Transaction Dataclass

### Purpose

Represents a single row in a bank statement: a debit, credit, or reversal.

### Full Code Breakdown

```python
from dataclasses import dataclass, asdict
from datetime import date, time
from typing import Optional

# Closed sets enforced at construction
VALID_TYPES = {"debit", "credit"}
VALID_ACCOUNT_TYPES = {"credit_card", "savings", "loan"}

@dataclass
class Transaction:
    date:                 date
    time:                 time
    description:          str
    amount:               float
    type:                 str             # 'debit' | 'credit'
    bank:                 str             # 'hdfc' | 'icici' | 'sbi' | 'idfc' | 'pnb'
    account_type:         str             # 'credit_card' | 'savings'
    subtype:              str             # 'purchase' | 'cashback' | 'reversal' | 'payment'
    emi_eligible:         bool            = False
    cashback_percentage:  Optional[float] = None   
    channel:              str             = 'card'  
    category:             Optional[str]   = None   

    def __post_init__(self):
        # Fail fast on bad parser output rather than writing junk to the DB.
        if self.type not in VALID_TYPES:
            raise ValueError(f"Transaction.type must be one of {VALID_TYPES}, got {self.type!r}")
        if self.account_type not in VALID_ACCOUNT_TYPES:
            raise ValueError(
                f"Transaction.account_type must be one of {VALID_ACCOUNT_TYPES}, got {self.account_type!r}"
            )
        if self.amount < 0:
            # Sign is carried by `type` (debit/credit); amounts are always positive.
            raise ValueError(f"Transaction.amount must be non-negative, got {self.amount}")

    def to_dict(self) -> dict:
        return asdict(self)
```

### Field Explanations

#### Required Fields

| Field | Type | Example | Purpose |
|-------|------|---------|---------|
| `date` | `date` | `2026-05-15` | Transaction date |
| `time` | `time` | `14:32:00` | Transaction time (not always available) |
| `description` | `str` | `"SWIGGY UPI PAYMENT"` | What the transaction was for (from bank statement) |
| `amount` | `float` | `245.50` | Positive amount; sign is in `type` field |
| `type` | `str` | `"debit"` or `"credit"` | Direction of money (enum: debit/credit) |
| `bank` | `str` | `"hdfc"`, `"sbi"`, `"idfc"` | Which bank (lowercase, hardcoded in parser) |
| `account_type` | `str` | `"credit_card"` or `"savings"` | Account type (enum: credit_card/savings/loan) |
| `subtype` | `str` | `"purchase"`, `"cashback"`, `"payment"` | Refined classification (varies by bank) |

#### Optional Fields with Defaults

| Field | Type | Default | Purpose |
|-------|------|---------|---------|
| `emi_eligible` | `bool` | `False` | Can this purchase be converted to EMI? |
| `cashback_percentage` | `Optional[float]` | `None` | If subtype="cashback", the % value (e.g., `1.5`) |
| `channel` | `str` | `'card'` | Payment method (upi/net_banking/atm/nach/cheque/cash/card/transfer/n/a) |
| `category` | `Optional[str]` | `None` | User-assigned or auto-categorized (e.g., 'food', 'travel', 'shopping') |

### Design Decisions

#### 1. **Amount is always positive; sign lives in `type`**
```python
if self.amount < 0:
    raise ValueError(f"Transaction.amount must be non-negative, got {self.amount}")
```

**Why?** Bank statements list amounts positively and carry the sign separately (`DR`/`CR`, `Debit`/`Credit`). Storing it this way:
- Matches the raw statement (no sign ambiguity)
- Makes reporting easier ("sum amount where type='debit'")
- Avoids errors like accidentally treating a negative as a different transaction type

**Not this:** `amount = -250.00, type = "purchase"` ❌  
**Instead:** `amount = 250.00, type = "debit", subtype = "purchase"` ✅

#### 2. **`subtype` is freeform, not an enum**
The comment says it all:
```python
# Closed sets enforced at construction. Free-text fields (subtype, channel,
# category, description) are intentionally not constrained here — they vary by
# bank and evolve.
```

- **Credit card subtypes** can be: purchase, cashback, payment, reversal, adjustment, interest, etc.
- **Savings subtypes** can be: salary, interest, refund, transfer, loan_disbursement, etc.
- Banks label these differently; parsers emit what they see; the app treats them as labels.

**Future:** Once users have stable workflows, a `subtypes` table can enforce consistency. For now, flexibility wins.

#### 3. **`channel` detection is heuristic**
The parser's `detect_channel()` scans the description for keywords:
- `'UPI'` → upi
- `'NEFT'`, `'IMPS'`, `'RTGS'` → net_banking
- `'ATM'` → atm
- Etc.

**Why?** The bank doesn't always label the channel; it's inferred from merchant details or transaction text.

#### 4. **`emi_eligible` is a boolean flag**
```python
emi_eligible: bool = False
```

For credit card purchases, banks often mark which purchases are EMI-eligible (e.g., amounts > ₹5000). This flag helps the UI suggest EMI conversions.

#### 5. **`cashback_percentage` only for cashback subtypes**
```python
cashback_percentage: Optional[float] = None
```

The rule: if `subtype == "cashback"`, this field is set (e.g., `1.5`). Otherwise, it's `None`. This is enforced by the parser, not here.

### Validation (`__post_init__`)

The dataclass validates on construction:

```python
def __post_init__(self):
```

This runs automatically when a `Transaction` is created. If validation fails, a `ValueError` is raised **before the object exists**. This means:

1. **Parsers can't build invalid transactions** — a typo in bank/type bubbles up immediately.
2. **The DB never receives garbage** — no silent invalid rows.
3. **Debugging is easy** — the error appears in the CLI, with a clear message.

**Example:**
```python
# This will raise ValueError immediately:
txn = Transaction(
    date=date(2026, 5, 15),
    time=time(14, 32),
    description="TEST",
    amount=100.0,
    type="debit",
    bank="hdfc",
    account_type="credit_card",
    subtype="purchase",
    # ... but if bank was misspelled:
    bank="hdfc_fake"  # ❌ ValueError: 'credit_card' not in VALID_ACCOUNT_TYPES
)
```

### The `to_dict()` Method

```python
def to_dict(self) -> dict:
    return asdict(self)
```

Converts the dataclass to a plain dict. Used by:
- Tests (easier to assert on dicts)
- Serialization (JSON export)
- DB writes (row dict → SQL parameters)

---

## `models/statement_summary.py` — StatementSummary Dataclass

### Purpose

Represents the meta-data from a bank statement (credit limits, due dates, totals, rewards).

### Full Code Breakdown

```python
from dataclasses import dataclass, asdict
from datetime import date
from typing import Optional

VALID_ACCOUNT_TYPES = {"credit_card", "savings", "loan"}

@dataclass
class StatementSummary:
    bank:                      str
    account_type:              str              # 'credit_card' | 'savings'
    billing_period_start:      Optional[date]
    billing_period_end:        Optional[date]
    statement_date:            Optional[date]
    payment_due_date:          Optional[date]
    total_amount_due:          Optional[float]  # TAD
    minimum_amount_due:        Optional[float]  # MAD
    credit_limit:              Optional[float]
    available_credit:          Optional[float]
    previous_statement_dues:   Optional[float]
    payments_credits_received: Optional[float]
    finance_charges:           Optional[float]
    total_cashback:            Optional[float]
    reward_points:             Optional[int]   = None
    closing_balance:           Optional[float] = None

    def __post_init__(self):
        if self.account_type not in VALID_ACCOUNT_TYPES:
            raise ValueError(
                f"StatementSummary.account_type must be one of {VALID_ACCOUNT_TYPES}, got {self.account_type!r}"
            )

    def to_dict(self) -> dict:
        return asdict(self)
```

### Field Explanations

#### Required Fields

| Field | Type | Purpose |
|-------|------|---------|
| `bank` | `str` | 'hdfc', 'sbi', 'idfc', etc. (hardcoded in parser) |
| `account_type` | `str` | 'credit_card' or 'savings' (drives subtype detection) |

#### Billing & Period Dates (for CC)

| Field | Type | Purpose |
|-------|------|---------|
| `billing_period_start` | `Optional[date]` | Start of the billing cycle (e.g., May 15 – Jun 14) |
| `billing_period_end` | `Optional[date]` | End of the billing cycle |
| `statement_date` | `Optional[date]` | Date the statement was generated |
| `payment_due_date` | `Optional[date]` | Last day to pay without late fee |

#### Credit Card Totals

| Field | Type | Purpose |
|-------|------|---------|
| `total_amount_due` | `Optional[float]` | **TAD** — full balance at statement date |
| `minimum_amount_due` | `Optional[float]` | **MAD** — minimum payment to avoid late fee |
| `credit_limit` | `Optional[float]` | Card's total credit limit |
| `available_credit` | `Optional[float]` | Remaining credit (limit − used) |

#### Credit Card History

| Field | Type | Purpose |
|-------|------|---------|
| `previous_statement_dues` | `Optional[float]` | Amount owed from last cycle (not yet paid) |
| `payments_credits_received` | `Optional[float]` | Total paid/credited in this cycle |
| `finance_charges` | `Optional[float]` | Interest / late fees in this cycle |

#### Rewards & Closing

| Field | Type | Purpose |
|-------|------|---------|
| `total_cashback` | `Optional[float]` | Cumulative cashback earned this cycle |
| `reward_points` | `Optional[int]` | Reward points (if bank offers them) |
| `closing_balance` | `Optional[float]` | Final balance (savings accounts mainly) |

### Design Decisions

#### 1. **Almost all fields are `Optional`**
```python
billing_period_start: Optional[date]
```

**Why?** Not all banks include all fields on every statement. Savings statements don't have `credit_limit` or `payment_due_date`. Some banks omit `previous_statement_dues`. By making fields optional:
- Parsers don't crash if a field is missing
- Incomplete data still gets stored
- The app can gracefully handle missing fields (e.g., "Credit limit: —" instead of erroring)

#### 2. **Only `bank` and `account_type` are required**
These two fields **uniquely identify the account** in the `accounts` table (see `migrations/001`):
```sql
UNIQUE(user_id, bank, account_type)
```

Even a statement without totals can establish "I have an HDFC credit card account."

#### 3. **Validation is minimal**
Only `account_type` is checked:
```python
def __post_init__(self):
    if self.account_type not in VALID_ACCOUNT_TYPES:
        raise ValueError(...)
```

**Why not validate other fields?** Because they're optional and bank-specific:
- `total_amount_due` could be `0` (valid; card paid off)
- `credit_limit` could be `None` for a savings account
- Strict validation would force parsers to guess or default values

#### 4. **Separate from Transaction; one row per import**
```
╔════════════════════════════════════════════════════════════════════════════╗
║ Statement Summary (once per PDF imported)                                  ║
║ ┌────────────────────────────────────────────────────────────────────────┐ ║
║ │ HDFC Credit Card | Billing May 15 – Jun 14 | TAD: ₹45,230 | MAD: ₹500 │ ║
║ └────────────────────────────────────────────────────────────────────────┘ ║
║                                    ▼                                        ║
║ Transactions (many rows per statement)                                      ║
║ ┌────────────────────────────────────────────────────────────────────────┐ ║
║ │ Jun 2  | Swiggy Food | ₹245 | debit | channel: upi                    │ ║
║ │ Jun 3  | 1% Cashback | ₹2.45 | credit | subtype: cashback             │ ║
║ │ Jun 5  | Salary      | ₹1,50,000 | credit | [if linked savings acct] │ ║
║ │ ...                                                                    │ ║
║ └────────────────────────────────────────────────────────────────────────┘ ║
╚════════════════════════════════════════════════════════════════════════════╝
```

### Relationship to Transaction

- **1:N** — A `StatementSummary` row → multiple `Transaction` rows
- **Data flow:** Parser emits both at once, then `cli.py`:
  1. Saves the summary (gets an ID)
  2. Saves transactions with that ID as foreign key
- **In the DB:** `transactions.statement_id` references `statement_summaries.id`

---

## Common Mistakes & Gotchas

### 1. **Assuming `time` is always valid**
Some banks (e.g., SBI savings) don't include transaction times. The parser may set `time = time(0, 0)` (midnight). Check before using in sorting.

### 2. **Confusing `type` and `subtype`**
- `type` is binary: debit or credit (the sign)
- `subtype` is semantic: purchase, payment, cashback, etc. (what happened)

```python
# Correct:
Transaction(..., type="credit", subtype="cashback", ...)

# Wrong (contradictory):
Transaction(..., type="debit", subtype="cashback", ...)  # ❌ No, cashback is a credit
```

### 3. **Assuming `cashback_percentage` is set**
Only set if `subtype == "cashback"`:
```python
if txn.subtype == "cashback" and txn.cashback_percentage:
    earned = txn.amount * txn.cashback_percentage / 100
```

### 4. **Forgetting validation happens at construction**
A `ValueError` during parser construction means the statement was **not saved**:
```python
txn = Transaction(
    date=...,
    amount=-100.0,  # ❌ Negative!
    # ... ValueError raised BEFORE txn exists
)
# This line never runs; txn was never created.
```

### 5. **Storing bank name as-is vs. normalized**
The `bank` field is **lowercase**, hardcoded in the parser:
```python
# hdfc/creditcard.py
bank = "hdfc"  # always lowercase

# When saved:
transaction = Transaction(..., bank="hdfc", ...)
```

The filename drives the parser selection; the parser hardcodes the bank name. Keep them consistent.

---

## Integration Points

### Parsers → Models
- Parsers build `Transaction` and `StatementSummary` objects
- Validation failures raise `ValueError` and stop the import

### Models → Data Layer
- `db/store.py` (SQLite) calls `.to_dict()` or reads fields directly
- `db/supabase_store.py` does the same, with field name remapping (`cashback_percentage` → `cashback_pct`)

### Models → Queries
- Not used directly; data is already in the DB as rows
- Queries return `list[dict]` with the same field names

---

## Future Enhancements

1. **`categories` table** — once users have custom categories, replace the freeform `category` with a foreign key
2. **`subtypes` table** — enforce consistent subtypes across all banks
3. **`merchant` field** — enrichment column (cleaned merchant name; see `migrations/001`)
4. **Tags / notes** — user-added context (`migrations/001` adds them)
5. **Validation rules** — stricter checks on edge cases (e.g., `total_amount_due ≥ minimum_amount_due`)

---

## Summary

| Aspect | Transaction | StatementSummary |
|--------|-------------|------------------|
| **Represents** | One transaction row | Metadata from one statement |
| **Count per statement** | Many (10–100+) | One |
| **Validation** | `type`, `account_type`, amount ≥ 0 | `account_type` only |
| **Unique by** | (date, description, amount, type) [not enforced] | (user_id, bank, account_type, billing_period_end) |
| **Optional fields** | Few (mostly required) | Many (bank-specific) |
| **DB schema** | `transactions` table | `statement_summaries` table |

Both are **immutable** once constructed — the dataclass decorator doesn't freeze them, but the design assumes they're not modified after creation. Store them as-is; the app/DB handle updates if needed.
