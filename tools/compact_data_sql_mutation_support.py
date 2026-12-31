# tools/compact_data_sql_mutation_support.py

"""Shared scaffolding of the mutation tests of the data.sql compaction tool.

Builds ledgers from the canonical schema and records what reaches the operator
and the database, without copying anything from the tool itself.
"""

import contextlib
import io
import re
import sqlite3
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "build" / "tests"))
from mutation_support import TempCase, load

TOOL_PATH = HERE / "compact_data_sql.py"
TOOL = load(TOOL_PATH, "compact_data_sql_mutated")
SCHEMA = TOOL.shared("metrics", "data", "db", "schema.sql")

# Text a user can really type, including what looks like SQL framing.
AWKWARD = "it's ''quoted'' \\ é漢😀 -- no /* no\r\nCOMMIT;\nBEGIN; \" ` [ ] "


class Stream:
    """A console that keeps what was flushed together, one entry per flush."""

    def __init__(self):
        self.pending = ""
        self.flushed = []

    def write(self, text):
        self.pending += text
        return len(text)

    def flush(self):
        if self.pending:
            self.flushed.append(self.pending)
            self.pending = ""

    def text(self):
        return "".join(self.flushed) + self.pending


class Recorder:
    """A SQLite connection that remembers every script it is handed."""

    def __init__(self, conn):
        self.conn = conn
        self.scripts = []

    def executescript(self, script):
        self.scripts.append(script)
        return self.conn.executescript(script)

    @property
    def in_transaction(self):
        return self.conn.in_transaction


def batch(event_id, replacement="text"):
    """One hotstring INSERT framed as the drivers write it."""
    literal = "'" + replacement.replace("'", "''") + "'"
    return (
        "BEGIN TRANSACTION;\n"
        "INSERT OR IGNORE INTO events_hotstring (device_id,id,ts,date,app,kind,trigger,replacement) "
        f"VALUES ('device',{event_id},'t','d','app','fired','trig',{literal});\n"
        "COMMIT;\n"
    )


def database():
    """An in-memory database holding the canonical schema."""
    conn = sqlite3.connect(":memory:")
    conn.executescript(SCHEMA.read_text(encoding="utf-8"))
    return conn


def schema_tables(conn):
    """Every table the canonical schema declares, with its declaration."""
    return dict(conn.execute("SELECT name, sql FROM sqlite_schema WHERE type='table'"))


def fill(conn, table, declaration, number):
    """Inserts one row whose every column is set, or NULL where row 2 may be."""
    names, values = [], []
    for _, name, kind, required, _, primary in conn.execute(f"PRAGMA table_info({table})"):
        allowed = re.search(rf"\b{name}\s+IN\s*\(\s*'([^']*)'", declaration)
        if allowed:
            value = allowed.group(1)
        elif number == 2 and not required and not primary:
            value = None
        elif "INT" in kind:
            value = 60 * number
        elif "REAL" in kind:
            value = number + 0.1
        else:
            value = f"{number} {name} {AWKWARD}"
        names.append(name)
        values.append(value)
    marks = ",".join("?" * len(values))
    conn.execute(f"INSERT INTO {table} ({','.join(names)}) VALUES ({marks})", values)


def rows(conn, table):
    """Every value of a table with its storage class, in a stable order."""
    result = []
    for row in conn.execute(f"SELECT * FROM {table}"):
        result.append(tuple((type(value).__name__, repr(value)) for value in row))
    return sorted(result)


class LedgerCase(TempCase):
    """A case owning one metrics folder with device ledgers."""

    def setUp(self):
        super().setUp()
        self.metrics = self.tmp / "metrics"
        self.by_device = self.metrics / "by_device"
        self.by_device.mkdir(parents=True)

    def ledger(self, text, device="device"):
        folder = self.by_device / device
        folder.mkdir(exist_ok=True)
        path = folder / "data.sql"
        path.write_bytes(text.encode("utf-8"))
        return path

    @contextlib.contextmanager
    def console(self):
        out, err = Stream(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            yield out, err
