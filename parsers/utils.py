import io
import re
import fitz
import msoffcrypto
import openpyxl
from datetime import date, time as time_type


# -- PDF helpers -------------------------------------------------------------

def open_pdf(pdf_path: str, password: str | None) -> fitz.Document:
    doc = fitz.open(pdf_path)
    if not doc.needs_pass:
        return doc
    if password is None:
        raise ValueError("PDF is password-protected. Provide a password.")
    if not doc.authenticate(password):
        raise ValueError("Incorrect password.")
    return doc


def extract_text(doc: fitz.Document) -> str:
    return "".join(page.get_text() for page in doc)


# -- Excel helpers -----------------------------------------------------------

_EXCEL_DATE_FORMATS = ('%d-%b-%Y', '%d/%m/%Y', '%d-%m-%Y')


def parse_excel_date(v) -> 'date | None':
    """
    Parse an Excel cell value into a date.

    Handles three input types:
      - datetime object  : returned as .date()
      - date object      : returned as-is
      - string           : tried against _EXCEL_DATE_FORMATS in order

    Returns None if the value is missing or unparseable.
    """
    from datetime import datetime, date as date_type
    if v is None:
        return None
    if isinstance(v, datetime):
        return v.date()
    if isinstance(v, date_type):
        return v
    s = str(v).strip()
    for fmt in _EXCEL_DATE_FORMATS:
        try:
            return datetime.strptime(s, fmt).date()
        except ValueError:
            continue
    return None


def excel_cell_amount(v) -> 'float | None':
    """
    Parse an Excel cell value into a positive float, or None.

    Empty cells may contain None, '', '-', or 0 (bank fills the
    non-applicable side with zero). All of these return None.
    """
    if v is None or v == '' or v == '-':
        return None
    if isinstance(v, (int, float)):
        return float(v) if float(v) > 0 else None
    s = str(v).strip()
    if not s or s == '-':
        return None
    try:
        result = float(re.sub(r'[,\s]', '', s))
        return result if result > 0 else None
    except ValueError:
        return None


def find_excel_header_row(ws) -> 'int | None':
    """
    Find the 1-based row index of the transaction data header in a savings
    account Excel file.

    Looks for a row whose first cell contains 'date' (substring match, so
    'Date' and 'Trxn Date' both match) AND whose row text also contains
    'debit' and 'credit'. The two-condition check avoids false positives on
    date values in the metadata block at the top of the file.

    Returns None if no matching row is found.
    """
    for row in ws.iter_rows():
        first    = str(row[0].value or '').strip().lower()
        row_text = ' '.join(str(c.value or '').lower() for c in row)
        if 'date' in first and 'debit' in row_text and 'credit' in row_text:
            return row[0].row
    return None


def open_excel(path: str, password: str | None = None) -> openpyxl.Workbook:
    """
    Open an Excel workbook, decrypting it first if a password is provided.

    Args:
        path     : path to the .xlsx file
        password : decryption password, or None if unprotected

    Returns:
        openpyxl Workbook with data_only=True (formulas resolved to values).
    """
    if password:
        with open(path, 'rb') as f:
            office_file = msoffcrypto.OfficeFile(f)
            office_file.load_key(password=password)
            decrypted = io.BytesIO()
            office_file.decrypt(decrypted)
            decrypted.seek(0)
        return openpyxl.load_workbook(decrypted, data_only=True)
    return openpyxl.load_workbook(path, data_only=True)


# -- Amount parsing ----------------------------------------------------------

def parse_amount(s: str) -> float:
    """
    Parse an amount string to float.

    Handles:
      - Indian comma format : '1,87,000.00' -> 187000.0
      - HDFC C-prefix       : 'C1,234.56'   -> 1234.56
      - Whitespace          : ' 1,234.56 '  -> 1234.56
    """
    return float(re.sub(r'[C,\s]', '', s))


# -- EMI detection -----------------------------------------------------------

_EMI_RE = re.compile(r'\bEMI\b', re.IGNORECASE)


def detect_emi_eligible(description: str) -> bool:
    """
    Detect EMI eligibility from the transaction description.

    Catches patterns across banks:
      - 'NO COST EMI'  — merchant-labelled no-cost EMI
      - 'AMAZON EMI', 'FLIPKART EMI'  — marketplace EMI
      - Any description containing the word 'EMI'

    Note: HDFC also uses a standalone 'EMI' marker line in the PDF block
    (separate from the description). HDFC parsers check for that marker first
    and call this function as an additional safety net.
    """
    return bool(_EMI_RE.search(description))


# -- Subtype detection -------------------------------------------------------

_CASHBACK_RE = re.compile(r'^(\d+(?:\.\d+)?)%\s+', re.IGNORECASE)


def detect_credit_subtype(description: str) -> tuple[str, float | None]:
    """
    Shared credit entry subtype detection used across all CC parsers.

    Rules (in order):
      1. Description starts with 'N%' → cashback (e.g. '1% Swiggy CashBack')
      2. Description contains 'PAYMENT' → payment
      3. Anything else → reversal (merchant refund, bank verification, etc.)

    Returns:
        (subtype, cashback_percentage)
        cashback_percentage is only set for subtype='cashback'.
    """
    cb_match = _CASHBACK_RE.match(description)
    if cb_match:
        return 'cashback', float(cb_match.group(1))
    if 'PAYMENT' in description.upper():
        return 'payment', None
    return 'reversal', None


def detect_subtype(description: str, txn_type: str) -> tuple[str, float | None]:
    """
    Full subtype detection for both debit and credit entries.

    Returns:
        (subtype, cashback_percentage)
    """
    if txn_type == 'debit':
        return 'purchase', None
    return detect_credit_subtype(description)


def detect_channel(description: str, account_type: str = 'credit_card') -> str:
    """
    Detect the payment channel from the transaction description.

    Returns:
        'upi'         — UPI payment
        'net_banking' — NEFT / IMPS / RTGS transfer
        'atm'         — ATM cash withdrawal or deposit
        'nach'        — NACH / ACH / ECS auto-debit (EMI, insurance, etc.)
        'cheque'      — cheque / clearing
        'cash'        — cash deposit or withdrawal (non-ATM)
        'card'        — card swipe / online (default for credit_card)
        'transfer'    — unidentified (default for savings)
    """
    desc = description.upper()
    if 'UPI' in desc:
        return 'upi'
    if any(k in desc for k in ('NEFT', 'IMPS', 'RTGS')):
        return 'net_banking'
    if 'ATM' in desc:
        return 'atm'
    if any(k in desc for k in ('NACH', 'ACH', 'ECS')):
        return 'nach'
    if any(k in desc for k in ('CHQ', 'CHEQUE', 'CLG', 'CLEARING')):
        return 'cheque'
    if 'CASH' in desc:
        return 'cash'
    return 'card' if account_type == 'credit_card' else 'transfer'


# -- Safe list access --------------------------------------------------------

def safe_get(lst: list, index: int):
    """Return lst[index], or None if index is out of range."""
    try:
        return lst[index]
    except IndexError:
        return None


# -- Savings subtype detection -----------------------------------------------

def detect_savings_subtype(description: str, txn_type: str) -> tuple[str, float | None]:
    """
    Subtype detection for savings account transactions.

    Debit subtypes : 'emi' | 'withdrawal' | 'transfer'
    Credit subtypes: 'salary' | 'interest' | 'refund' | 'transfer'

    Returns:
        (subtype, cashback_percentage)  cashback_percentage is always None here.
    """
    desc = description.upper()
    if txn_type == 'credit':
        if any(k in desc for k in ('SALARY', '/SAL/', 'SAL/')):
            return 'salary', None
        if any(k in desc for k in ('INTEREST', 'INT CR', 'INT.')):
            return 'interest', None
        if 'REFUND' in desc:
            return 'refund', None
        return 'transfer', None
    else:
        if any(k in desc for k in ('LOAN', 'EMI', 'NACH', 'ACH', 'ECS')):
            return 'emi', None
        if 'ATM' in desc:
            return 'withdrawal', None
        return 'transfer', None
