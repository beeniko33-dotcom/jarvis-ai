"""Single-user persistent conversation history for the local JARVIS runtime.

This is intentionally not a multi-tenant store. Do not expose it to multiple
users until authenticated identities and per-user conversation isolation exist.
"""
from __future__ import annotations

import os
import sqlite3
import uuid
from contextlib import closing
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


class ConversationStore:
    def __init__(self, db_path: str | None = None):
        self.db_path = Path(
            db_path or os.getenv("JARVIS_CONVERSATIONS_DB", "jarvis_conversations.sqlite3")
        )
        self.db_path.parent.mkdir(parents=True, exist_ok=True)
        self._initialize()

    def _connect(self) -> sqlite3.Connection:
        connection = sqlite3.connect(str(self.db_path), timeout=10)
        connection.row_factory = sqlite3.Row
        return connection

    def _initialize(self) -> None:
        with closing(self._connect()) as connection:
            with connection:
                connection.execute("PRAGMA journal_mode=WAL")
                connection.execute(
                    """
                    CREATE TABLE IF NOT EXISTS messages (
                        sequence INTEGER PRIMARY KEY AUTOINCREMENT,
                        id TEXT UNIQUE NOT NULL,
                        conversation_id TEXT NOT NULL,
                        role TEXT NOT NULL CHECK(role IN ('user', 'assistant')),
                        content TEXT NOT NULL,
                        created_at TEXT NOT NULL
                    )
                    """
                )
                connection.execute(
                    """
                    CREATE INDEX IF NOT EXISTS idx_messages_conversation_sequence
                    ON messages(conversation_id, sequence)
                    """
                )

    def append_turn(
        self,
        user_message: str,
        assistant_message: str,
        conversation_id: str = "default",
    ) -> None:
        if not conversation_id or len(conversation_id) > 128:
            raise ValueError("conversation_id must contain 1–128 characters")
        timestamp = datetime.now(timezone.utc).isoformat()
        rows = [
            (str(uuid.uuid4()), conversation_id, "user", str(user_message)[:4000], timestamp),
            (str(uuid.uuid4()), conversation_id, "assistant", str(assistant_message)[:20000], timestamp),
        ]
        with closing(self._connect()) as connection:
            with connection:
                connection.executemany(
                    """
                    INSERT INTO messages (id, conversation_id, role, content, created_at)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                    rows,
                )
                # Bound storage to the latest 1,000 messages (about 500 turns)
                # per local conversation.
                connection.execute(
                    """
                    DELETE FROM messages
                    WHERE conversation_id = ?
                      AND sequence NOT IN (
                          SELECT sequence FROM messages
                          WHERE conversation_id = ?
                          ORDER BY sequence DESC
                          LIMIT 1000
                      )
                    """,
                    (conversation_id, conversation_id),
                )

    def recent_messages(
        self,
        conversation_id: str = "default",
        limit: int = 50,
    ) -> list[dict[str, Any]]:
        safe_limit = max(1, min(int(limit), 100))
        with closing(self._connect()) as connection:
            rows = connection.execute(
                """
                SELECT role, content, created_at
                FROM messages
                WHERE conversation_id = ?
                ORDER BY sequence DESC
                LIMIT ?
                """,
                (conversation_id, safe_limit),
            ).fetchall()
        return [
            {"role": row["role"], "content": row["content"], "created_at": row["created_at"]}
            for row in reversed(rows)
        ]
