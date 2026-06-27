from parsers.hdfc.creditcard import parse as hdfc_credit_card
from parsers.hdfc.summary import parse_summary as hdfc_credit_card_summary
from parsers.sbi.creditcard import parse as sbi_credit_card
from parsers.sbi.summary import parse_summary as sbi_credit_card_summary
from parsers.sbi.savings import parse as sbi_savings, parse_summary as sbi_savings_summary
from parsers.idfc.creditcard import parse as idfc_credit_card
from parsers.idfc.summary import parse_summary as idfc_credit_card_summary
from parsers.idfc.savings import parse as idfc_savings, parse_summary as idfc_savings_summary
from parsers.yesbank.creditcard import parse as yesbank_credit_card
from parsers.yesbank.summary import parse_summary as yesbank_credit_card_summary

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
        return None   # summary not available for this bank/type yet
    return SUMMARY_REGISTRY[key]
