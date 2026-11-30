import unittest
from types import SimpleNamespace
from unittest.mock import patch

from fastapi.testclient import TestClient

from sadan import main


class OpenRouterProxyTests(unittest.TestCase):
    def test_proxy_forwards_key_and_strict_zdr_without_persisting(self):
        captured = {}
        fake_response = SimpleNamespace(
            choices=[SimpleNamespace(message=SimpleNamespace(content="连接成功。"))],
            model="free/test-model",
        )
        fake_client = SimpleNamespace(
            chat=SimpleNamespace(
                completions=SimpleNamespace(
                    create=lambda **kwargs: captured.update(kwargs) or fake_response
                )
            )
        )
        payload = main.OpenRouterProxyInput(
            api_key="sk-or-v1-test-key-not-real",
            messages=[main.ProxyMessage(role="user", content="你好")],
            require_zdr=True,
        )

        with patch.object(main, "OpenAI", return_value=fake_client) as client_factory:
            result = main.openrouter_chat_proxy(payload)

        client_factory.assert_called_once_with(
            api_key="sk-or-v1-test-key-not-real",
            base_url="https://openrouter.ai/api/v1",
            timeout=55.0,
            max_retries=0,
        )
        self.assertEqual(
            captured["extra_body"]["provider"],
            {"data_collection": "deny", "zdr": True},
        )
        self.assertEqual(result, {"content": "连接成功。", "model": "free/test-model"})

    def test_proxy_fallback_keeps_collection_denied_without_zdr(self):
        captured = {}
        fake_response = SimpleNamespace(
            choices=[SimpleNamespace(message=SimpleNamespace(content="ok"))],
            model="free/test-model",
        )
        fake_client = SimpleNamespace(
            chat=SimpleNamespace(
                completions=SimpleNamespace(
                    create=lambda **kwargs: captured.update(kwargs) or fake_response
                )
            )
        )
        payload = main.OpenRouterProxyInput(
            api_key="sk-or-v1-test-key-not-real",
            messages=[main.ProxyMessage(role="user", content="test")],
            require_zdr=False,
        )

        with patch.object(main, "OpenAI", return_value=fake_client):
            main.openrouter_chat_proxy(payload)

        self.assertEqual(
            captured["extra_body"]["provider"],
            {"data_collection": "deny"},
        )

    def test_cors_preflight_allows_only_sadan_frontend_origin(self):
        client = TestClient(main.app)
        response = client.options(
            "/api/openrouter/chat",
            headers={
                "Origin": "https://sadan-window-preview.onrender.com",
                "Access-Control-Request-Method": "POST",
                "Access-Control-Request-Headers": "content-type",
            },
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            response.headers.get("access-control-allow-origin"),
            "https://sadan-window-preview.onrender.com",
        )
        self.assertIn("POST", response.headers.get("access-control-allow-methods", ""))


if __name__ == "__main__":
    unittest.main()
