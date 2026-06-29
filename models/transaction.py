from dataclasses import dataclass, asdict
from datetime import date, time
from typing import Optional

# Closed sets enforced at construction. Free-text fields (subtype, channel,
# category, description) are intentionally not constrained here — they vary by
# bank and evolve; the DB/app treat them as labels, not enums.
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
    cashback_percentage:  Optional[float] = None   # set only when subtype == 'cashback'
    channel:              str             = 'card'  # 'upi'|'net_banking'|'atm'|'nach'|'cheque'|'cash'|'card'|'transfer'|'n/a'
    category:             Optional[str]   = None   # e.g. 'food', 'travel', 'shopping' — assigned by user or future auto-categorisation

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
