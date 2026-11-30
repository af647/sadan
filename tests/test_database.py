import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from sadan import db


class DatabaseTests(unittest.TestCase):
    def test_initialize_creates_tables_and_memory_categories(self):
        with tempfile.TemporaryDirectory() as tmp:
            with patch.object(db, "DB_PATH", str(Path(tmp) / "sadan.sqlite3")):
                db.initialize()
                with db.connect() as connection:
                    tables = {
                        row["name"]
                        for row in connection.execute(
                            "SELECT name FROM sqlite_master WHERE type='table'"
                        )
                    }
                    columns = {
                        row["name"]
                        for row in connection.execute("PRAGMA table_info(memories)")
                    }
                self.assertIn("conversations", tables)
                self.assertIn("messages", tables)
                self.assertIn("memories", tables)
                self.assertIn("category", columns)

    def test_initialize_migrates_legacy_memory_table(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = str(Path(tmp) / "legacy.sqlite3")
            with patch.object(db, "DB_PATH", path):
                with db.connect() as connection:
                    connection.execute(
                        "CREATE TABLE memories (id INTEGER PRIMARY KEY AUTOINCREMENT, "
                        "content TEXT NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)"
                    )
                    connection.execute(
                        "INSERT INTO memories (content) VALUES ('legacy note')"
                    )
                db.initialize()
                with db.connect() as connection:
                    row = connection.execute(
                        "SELECT category, content FROM memories"
                    ).fetchone()
                self.assertEqual(row["category"], "general")
                self.assertEqual(row["content"], "legacy note")


if __name__ == "__main__":
    unittest.main()
