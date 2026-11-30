import os
import sqlite3
from pathlib import Path

DB_PATH = os.getenv("SADAN_DB_PATH", "./sadan.sqlite3")


def connect() -> sqlite3.Connection:
    path = Path(DB_PATH)
    path.parent.mkdir(parents=True, exist_ok=True)
    connection = sqlite3.connect(path)
    connection.row_factory = sqlite3.Row
    connection.execute("PRAGMA foreign_keys = ON")
    connection.execute("PRAGMA busy_timeout = 10000")
    return connection


def initialize() -> None:
    with connect() as db:
        db.executescript(
            """
            CREATE TABLE IF NOT EXISTS conversations (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                title TEXT NOT NULL DEFAULT '新对话',
                created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );
            CREATE TABLE IF NOT EXISTS messages (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                conversation_id INTEGER NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
                role TEXT NOT NULL CHECK(role IN ('user', 'assistant')),
                content TEXT NOT NULL,
                created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );
            CREATE TABLE IF NOT EXISTS memories (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                content TEXT NOT NULL,
                category TEXT NOT NULL DEFAULT 'general',
                created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );
            CREATE TABLE IF NOT EXISTS memory_suggestions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                message_id INTEGER REFERENCES messages(id) ON DELETE SET NULL,
                content TEXT NOT NULL,
                category TEXT NOT NULL DEFAULT 'general',
                status TEXT NOT NULL DEFAULT 'pending'
                    CHECK(status IN ('pending', 'approved', 'rejected')),
                created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );
            CREATE TABLE IF NOT EXISTS tasks (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                title TEXT NOT NULL,
                description TEXT NOT NULL DEFAULT '',
                status TEXT NOT NULL DEFAULT 'queued'
                    CHECK(status IN ('queued', 'in_progress', 'completed', 'failed', 'cancelled')),
                result TEXT NOT NULL DEFAULT '',
                plan_json TEXT NOT NULL DEFAULT '',
                plan_status TEXT NOT NULL DEFAULT 'unplanned'
                    CHECK(plan_status IN ('unplanned', 'pending', 'approved')),
                progress_json TEXT NOT NULL DEFAULT '[]',
                attempts INTEGER NOT NULL DEFAULT 0,
                lease_until TEXT NOT NULL DEFAULT '',
                lease_owner TEXT NOT NULL DEFAULT '',
                last_error TEXT NOT NULL DEFAULT '',
                created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );
            """
        )
        task_columns = {
            row["name"] for row in db.execute("PRAGMA table_info(tasks)").fetchall()
        }
        if "plan_json" not in task_columns:
            db.execute("ALTER TABLE tasks ADD COLUMN plan_json TEXT NOT NULL DEFAULT ''")
        if "plan_status" not in task_columns:
            db.execute(
                "ALTER TABLE tasks ADD COLUMN plan_status TEXT NOT NULL DEFAULT 'unplanned'"
            )
        for column, definition in (
            ("progress_json", "TEXT NOT NULL DEFAULT '[]'"),
            ("attempts", "INTEGER NOT NULL DEFAULT 0"),
            ("lease_until", "TEXT NOT NULL DEFAULT ''"),
            ("lease_owner", "TEXT NOT NULL DEFAULT ''"),
            ("last_error", "TEXT NOT NULL DEFAULT ''"),
        ):
            if column not in task_columns:
                db.execute(f"ALTER TABLE tasks ADD COLUMN {column} {definition}")

        columns = {
            row["name"] for row in db.execute("PRAGMA table_info(memories)").fetchall()
        }
        if "category" not in columns:
            db.execute(
                "ALTER TABLE memories ADD COLUMN category TEXT NOT NULL DEFAULT 'general'"
            )
