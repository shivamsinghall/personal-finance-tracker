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
