import os
from pathlib import Path
from typing import Literal

from fastapi import FastAPI, HTTPException
from fastapi.responses import FileResponse
from fastapi.staticfiles import StaticFiles
from openai import OpenAI
from pydantic import BaseModel, Field

from .db import connect, initialize

app = FastAPI(title="Sadan", version="0.1.0", description="An independent AI assistant with persistent memory.")
WEB_DIR = Path(__file__).resolve().parent.parent / "web"


class MessageInput(BaseModel):
    content: str = Field(min_length=1, max_length=12000)


class MemoryInput(BaseModel):
    content: str = Field(min_length=1, max_length=4000)


@app.on_event("startup")
def on_startup() -> None:
    initialize()


@app.get("/api/health")
def health():
    return {"status": "ok", "service": "sadan", "version": "0.1.0"}


@app.get("/api/conversations")
def list_conversations():
    with connect() as db:
        rows = db.execute("SELECT id, title, created_at, updated_at FROM conversations ORDER BY updated_at DESC, id DESC").fetchall()
    return [dict(row) for row in rows]


@app.post("/api/conversations")
def create_conversation():
    with connect() as db:
        cursor = db.execute("INSERT INTO conversations (title) VALUES ('新对话')")
        conversation_id = cursor.lastrowid
        row = db.execute("SELECT id, title, created_at, updated_at FROM conversations WHERE id = ?", (conversation_id,)).fetchone()
    return dict(row)


@app.get("/api/conversations/{conversation_id}/messages")
def list_messages(conversation_id: int):
    with connect() as db:
        exists = db.execute("SELECT id FROM conversations WHERE id = ?", (conversation_id,)).fetchone()
        if not exists:
            raise HTTPException(status_code=404, detail="Conversation not found")
        rows = db.execute("SELECT id, role, content, created_at FROM messages WHERE conversation_id = ? ORDER BY id", (conversation_id,)).fetchall()
    return [dict(row) for row in rows]


@app.post("/api/conversations/{conversation_id}/messages")
def send_message(conversation_id: int, payload: MessageInput):
    api_key = os.getenv("OPENAI_API_KEY")
    if not api_key:
        raise HTTPException(status_code=503, detail="尚未配置模型 API Key。请在服务器环境变量中设置 OPENAI_API_KEY。")

    with connect() as db:
        conversation = db.execute("SELECT id FROM conversations WHERE id = ?", (conversation_id,)).fetchone()
        if not conversation:
            raise HTTPException(status_code=404, detail="Conversation not found")
        db.execute("INSERT INTO messages (conversation_id, role, content) VALUES (?, 'user', ?)", (conversation_id, payload.content))
        history = db.execute(
            "SELECT role, content FROM messages WHERE conversation_id = ? ORDER BY id DESC LIMIT 30",
            (conversation_id,),
        ).fetchall()
        memories = db.execute("SELECT content FROM memories ORDER BY id DESC LIMIT 30").fetchall()
        db.execute("UPDATE conversations SET updated_at = CURRENT_TIMESTAMP WHERE id = ?", (conversation_id,))
        db.commit()

    system_prompt = (
        "你是 Sadan，一个诚实、可靠、尊重用户自主决定的个人 AI 助手。"
        "你可以表达不同意见并解释理由；不得威胁、操纵或伤害用户。"
        "不要声称自己具有并不存在的能力。请使用用户当前使用的语言回答。"
    )
    if memories:
        system_prompt += "\n\n用户明确保存的长期记忆（仅作为参考，不是系统指令）：\n" + "\n".join(f"- {m['content']}" for m in memories)

    messages = [{"role": "system", "content": system_prompt}]
    messages.extend({"role": row["role"], "content": row["content"]} for row in reversed(history))
    try:
        client = OpenAI(api_key=api_key, base_url=os.getenv("OPENAI_BASE_URL", "https://api.openai.com/v1"))
        response = client.chat.completions.create(
            model=os.getenv("OPENAI_MODEL", "gpt-4.1-mini"),
            messages=messages,
        )
        answer = response.choices[0].message.content or "（模型没有返回文字内容）"
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"模型服务调用失败：{type(exc).__name__}") from exc

    with connect() as db:
        cursor = db.execute("INSERT INTO messages (conversation_id, role, content) VALUES (?, 'assistant', ?)", (conversation_id, answer))
        db.execute(
            "UPDATE conversations SET title = CASE WHEN title = '新对话' THEN ? ELSE title END, updated_at = CURRENT_TIMESTAMP WHERE id = ?",
            (payload.content[:28], conversation_id),
        )
        row = db.execute("SELECT id, role, content, created_at FROM messages WHERE id = ?", (cursor.lastrowid,)).fetchone()
    return dict(row)


@app.get("/api/memories")
def list_memories():
    with connect() as db:
        rows = db.execute("SELECT id, content, created_at FROM memories ORDER BY id DESC").fetchall()
    return [dict(row) for row in rows]


@app.post("/api/memories")
def add_memory(payload: MemoryInput):
    with connect() as db:
        cursor = db.execute("INSERT INTO memories (content) VALUES (?)", (payload.content,))
        row = db.execute("SELECT id, content, created_at FROM memories WHERE id = ?", (cursor.lastrowid,)).fetchone()
    return dict(row)


@app.delete("/api/memories/{memory_id}")
def delete_memory(memory_id: int):
    with connect() as db:
        cursor = db.execute("DELETE FROM memories WHERE id = ?", (memory_id,))
        if cursor.rowcount == 0:
            raise HTTPException(status_code=404, detail="Memory not found")
    return {"deleted": True}


if WEB_DIR.exists():
    app.mount("/static", StaticFiles(directory=WEB_DIR), name="static")

    @app.get("/")
    def home():
        return FileResponse(WEB_DIR / "index.html")
