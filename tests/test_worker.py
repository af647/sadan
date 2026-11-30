import json
import os
import tempfile
import unittest
from types import SimpleNamespace
from unittest.mock import Mock

from sadan import db
from sadan import worker


class WorkerTests(unittest.TestCase):
    def setUp(self):
        self.tempdir = tempfile.TemporaryDirectory()
        self.original_path = db.DB_PATH
        db.DB_PATH = os.path.join(self.tempdir.name, "sadan.sqlite3")
        db.initialize()

    def tearDown(self):
        db.DB_PATH = self.original_path
        self.tempdir.cleanup()

    def add_approved_task(self):
        steps = [
            {"title": "分析目标", "detail": "列出关键点"},
            {"title": "整理结论", "detail": "给出可核查的文字结果"},
        ]
        with db.connect() as connection:
            cursor = connection.execute(
                "INSERT INTO tasks (title, description, plan_json, plan_status) "
                "VALUES (?, ?, ?, 'approved')",
                ("测试任务", "只做文字分析", json.dumps(steps, ensure_ascii=False)),
            )
        return cursor.lastrowid

    def test_worker_claims_only_approved_tasks_and_sets_lease(self):
        with db.connect() as connection:
            connection.execute(
                "INSERT INTO tasks (title, plan_json, plan_status) VALUES (?, ?, 'pending')",
                ("未批准", '[{"title":"a"},{"title":"b"}]'),
            )
        task_id = self.add_approved_task()
        task = worker.claim_task("test-worker")
        self.assertEqual(task["id"], task_id)
        self.assertEqual(task["status"], "in_progress")
        self.assertEqual(task["attempts"], 1)
        with db.connect() as connection:
            row = connection.execute(
                "SELECT lease_until FROM tasks WHERE id = ?", (task_id,)
            ).fetchone()
        self.assertTrue(row["lease_until"])

    def test_stale_worker_cannot_overwrite_progress_after_lease_changes_owner(self):
        task_id = self.add_approved_task()
        task = worker.claim_task("worker-one")
        with db.connect() as connection:
            connection.execute(
                "UPDATE tasks SET lease_owner = ? WHERE id = ?",
                ("worker-two", task_id),
            )
        self.assertFalse(
            worker._save_progress(
                task_id, [{"title": "stale", "result": "must not persist"}], "worker-one"
            )
        )
        self.assertTrue(worker._is_cancelled(task_id, "worker-one"))
        self.assertFalse(worker._is_cancelled(task_id, "worker-two"))

    def test_expired_worker_cannot_write_even_before_reclaim(self):
        task_id = self.add_approved_task()
        worker.claim_task("worker-one")
        with db.connect() as connection:
            connection.execute(
                "UPDATE tasks SET lease_until = datetime('now', '-1 second') WHERE id = ?",
                (task_id,),
            )
        self.assertTrue(worker._is_cancelled(task_id, "worker-one"))
        self.assertFalse(
            worker._save_progress(
                task_id, [{"title": "late", "result": "must not persist"}], "worker-one"
            )
        )

    def test_worker_executes_text_steps_and_persists_progress(self):
        task_id = self.add_approved_task()
        task = worker.claim_task("test-worker")
        fake_client = Mock()
        fake_client.chat.completions.create.side_effect = [
            SimpleNamespace(choices=[SimpleNamespace(message=SimpleNamespace(content="关键点已整理"))]),
            SimpleNamespace(choices=[SimpleNamespace(message=SimpleNamespace(content="结论已形成"))]),
        ]
        worker.execute_task(task, fake_client, "test-worker")
        with db.connect() as connection:
            row = connection.execute(
                "SELECT status, result, progress_json FROM tasks WHERE id = ?", (task_id,)
            ).fetchone()
        self.assertEqual(row["status"], "completed")
        self.assertIn("关键点已整理", row["result"])
        self.assertEqual(len(json.loads(row["progress_json"])), 2)
        self.assertEqual(fake_client.chat.completions.create.call_count, 2)

    def test_worker_requeues_failed_attempt_with_backoff(self):
        task_id = self.add_approved_task()
        task = worker.claim_task("test-worker")
        fake_client = Mock()
        fake_client.chat.completions.create.side_effect = RuntimeError("temporary failure")
        worker.execute_task(task, fake_client, "test-worker")
        with db.connect() as connection:
            row = connection.execute(
                "SELECT status, attempts, last_error, lease_until FROM tasks WHERE id = ?",
                (task_id,),
            ).fetchone()
        self.assertEqual(row["status"], "queued")
        self.assertEqual(row["attempts"], 1)
        self.assertEqual(row["last_error"], "RuntimeError")
        self.assertTrue(row["lease_until"])

    def test_expired_worker_lease_is_recovered(self):
        task_id = self.add_approved_task()
        first = worker.claim_task("worker-one")
        self.assertEqual(first["id"], task_id)
        with db.connect() as connection:
            connection.execute(
                "UPDATE tasks SET lease_until = datetime('now', '-1 second') WHERE id = ?",
                (task_id,),
            )
        second = worker.claim_task("worker-two")
        self.assertEqual(second["id"], task_id)
        self.assertEqual(second["attempts"], 2)


if __name__ == "__main__":
    unittest.main()
