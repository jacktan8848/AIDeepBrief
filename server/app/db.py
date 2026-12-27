from __future__ import annotations

import sqlite3
import uuid
from contextlib import contextmanager
from datetime import datetime, timezone
from pathlib import Path
from typing import Iterator


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


@contextmanager
def get_conn(db_path: Path) -> Iterator[sqlite3.Connection]:
    db_path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(str(db_path), timeout=30.0)
    conn.row_factory = sqlite3.Row
    try:
        conn.execute("PRAGMA journal_mode=WAL;")
        conn.execute("PRAGMA foreign_keys=ON;")
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def init_db(db_path: Path) -> None:
    with get_conn(db_path) as conn:
        conn.executescript(
            """
            CREATE TABLE IF NOT EXISTS report_states (
                report_file TEXT PRIMARY KEY,
                is_read INTEGER NOT NULL DEFAULT 0,
                is_bookmarked INTEGER NOT NULL DEFAULT 0,
                read_at TEXT,
                updated_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS notes (
                id TEXT PRIMARY KEY,
                report_file TEXT NOT NULL,
                quote TEXT NOT NULL DEFAULT '',
                note TEXT NOT NULL,
                section_title TEXT NOT NULL DEFAULT '',
                color TEXT NOT NULL DEFAULT 'yellow',
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_notes_report_file ON notes(report_file);
            CREATE INDEX IF NOT EXISTS idx_notes_created_at ON notes(created_at DESC);

            CREATE TABLE IF NOT EXISTS discussions (
                id TEXT PRIMARY KEY,
                report_file TEXT NOT NULL,
                report_date TEXT NOT NULL DEFAULT '',
                report_title TEXT NOT NULL DEFAULT '',
                section_title TEXT NOT NULL DEFAULT '',
                section_summary TEXT NOT NULL DEFAULT '',
                title TEXT NOT NULL,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_discussions_report_file ON discussions(report_file);
            CREATE INDEX IF NOT EXISTS idx_discussions_updated_at ON discussions(updated_at DESC);

            CREATE TABLE IF NOT EXISTS messages (
                id TEXT PRIMARY KEY,
                discussion_id TEXT NOT NULL,
                role TEXT NOT NULL,
                content TEXT NOT NULL,
                created_at TEXT NOT NULL,
                FOREIGN KEY(discussion_id) REFERENCES discussions(id) ON DELETE CASCADE
            );
            CREATE INDEX IF NOT EXISTS idx_messages_discussion_id ON messages(discussion_id, created_at ASC);
            """
        )


# --- Report states ---

def get_all_report_meta(db_path: Path) -> dict[str, dict]:
    with get_conn(db_path) as conn:
        states: dict[str, dict] = {}
        for row in conn.execute("SELECT report_file, is_read, is_bookmarked, read_at FROM report_states"):
            states[row["report_file"]] = {
                "isRead": bool(row["is_read"]),
                "isBookmarked": bool(row["is_bookmarked"]),
                "readAt": row["read_at"],
                "noteCount": 0,
                "discussionCount": 0,
            }

        for row in conn.execute("SELECT report_file, COUNT(*) AS cnt FROM notes GROUP BY report_file"):
            entry = states.setdefault(
                row["report_file"],
                {"isRead": False, "isBookmarked": False, "readAt": None, "noteCount": 0, "discussionCount": 0},
            )
            entry["noteCount"] = int(row["cnt"])

        for row in conn.execute("SELECT report_file, COUNT(*) AS cnt FROM discussions GROUP BY report_file"):
            entry = states.setdefault(
                row["report_file"],
                {"isRead": False, "isBookmarked": False, "readAt": None, "noteCount": 0, "discussionCount": 0},
            )
            entry["discussionCount"] = int(row["cnt"])

        return states


def upsert_report_state(
    db_path: Path,
    report_file: str,
    is_read: bool | None = None,
    is_bookmarked: bool | None = None,
) -> dict:
    now = utc_now_iso()
    with get_conn(db_path) as conn:
        row = conn.execute(
            "SELECT is_read, is_bookmarked, read_at FROM report_states WHERE report_file = ?",
            (report_file,),
        ).fetchone()
        cur_read = bool(row["is_read"]) if row else False
        cur_bookmarked = bool(row["is_bookmarked"]) if row else False
        cur_read_at = row["read_at"] if row else None

        next_read = cur_read if is_read is None else bool(is_read)
        next_bookmarked = cur_bookmarked if is_bookmarked is None else bool(is_bookmarked)
        next_read_at = cur_read_at
        if next_read and not cur_read_at:
            next_read_at = now
        elif not next_read:
            next_read_at = None

        conn.execute(
            """
            INSERT INTO report_states (report_file, is_read, is_bookmarked, read_at, updated_at)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(report_file) DO UPDATE SET
                is_read = excluded.is_read,
                is_bookmarked = excluded.is_bookmarked,
                read_at = excluded.read_at,
                updated_at = excluded.updated_at
            """,
            (report_file, int(next_read), int(next_bookmarked), next_read_at, now),
        )
        return {
            "reportFile": report_file,
            "isRead": next_read,
            "isBookmarked": next_bookmarked,
            "readAt": next_read_at,
            "updatedAt": now,
        }


# --- Notes & Highlights ---

def _row_to_note(row: sqlite3.Row) -> dict:
    return {
        "id": row["id"],
        "reportFile": row["report_file"],
        "quote": row["quote"],
        "note": row["note"],
        "sectionTitle": row["section_title"],
        "color": row["color"],
        "createdAt": row["created_at"],
        "updatedAt": row["updated_at"],
    }


def list_notes(db_path: Path, report_file: str | None = None) -> list[dict]:
    with get_conn(db_path) as conn:
        if report_file:
            rows = conn.execute(
                "SELECT * FROM notes WHERE report_file = ? ORDER BY created_at DESC",
                (report_file,),
            ).fetchall()
        else:
            rows = conn.execute("SELECT * FROM notes ORDER BY created_at DESC").fetchall()
        return [_row_to_note(r) for r in rows]


def create_note(
    db_path: Path,
    report_file: str,
    note: str,
    quote: str = "",
    section_title: str = "",
    color: str = "yellow",
) -> dict:
    note_id = uuid.uuid4().hex
    now = utc_now_iso()
    with get_conn(db_path) as conn:
        conn.execute(
            """
            INSERT INTO notes (id, report_file, quote, note, section_title, color, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (note_id, report_file, quote, note, section_title, color or "yellow", now, now),
        )
    return {
        "id": note_id,
        "reportFile": report_file,
        "quote": quote,
        "note": note,
        "sectionTitle": section_title,
        "color": color or "yellow",
        "createdAt": now,
        "updatedAt": now,
    }


def delete_note(db_path: Path, note_id: str) -> bool:
    with get_conn(db_path) as conn:
        cur = conn.execute("DELETE FROM notes WHERE id = ?", (note_id,))
        return cur.rowcount > 0


# --- Discussions & Messages ---

def _row_to_discussion(row: sqlite3.Row, message_count: int = 0) -> dict:
    return {
        "id": row["id"],
        "reportFile": row["report_file"],
        "reportDate": row["report_date"],
        "reportTitle": row["report_title"],
        "sectionTitle": row["section_title"],
        "sectionSummary": row["section_summary"],
        "title": row["title"],
        "messageCount": message_count,
        "createdAt": row["created_at"],
        "updatedAt": row["updated_at"],
    }


def _row_to_message(row: sqlite3.Row) -> dict:
    return {
        "id": row["id"],
        "discussionId": row["discussion_id"],
        "role": row["role"],
        "content": row["content"],
        "createdAt": row["created_at"],
    }


def list_discussions(db_path: Path, report_file: str | None = None) -> list[dict]:
    with get_conn(db_path) as conn:
        if report_file:
            rows = conn.execute(
                """
                SELECT d.*, COUNT(m.id) AS msg_count
                FROM discussions d
                LEFT JOIN messages m ON m.discussion_id = d.id
                WHERE d.report_file = ?
                GROUP BY d.id
                ORDER BY d.updated_at DESC
                """,
                (report_file,),
            ).fetchall()
        else:
            rows = conn.execute(
                """
                SELECT d.*, COUNT(m.id) AS msg_count
                FROM discussions d
                LEFT JOIN messages m ON m.discussion_id = d.id
                GROUP BY d.id
                ORDER BY d.updated_at DESC
                """
            ).fetchall()
        return [_row_to_discussion(r, int(r["msg_count"])) for r in rows]


def get_discussion(db_path: Path, discussion_id: str) -> dict | None:
    with get_conn(db_path) as conn:
        row = conn.execute("SELECT * FROM discussions WHERE id = ?", (discussion_id,)).fetchone()
        if not row:
            return None
        msg_rows = conn.execute(
            "SELECT * FROM messages WHERE discussion_id = ? ORDER BY created_at ASC, rowid ASC",
            (discussion_id,),
        ).fetchall()
        result = _row_to_discussion(row, len(msg_rows))
        result["messages"] = [_row_to_message(m) for m in msg_rows]
        return result


def create_discussion(
    db_path: Path,
    report_file: str,
    report_date: str = "",
    report_title: str = "",
    section_title: str = "全文深度讨论",
    section_summary: str = "",
    title: str = "",
) -> dict:
    disc_id = uuid.uuid4().hex
    now = utc_now_iso()
    clean_section = (section_title or "深度讨论").strip()
    short_section = clean_section[:28] + ("…" if len(clean_section) > 28 else "")
    final_title = title.strip() if title.strip() else (
        f"{report_date} · {short_section}" if report_date else short_section
    )

    with get_conn(db_path) as conn:
        conn.execute(
            """
            INSERT INTO discussions (
                id, report_file, report_date, report_title,
                section_title, section_summary, title, created_at, updated_at
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                disc_id,
                report_file,
                report_date,
                report_title,
                clean_section,
                section_summary,
                final_title,
                now,
                now,
            ),
        )
    return {
        "id": disc_id,
        "reportFile": report_file,
        "reportDate": report_date,
        "reportTitle": report_title,
        "sectionTitle": clean_section,
        "sectionSummary": section_summary,
        "title": final_title,
        "messageCount": 0,
        "createdAt": now,
        "updatedAt": now,
        "messages": [],
    }


def add_message(db_path: Path, discussion_id: str, role: str, content: str) -> dict:
    msg_id = uuid.uuid4().hex
    now = utc_now_iso()
    with get_conn(db_path) as conn:
        conn.execute(
            """
            INSERT INTO messages (id, discussion_id, role, content, created_at)
            VALUES (?, ?, ?, ?, ?)
            """,
            (msg_id, discussion_id, role, content, now),
        )
        conn.execute(
            "UPDATE discussions SET updated_at = ? WHERE id = ?",
            (now, discussion_id),
        )
    return {
        "id": msg_id,
        "discussionId": discussion_id,
        "role": role,
        "content": content,
        "createdAt": now,
    }


def delete_discussion(db_path: Path, discussion_id: str) -> bool:
    with get_conn(db_path) as conn:
        cur = conn.execute("DELETE FROM discussions WHERE id = ?", (discussion_id,))
        return cur.rowcount > 0
