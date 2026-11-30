"""Conservative memory suggestions and lightweight relevance ranking.

Suggestions are never promoted to long-term memory without user approval.
"""
import re
from collections import Counter

# These cues identify statements the user appears to be explicitly sharing as
# stable preferences, goals, or self-descriptions. This is a suggestion system,
# not an automatic memory writer.
CUES = (
    ("preference", re.compile(r"(?:我喜欢|我不喜欢|我更喜欢|我偏好|我希望以后|我希望你)")),
    ("goal", re.compile(r"(?:我的目标是|我想要|我打算|我正在努力|我计划)")),
    ("fact", re.compile(r"(?:我是|我目前|我现在|我住在|我在.*工作|我的职业是)")),
)
SENSITIVE_HINTS = re.compile(
    r"(?:密码|验证码|银行卡|信用卡|身份证号|护照号|私钥|api.?key|access.?token)",
    re.IGNORECASE,
)


def suggest_memories(message: str) -> list[dict[str, str]]:
    """Return at most two reviewable candidates from an explicit user statement."""
    text = " ".join(message.strip().split())
    if not text or len(text) < 6 or len(text) > 4000 or SENSITIVE_HINTS.search(text):
        return []
    candidates: list[dict[str, str]] = []
    for category, cue in CUES:
        match = cue.search(text)
        if not match:
            continue
        # Keep the original statement so its meaning is not silently rewritten.
        candidate = text[:500]
        if all(item["content"] != candidate for item in candidates):
            candidates.append({"category": category, "content": candidate})
        if len(candidates) == 2:
            break
    return candidates


def _terms(text: str) -> set[str]:
    lowered = text.lower()
    terms = set(re.findall(r"[a-z0-9_]{2,}", lowered))
    cjk = re.findall(r"[\u4e00-\u9fff]+", lowered)
    for chunk in cjk:
        if len(chunk) == 1:
            terms.add(chunk)
        else:
            terms.update(chunk[i:i + 2] for i in range(len(chunk) - 1))
    return terms


def rank_memories(query: str, memories, limit: int = 8):
    """Rank saved notes by lexical overlap; deterministic and dependency-free."""
    query_terms = _terms(query)
    scored = []
    for memory in memories:
        content = memory["content"]
        overlap = len(query_terms & _terms(content))
        if overlap:
            scored.append((overlap, memory))
    scored.sort(key=lambda item: item[0], reverse=True)
    return [memory for _, memory in scored[:limit]]
