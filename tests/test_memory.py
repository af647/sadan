import unittest

from sadan.memory import rank_memories, suggest_memories


class MemoryTests(unittest.TestCase):
    def test_explicit_preferences_become_reviewable_suggestions(self):
        suggestions = suggest_memories("我喜欢自然一点的中文交流方式。")
        self.assertEqual(len(suggestions), 1)
        self.assertEqual(suggestions[0]["category"], "preference")

    def test_goal_can_be_suggested_without_being_saved_automatically(self):
        suggestions = suggest_memories("我的目标是学会英语口语。")
        self.assertEqual(suggestions[0]["category"], "goal")

    def test_sensitive_credential_text_is_never_suggested(self):
        self.assertEqual(suggest_memories("我的密码是 abc123456。"), [])

    def test_ordinary_chat_is_not_suggested(self):
        self.assertEqual(suggest_memories("今天天气不错。"), [])

    def test_sensitive_personal_topics_are_not_suggested(self):
        self.assertEqual(suggest_memories("我目前正在服用某种药物。"), [])

    def test_suggestion_stops_at_sentence_boundary(self):
        suggestions = suggest_memories("我喜欢自然的交流。今天去散步。")
        self.assertEqual(suggestions[0]["content"], "我喜欢自然的交流")

    def test_retrieval_returns_only_relevant_notes(self):
        memories = [
            {"category": "preference", "content": "喜欢自然的中文交流"},
            {"category": "goal", "content": "学习英语口语"},
        ]
        result = rank_memories("我想练习英语口语", memories)
        self.assertEqual([item["category"] for item in result], ["goal"])

    def test_retrieval_limit_is_respected(self):
        memories = [{"content": f"英语口语学习计划 {i}"} for i in range(12)]
        self.assertEqual(len(rank_memories("英语口语", memories, limit=5)), 5)


if __name__ == "__main__":
    unittest.main()
