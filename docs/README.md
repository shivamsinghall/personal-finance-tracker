# 📚 Sage Codebase Documentation

Comprehensive documentation for understanding every section of the Sage personal finance tracking system.

## 📖 Start Here

**New to the codebase?** Start with **`ARCHITECTURE_OVERVIEW.md`** for the big picture, then dive into specific sections.

## 📑 Documentation Files

### 1. **ARCHITECTURE_OVERVIEW.md** (4,000+ words)
**The big picture.** System diagram, data flows, design principles, deployment architecture.

**Read this first to understand:**
- How all components fit together
- Data flow from statement to app
- Why we made certain design decisions
- How to add features
- Performance characteristics

### 2. **MODELS_EXPLAINED.md** (3,500+ words)
**Data models.** `Transaction` and `StatementSummary` dataclasses with full code walkthroughs.

**Covers:**
- Every field and what it means
- Why amounts are positive (sign in `type`)
- Validation logic (`__post_init__`)
- Design decisions
- Common mistakes

**Read when:** Understanding how data is structured before parsing/storage.

### 3. **DB_LAYER_EXPLAINED.md** (4,000+ words)
**Persistence layer.** SQLite local backend + Supabase cloud backend with RLS.

**Covers:**
- `db/_common.py` — shared helpers
- `db/store.py` — SQLite write operations
- `db/queries.py` — SQLite read operations
- `db/supabase_store.py` — Supabase multi-user backend
- Design patterns (parameterized queries, idempotent writes, etc.)
- Migrations and schema evolution

**Read when:** Understanding how data is stored and queried.

### 4. **PARSERS_EXPLAINED.md** (3,500+ words)
**Bank statement parsing.** How PDF and Excel files become structured data.

**Covers:**
- `parsers/__init__.py` — parser registry (dynamic lookup)
- `parsers/utils.py` — shared helpers (PDF, Excel, detection functions)
- Parser patterns (PDF state machine, Excel row-by-row)
- How each bank's parser works
- How to add a new bank
- Common mistakes

**Read when:** Understanding how statements are extracted.

### 5. **SAGE_APP_EXPLAINED.md** (3,500+ words)
**Flutter mobile app.** iOS-first design, navigation, state management, theming.

**Covers:**
- Navigation flow (Splash → Onboarding → AppShell)
- Hard rules (Single Scaffold, IndexedStack)
- Theming system (SageColors, SageDimens, SageLayout)
- Home screen data flow (5 parallel queries)
- Auth flow (email/password, social auth stubbed)
- Security (RLS, publishable key, no sensitive logging)
- What's implemented vs. stubbed

**Read when:** Understanding the mobile app architecture.

### 6. **CLI_AND_OTHERS_EXPLAINED.md** (2,500+ words)
**Command-line tools and supporting files.** CLI entry point, query tool, configuration.

**Covers:**
- `cli.py` — statement import orchestration
- `query.py` — local data querying
- `passwords.py` — secret management
- `requirements.txt` — dependencies
- `.env` — environment configuration
- Database migrations
- Architecture decisions
- Testing strategy

**Read when:** Understanding the import pipeline and CLI tools.

---

## 🎯 Reading Guide by Role

### I'm a **New Developer** joining the project
1. Start: ARCHITECTURE_OVERVIEW.md
2. Then: MODELS_EXPLAINED.md
3. Then: DB_LAYER_EXPLAINED.md
4. Focus area: PARSERS_EXPLAINED.md or SAGE_APP_EXPLAINED.md (depending on your team)

### I'm **Adding a Bank Parser**
1. Read: PARSERS_EXPLAINED.md (full file)
2. Then: ARCHITECTURE_OVERVIEW.md (section: "How to Add Features")
3. Reference: MODELS_EXPLAINED.md (for validation rules)

### I'm **Building Flutter Screens**
1. Read: SAGE_APP_EXPLAINED.md (full file)
2. Reference: ARCHITECTURE_OVERVIEW.md (section: "Deployment Architecture")
3. Know: Hard rules (Single Scaffold, IndexedStack)

### I'm **Modifying Database Schema**
1. Read: DB_LAYER_EXPLAINED.md (full file)
2. Reference: MODELS_EXPLAINED.md (for what data lives where)
3. Know: Migration process and schema drift

### I'm **Debugging an Issue**
1. Check: ARCHITECTURE_OVERVIEW.md (section: "Debugging Tips")
2. Then: The specific section file (Models, DB, Parsers, or Sage)
3. Look for: "Common Mistakes & Gotchas" sections

---

## 🔑 Key Concepts (Quick Reference)

### Architecture
- **Separation of concerns:** Parsers → Models → DB → Queries → App
- **Dual backend:** SQLite (dev) + Supabase (prod)
- **Fail-fast:** Validation at model construction
- **Idempotent imports:** Re-importing safe, no duplicates

### Parsers
- **PDF:** Line-by-line state machine (date → description → amount)
- **Excel:** Column-based row iteration
- **Detection:** Keyword-based heuristics (channel, subtype, EMI)

### Database
- **Two backends, one interface:** `already_imported`, `insert_statement`, `insert_transactions`
- **RLS security:** Supabase policies scope queries to current user
- **No sensitive data:** Card numbers never stored

### Flutter App
- **Single Scaffold rule:** Only one Scaffold in AppShell
- **IndexedStack:** Required for tab switching and scrolling
- **State management:** 4 explicit states (loading, error, empty, content)
- **Design tokens:** SageColors, SageDimens, SageLayout (no magic numbers)

---

## 📊 File Statistics

| File | Size | Words | Topics |
|------|------|-------|--------|
| ARCHITECTURE_OVERVIEW.md | 21KB | 4,000+ | System design, data flows, roadmap |
| DB_LAYER_EXPLAINED.md | 30KB | 4,000+ | SQLite, Supabase, RLS, migrations |
| SAGE_APP_EXPLAINED.md | 21KB | 3,500+ | Flutter, navigation, theming, security |
| PARSERS_EXPLAINED.md | 15KB | 3,500+ | PDF/Excel parsing, detection, registry |
| MODELS_EXPLAINED.md | 18KB | 3,500+ | Dataclasses, validation, design decisions |
| CLI_AND_OTHERS_EXPLAINED.md | 15KB | 2,500+ | CLI, queries, config, migrations |
| **Total** | **120KB** | **21,000+** | **Complete system** |

---

## 🎓 Learning Outcomes

After reading this documentation, you'll understand:

✅ **Code logistics** — Where everything lives and why  
✅ **Data flow** — How a statement becomes an app transaction  
✅ **Design decisions** — Why each pattern exists  
✅ **Dependencies** — What imports what and why  
✅ **Workflows** — Parsing, validation, storage, querying  
✅ **Architecture** — Clean separation, dual backend, fail-fast  
✅ **Security** — RLS, publishable key, no sensitive logging  
✅ **Extensibility** — How to add banks, queries, screens  

---

## 🚀 Quick Links

- **GitHub:** [Sage Finance Tracker](https://github.com/your-org/sage)
- **Supabase Project:** https://uyehbdhjtxihqyfogibd.supabase.co
- **Flutter SDK:** 3.12.2+
- **Python:** 3.11+

---

## 💬 Questions?

- Check the **"Common Mistakes"** section in the relevant doc
- Search the **"Debugging Tips"** in ARCHITECTURE_OVERVIEW.md
- Read the **"Design Decisions"** sections (explains the "why")

---

**Last Updated:** June 29, 2026  
**Documentation Version:** 1.0  
**Status:** Complete and comprehensive
