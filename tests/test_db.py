import os
import sqlite3
import tempfile
import unittest

from sadan import db


class DatabaseTests(unittest.TestCase):
    def setUp(self):
        self.tempdir = tempfile.TemporaryDirectory()
        self.original_path = db.DB_PATH
        db.DB_PATH = os.path.join(self.tempdir.name, "sadan.sqlite3")

    def tearDown(self):
        db.DB_PATH = self.original_path
        self.tempdir.cleanup()

    def test_initialize_creates_memory_suggestion_queue(self):
        db.initialize()
        with db.connect() as connection:
            columns = {row["name"] for row in connection.execute("PRAGMA table_info(memory_suggestions)")}
        self.assertIn("status", columns)
        self.assertIn("message_id", columns)

    def test_initialize_creates_task_queue_with_valid_states(self):
        db.initialize()
        with db.connect() as connection:
            columns = {row["name"] for row in connection.execute("PRAGMA table_info(tasks)")}
            self.assertIn("status", columns)
            self.assertIn("result", columns)
            self.assertIn("plan_json", columns)
            self.assertIn("plan_status", columns)
            connection.execute("INSERT INTO tasks (title) VALUES (?)", ("测试任务",))
            row = connection.execute("SELECT status FROM tasks").fetchone()
            self.assertEqual(row["status"], "queued")

    def test_initialize_migrates_legacy_memories_table(self):
        with sqlite3.connect(db.DB_PATH) as connection:
            connection.execute("CREATE TABLE memories (id INTEGER PRIMARY KEY, content TEXT NOT NULL)")
        db.initialize()
        with db.connect() as connection:
            columns = {row["name"] for row in connection.execute("PRAGMA table_info(memories)")}
        self.assertIn("category", columns)


if __name__ == "__main__":
    unittest.main()
