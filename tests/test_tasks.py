import os
import tempfile
import unittest

from sadan import db


class TaskQueueTests(unittest.TestCase):
    def setUp(self):
        self.tempdir = tempfile.TemporaryDirectory()
        self.original_path = db.DB_PATH
        db.DB_PATH = os.path.join(self.tempdir.name, "sadan.sqlite3")
        db.initialize()

    def tearDown(self):
        db.DB_PATH = self.original_path
        self.tempdir.cleanup()

    def test_task_starts_queued_and_can_be_claimed_once(self):
        with db.connect() as connection:
            cursor = connection.execute(
                "INSERT INTO tasks (title, description) VALUES (?, ?)",
                ("整理记忆", "检查重复和过期内容"),
            )
            task_id = cursor.lastrowid
            task = connection.execute(
                "SELECT status FROM tasks WHERE id = ?", (task_id,)
            ).fetchone()
            self.assertEqual(task["status"], "queued")
            connection.execute(
                "UPDATE tasks SET plan_json = ?, plan_status = 'pending' WHERE id = ?",
                ('[{"title":"步骤一","detail":"先确认目标"}]', task_id),
            )
            # A generated plan must be explicitly approved before a worker can claim it.
            pending_claim = connection.execute(
                "UPDATE tasks SET status = 'in_progress' WHERE id = ? "
                "AND status = 'queued' AND plan_status = 'approved'",
                (task_id,),
            )
            self.assertEqual(pending_claim.rowcount, 0)
            connection.execute(
                "UPDATE tasks SET plan_status = 'approved' WHERE id = ? AND plan_status = 'pending'",
                (task_id,),
            )
            connection.execute(
                "UPDATE tasks SET status = 'in_progress' WHERE id = ? "
                "AND status = 'queued' AND plan_status = 'approved'",
                (task_id,),
            )
            claimed = connection.execute(
                "SELECT status FROM tasks WHERE id = ?", (task_id,)
            ).fetchone()
            self.assertEqual(claimed["status"], "in_progress")
            cursor = connection.execute(
                "UPDATE tasks SET status = 'in_progress' WHERE id = ? AND status = 'queued' AND plan_status = 'approved'",
                (task_id,),
            )
            self.assertEqual(cursor.rowcount, 0)

    def test_only_in_progress_tasks_can_finish(self):
        with db.connect() as connection:
            cursor = connection.execute(
                "INSERT INTO tasks (title) VALUES (?)", ("写测试",)
            )
            task_id = cursor.lastrowid
            rejected = connection.execute(
                "UPDATE tasks SET status = 'completed' WHERE id = ? AND status = 'in_progress'",
                (task_id,),
            )
            self.assertEqual(rejected.rowcount, 0)
            connection.execute(
                "UPDATE tasks SET status = 'in_progress' WHERE id = ?", (task_id,)
            )
            completed = connection.execute(
                "UPDATE tasks SET status = 'completed', result = ? "
                "WHERE id = ? AND status = 'in_progress'",
                ("测试完成", task_id),
            )
            self.assertEqual(completed.rowcount, 1)

    def test_only_queued_tasks_can_be_cancelled(self):
        with db.connect() as connection:
            cursor = connection.execute(
                "INSERT INTO tasks (title) VALUES (?)", ("待办",)
            )
            task_id = cursor.lastrowid
            cancelled = connection.execute(
                "UPDATE tasks SET status = 'cancelled' WHERE id = ? AND status = 'queued'",
                (task_id,),
            )
            self.assertEqual(cancelled.rowcount, 1)
            again = connection.execute(
                "UPDATE tasks SET status = 'cancelled' WHERE id = ? AND status = 'queued'",
                (task_id,),
            )
            self.assertEqual(again.rowcount, 0)


if __name__ == "__main__":
    unittest.main()
