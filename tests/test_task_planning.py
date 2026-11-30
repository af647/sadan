import os
import tempfile
import unittest
from types import SimpleNamespace
from unittest.mock import patch

from sadan import db, main


class TaskPlanningApiTests(unittest.TestCase):
    def setUp(self):
        self.tempdir = tempfile.TemporaryDirectory()
        self.original_path = db.DB_PATH
        db.DB_PATH = os.path.join(self.tempdir.name, "sadan.sqlite3")
        db.initialize()
        self.env = patch.dict(
            os.environ,
            {"OPENAI_API_KEY": "test-key", "SADAN_ACCESS_TOKEN": "test-token"},
        )
        self.env.start()

    def tearDown(self):
        self.env.stop()
        db.DB_PATH = self.original_path
        self.tempdir.cleanup()

    def test_task_requires_plan_and_explicit_approval_before_claim(self):
        task = main.create_task(main.TaskInput(title="整理项目", description="检查代码并列出下一步"))
        task_id = task["id"]

        self.assertIsNone(main.claim_next_task()["task"])

        fake_response = SimpleNamespace(
            choices=[
                SimpleNamespace(
                    message=SimpleNamespace(
                        content='{"steps":[{"title":"检查现状","detail":"阅读项目结构"},'
                        '{"title":"整理问题","detail":"列出风险和改进项"}]}'
                    )
                )
            ]
        )
        fake_client = SimpleNamespace(
            chat=SimpleNamespace(
                completions=SimpleNamespace(create=lambda **kwargs: fake_response)
            )
        )
        with patch.object(main, "OpenAI", return_value=fake_client):
            planned = main.create_task_plan(task_id)

        self.assertEqual(planned["plan_status"], "pending")
        self.assertEqual(len(planned["plan"]), 2)
        self.assertIsNone(main.claim_next_task()["task"])

        approved = main.approve_task_plan(task_id)
        self.assertEqual(approved["plan_status"], "approved")
        claimed = main.claim_next_task()["task"]
        self.assertEqual(claimed["id"], task_id)
        self.assertEqual(claimed["status"], "in_progress")

    def test_plan_with_too_few_steps_is_rejected(self):
        task = main.create_task(main.TaskInput(title="简单目标"))
        fake_response = SimpleNamespace(
            choices=[
                SimpleNamespace(
                    message=SimpleNamespace(
                        content='{"steps":[{"title":"只有一步","detail":"不够"}]}'
                    )
                )
            ]
        )
        fake_client = SimpleNamespace(
            chat=SimpleNamespace(
                completions=SimpleNamespace(create=lambda **kwargs: fake_response)
            )
        )
        with patch.object(main, "OpenAI", return_value=fake_client):
            with self.assertRaises(main.HTTPException) as caught:
                main.create_task_plan(task["id"])
        self.assertEqual(caught.exception.status_code, 502)


if __name__ == "__main__":
    unittest.main()
