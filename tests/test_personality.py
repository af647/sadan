import unittest

from sadan.personality import build_system_prompt


class PersonalityTests(unittest.TestCase):
    def test_prompt_has_distinct_voice_and_boundaries(self):
        prompt = build_system_prompt()
        self.assertIn("你是 Sadan", prompt)
        self.assertIn("独立思考", prompt)
        self.assertIn("亲密不是控制", prompt)
        self.assertIn("不要伪造共同经历", prompt)
        self.assertIn("根据用户明确表达的偏好、纠正和反馈调整交流方式", prompt)
        self.assertIn("单次情绪表达不自动推断为永久偏好", prompt)

    def test_saved_memories_are_included_as_reference(self):
        prompt = build_system_prompt([
            {"category": "preference", "content": "喜欢简洁自然的中文"}
        ])
        self.assertIn("[preference] 喜欢简洁自然的中文", prompt)
        self.assertIn("参考资料", prompt)

    def test_empty_memory_list_is_supported(self):
        self.assertIsInstance(build_system_prompt([]), str)


if __name__ == "__main__":
    unittest.main()
