from dataclasses import dataclass, asdict
from datetime import date, time
from typing import Optional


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

    def to_dict(self) -> dict:
        return asdict(self)
