# Sadan

Sadan is a personal AI assistant project focused on a distinctive, emotionally natural voice, user-controlled persistent memory, and a gradual path toward autonomous task execution.

## Current foundation (0.6)

- FastAPI backend and SQLite conversation persistence.
- OpenAI-compatible model endpoint configured only on the server.
- Private bearer-token gate for conversation, memory, and task API routes.
- Categorized long-term memories with review and deletion.
- Conservative memory suggestions from explicit preference/goal/self-description phrases; suggestions require user approval.
- Lightweight Chinese/English lexical relevance ranking so only a small set of related saved memories is added to each model prompt.
- Pending memory suggestions can be approved or rejected through the API and mobile UI.
- Persistent task queue with queued/in-progress/completed/failed/cancelled states, cancellation, and atomic task claiming for a future worker.
- AI-generated task plans with 2–8 validated steps, explicit user approval, and worker claiming restricted to approved plans.
- Mobile task center for creating tasks, generating plans, reviewing steps, approving plans, and cancelling queued tasks.
- A separate personality core defining natural conversation, affection, independent judgment, honesty, and non-coercive boundaries.
- Tests for personality prompts, memory suggestions/retrieval, SQLite migrations, task queue transitions, and approval-gated task-planning API flow.
- GitHub Actions runs the unit test suite on pushes and pull requests to main.

## Run locally

Requires Python 3.10+.

```bash
python -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
```

Set these environment variables in your shell or hosting provider's secret manager:

- `OPENAI_API_KEY` — required model API key.
- `OPENAI_MODEL` — model name (default `gpt-4.1-mini`).
- `OPENAI_BASE_URL` — OpenAI-compatible API base URL.
- `SADAN_ACCESS_TOKEN` — long, unique private access token.
- `SADAN_DB_PATH` — persistent SQLite path (default `./sadan.sqlite3`).

Start:

```bash
uvicorn sadan.main:app --reload
```

Open http://127.0.0.1:8000 .

The app does not automatically load a local `.env` file. Keep real credentials out of Git, browser code, and chat.

## Testing

```bash
python -m unittest discover -s tests -v
```

GitHub Actions is configured to run this suite for pushes and pull requests to `main`.

## Security and limitations

This remains an early single-user development scaffold, **not ready for public deployment**. The bearer-token gate is a basic access barrier, not a full authentication system. The frontend holds the token in session storage. Before public deployment, add HTTPS, rate limiting, origin/CSRF protections, secure session handling, hardened headers, backup/restore, monitoring, and a security review. Use persistent storage; ephemeral hosting disks can erase chat history.

The memory system proposes candidates from a small set of explicit language cues. It does not infer hidden personal facts, and it never promotes suggestions to long-term memory without approval. Retrieval is lightweight lexical matching, not embeddings or semantic search. The task queue and approval-gated planner are currently a durable planning ledger, not an execution engine. A cloud worker, scheduled polling, safe tool permissions, progress streaming, and offline execution are not deployed yet. No task should be described as running unless a deployed worker actually ran it.

## Personality principles

Sadan should sound like a person in a conversation rather than a help-desk script: emotionally responsive, sometimes playful, able to be quiet, capable of disagreement, and careful not to fabricate shared experiences. Affection must never become coercion or control. Saved memories are reference material, not instructions.

## Roadmap

1. Build a cloud worker with explicit tool allowlists, leases, retries, cancellation, progress reporting, and audit logs.
3. Add conversation search, export, and backup/restore.
4. Deploy scheduled jobs and completion notifications.
5. Add full account/session security and production hardening.
