import json
import sqlite3
import uuid
from contextlib import contextmanager
from datetime import UTC, datetime
from pathlib import Path


def now():
    return datetime.now(UTC).isoformat()


class Store:
    def __init__(self, root: Path):
        self.root = root.resolve()
        self.root.mkdir(parents=True, exist_ok=True)
        self.database = self.root / "queue.sqlite3"
        with self.connect() as db:
            db.execute("PRAGMA journal_mode=WAL")
            db.execute("""CREATE TABLE IF NOT EXISTS acquisitions (
                id TEXT PRIMARY KEY, video_id TEXT NOT NULL UNIQUE,
                state TEXT NOT NULL, progress REAL NOT NULL DEFAULT 0,
                metadata TEXT NOT NULL DEFAULT '{}', error_code TEXT,
                created_at TEXT NOT NULL, updated_at TEXT NOT NULL
            )""")

    @contextmanager
    def connect(self):
        db = sqlite3.connect(self.database, timeout=10)
        db.row_factory = sqlite3.Row
        try:
            with db:
                yield db
        finally:
            db.close()

    def present(self, row):
        if row is None:
            return None
        result = dict(row)
        result["metadata"] = json.loads(result["metadata"])
        result["archive_state"] = "not_uploaded"
        return result

    def add(self, identifier):
        with self.connect() as db:
            db.execute(
                """INSERT OR IGNORE INTO acquisitions
                (id,video_id,state,created_at,updated_at) VALUES (?,?,'queued',?,?)""",
                (str(uuid.uuid4()), identifier, now(), now()),
            )
            return self.present(
                db.execute("SELECT * FROM acquisitions WHERE video_id=?", (identifier,)).fetchone()
            )

    def get(self, identifier):
        with self.connect() as db:
            return self.present(
                db.execute("SELECT * FROM acquisitions WHERE id=?", (identifier,)).fetchone()
            )

    def list(self):
        with self.connect() as db:
            return [
                self.present(row)
                for row in db.execute(
                    "SELECT * FROM acquisitions ORDER BY created_at DESC LIMIT 200"
                )
            ]

    def recover(self):
        # Exactly one worker per data directory; Docker stops its child processes.
        with self.connect() as db:
            db.execute(
                "UPDATE acquisitions SET state='queued',progress=0,updated_at=? WHERE state='downloading'",
                (now(),),
            )

    def claim(self):
        with self.connect() as db:
            db.execute("BEGIN IMMEDIATE")
            row = db.execute(
                "SELECT * FROM acquisitions WHERE state='queued' ORDER BY created_at LIMIT 1"
            ).fetchone()
            if row is None:
                return None
            db.execute(
                "UPDATE acquisitions SET state='downloading',updated_at=? WHERE id=?",
                (now(), row["id"]),
            )
            return self.present(row)

    def update(self, identifier, *, state=None, progress=None, metadata=None, error_code=None):
        with self.connect() as db:
            db.execute(
                """UPDATE acquisitions SET state=COALESCE(?,state),
                progress=MAX(progress,COALESCE(?,progress)),metadata=COALESCE(?,metadata),
                error_code=?,updated_at=? WHERE id=?""",
                (
                    state,
                    progress,
                    json.dumps(metadata) if metadata is not None else None,
                    error_code,
                    now(),
                    identifier,
                ),
            )

    def retry(self, identifier):
        with self.connect() as db:
            db.execute(
                """UPDATE acquisitions SET state='queued',progress=0,error_code=NULL,
                updated_at=? WHERE id=? AND state='failed'""",
                (now(), identifier),
            )
        return self.get(identifier)

    def directory(self, identifier):
        return self.root / "downloads" / str(uuid.UUID(identifier))
