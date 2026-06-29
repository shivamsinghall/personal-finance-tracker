"""
db/_common.py — shared helpers for the persistence layer

Single source of truth for things that both the SQLite write layer
(store.py), the SQLite read layer (queries.py), and the Supabase write
layer (supabase_store.py) would otherwise each redefine:

    DEFAULT_DB       where the local SQLite file lives
    get_connection() a configured sqlite3 connection
    to_iso()         date/time/None → ISO string for storage

Keeping these here means a change to the DB location or the date format
happens in exactly one place.
"""

import sqlite3
from pathlib import Path
from typing import Optional

# The local SQLite database lives in the project root (one level above db/).
DEFAULT_DB = Path(__file__).parent.parent / "finance.db"


def get_connection(db_path: Path = DEFAULT_DB, *, foreign_keys: bool = True) -> sqlite3.Connection:
    """
    Open a SQLite connection with row access by column name.

    foreign_keys defaults to True so writes enforce the
    transactions → statement_summaries reference. Read-only callers can
    pass foreign_keys=False; it makes no functional difference for SELECTs.
    """
    conn = sqlite3.connect(db_path)
    conn.row_factory = sqlite3.Row
    if foreign_keys:
        conn.execute("PRAGMA foreign_keys = ON")
    return conn


def to_iso(value) -> Optional[str]:
    """Convert a date/time (or None) to an ISO string for storage; None passes through."""
    return str(value) if value is not None else None
