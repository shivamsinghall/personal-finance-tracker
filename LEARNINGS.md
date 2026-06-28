# Project Learnings — Personal Finance Tracker

A running log of concepts encountered while building this project.
Useful for deeper reading and weekly review.

---

## Python

### Language features used
- **Dataclasses** (`@dataclass`) — auto-generate `__init__`, `__repr__` etc. from field definitions. Cleaner than plain classes for data containers.
- **Type hints** — `str | None`, `Optional[float]`, `list[Transaction]`. Make function signatures self-documenting and catch bugs early.
- **f-strings** — modern Python string formatting: `f"₹{amount:,.2f}"`.
- **`re` module** — regular expressions for matching date/amount patterns in raw PDF text. Key functions: `re.compile`, `.match()`, `.search()`, `.sub()`, `.IGNORECASE`.
- **`argparse`** — standard library CLI argument parsing. Subparsers for multi-command CLIs.
- **`pathlib.Path`** — modern file path handling. Safer than string concatenation.
- **`io.BytesIO`** — in-memory file buffer. Used to decrypt Excel files without writing to disk.
- **`dataclasses.asdict`** — recursively converts a dataclass to a plain dict. Used for JSON export.

### Libraries
- **PyMuPDF (`fitz`)** — extract raw text from PDF files page by page.
- **openpyxl** — read Excel `.xlsx` files. Iterate rows, access cell values.
- **msoffcrypto-tool** — decrypt password-protected Office files. Decrypt to `BytesIO`, then pass to openpyxl.
- **supabase-py** — Python client for Supabase. Wraps the REST API.
- **python-dotenv** — load `.env` files into environment variables at runtime.

---

## Software Design

### Patterns used
- **Registry pattern** — `parsers/__init__.py` maps `(bank, account_type)` tuples to parser functions. Adding a new bank = one new entry, no if/else chains.
- **Separation of concerns** — parsers only parse, models only hold data, db/ only stores, cli.py only orchestrates. Each layer has one job.
- **DRY (Don't Repeat Yourself)** — Excel helpers (`parse_excel_date`, `find_excel_header_row`, etc.) were duplicated across SBI/IDFC parsers, then extracted to `utils.py`. One definition, used everywhere.
- **Defensive parsing** — every parser handles edge cases: empty cells, continuation rows, stop conditions, missing amounts. Real-world files are messy.
- **Filename as metadata** — `hdfc_creditcard_20260501.pdf` encodes bank, account type, and date. The CLI reads it automatically. No config files needed.

### Principles encountered
- **Single Responsibility** — a function should do one thing. `detect_channel`, `detect_subtype`, `detect_emi_eligible` are each focused on one detection task.
- **Magic numbers are bad** — `header_row or 20` was a silent assumption. Making it explicit (`search_until = (header_row - 1) if header_row else 20`) makes the intent clear.
- **Dead code** — `safe_get` was defined but never used. Dead code creates confusion and should be removed.

---

## Databases

### SQLite
- Embedded database — no server, just a file on disk. Perfect for local tools.
- `CREATE TABLE IF NOT EXISTS` — idempotent schema creation.
- `INSERT OR IGNORE` — skip the insert silently if a UNIQUE constraint would be violated. Used for dedup.
- **Indexes** — speed up `WHERE` and `ORDER BY` on large tables. Without them, every query scans every row.
- **Foreign keys** — link transactions to their statement. `ON DELETE CASCADE` means child rows are deleted automatically when the parent is deleted.
- **Parameterised queries** — `WHERE bank = ?` with params instead of string formatting. Prevents SQL injection.

### PostgreSQL (via Supabase)
- Full relational database — more powerful types, better constraints, runs as a server.
- `UUID` primary keys — globally unique IDs, safer than auto-increment integers in distributed systems.
- `NUMERIC(12, 2)` — exact decimal storage. Important for money. `REAL`/`FLOAT` has rounding errors.
- `TIMESTAMPTZ` — timestamp with timezone. Always store times in UTC, display in local time.
- `CHECK` constraints — `CHECK (type IN ('debit', 'credit'))` — the DB enforces valid values, not just your application code.

---

## Authentication & Security

### Concepts
- **Environment variables** — secrets (API keys, passwords) should never be in code. Store in `.env`, load at runtime, keep `.env` out of git via `.gitignore`.
- **API key types** — Supabase has two keys: the **anon key** (safe to ship in the app, limited by RLS) and the **service role key** (superuser, never shipped to clients).
- **Row Level Security (RLS)** — security rules built into the database. Every query automatically has a `WHERE user_id = current_user` applied at the DB level. Even if your app code has a bug, the DB won't leak other users' data.
- **RLS policies** — `USING` controls which rows can be read/deleted, `WITH CHECK` controls which rows can be written. Together they give full read+write isolation.
- **`auth.uid()`** — Supabase function that returns the UUID of whoever made the current request. The core of every RLS policy.

---

## Backend Architecture

### System design concepts
- **Client-server architecture** — clients (Flutter app, Python CLI) talk to a server (Supabase) over HTTP. The server holds the data.
- **Multi-tenancy** — multiple users sharing one database. Isolated by `user_id` on every row + RLS. One table for all users, not separate tables per user.
- **CQRS (basic)** — Command Query Responsibility Segregation. The Python CLI is the write path (imports data). The Flutter app is the read path (displays data). They are deliberately separate.
- **BaaS (Backend as a Service)** — Supabase gives you a database, REST API, auth, and realtime in one hosted service. You don't build or manage a server.
- **Separation of ingestion and consumption** — the CLI imports raw statement files and pushes structured data to Supabase. The app only reads clean data. These never mix.
- **Caching strategy** — mobile apps should show cached data immediately, then refresh in the background. Never block the UI waiting for a network response.
- **Email ingestion pipeline** — a future pattern where users email files to a system address, a webhook fires, and a backend service processes them automatically.

---

## Version Control (Git)

- **`git init`** — start tracking a project locally.
- **`.gitignore`** — tell git to never track certain files (secrets, large files, generated files, venvs).
- **Commit messages** — short imperative sentences: "add supabase backend with multi-user schema". Present tense, describes what the commit does.
- **`git commit --amend`** — rewrite the last commit message before pushing.
- **GitHub PAT** — Personal Access Token. Used instead of a password when pushing over HTTPS. Stored securely in the OS keychain.
- **`osxkeychain`** — macOS credential store. Git uses it to remember your GitHub token so you don't type it every push.

---

## Topics to read more about

| Topic | Why it matters to this project |
|---|---|
| Regular expressions | Every PDF parser relies on them |
| SQL joins and aggregations | Foundation of all the query/analytics layer |
| Row Level Security (Postgres docs) | The core of multi-user security in Supabase |
| REST APIs | How the Flutter app will talk to Supabase |
| JWT (JSON Web Tokens) | What Supabase auth tokens actually are |
| System design basics | How to think about the write path vs read path, caching, scaling |
| Flutter state management | How the app will store and refresh data locally |
| Multi-tenancy patterns | As the app grows to more users |
| Webhook-based architectures | For the future email ingestion pipeline |
| Indexes and query planning | How to keep DB queries fast as data grows |
