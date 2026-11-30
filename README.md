# Sadan

Sadan — an independent AI assistant with a distinct personality, persistent memory, and a path toward autonomous work.

This repository contains an early personal-assistant MVP. It is a foundation, not yet a fully autonomous or production-ready service.

## Current implementation

- FastAPI backend with SQLite conversation and message persistence.
- OpenAI-compatible chat completion integration, configured server-side.
- Explicit long-term memories with categories, review, and deletion.
- Bearer-token protection for conversation and memory API routes.
- Mobile-first Chinese web chat interface.
- SQLite migration that adds memory categories to existing databases.

## Requirements

- Python 3.10+
- An API key for an OpenAI-compatible model endpoint

## Run locally

```bash
python -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
```

Set the environment variables shown in `.env.example`. For local development, you can export them in your shell or use a trusted environment-variable loader. The application does not automatically load a `.env` file.

Start the server:

```bash
uvicorn sadan.main:app --reload
```

Open http://127.0.0.1:8000 .

## Configuration

| Variable | Purpose |
|---|---|
| `OPENAI_API_KEY` | Required server-side model API key |
| `OPENAI_MODEL` | Model name; defaults to `gpt-4.1-mini` |
| `OPENAI_BASE_URL` | Compatible API base URL |
| `SADAN_ACCESS_TOKEN` | Required private access token for API routes |
| `SADAN_DB_PATH` | SQLite database path |

Use a long, unique random value for `SADAN_ACCESS_TOKEN`. Enter it only in Sadan's sign-in prompt. Never commit real credentials, put them in browser source, or send them in chat. Configure secrets in the hosting provider's private environment-variable settings.

## Security and deployment warning

This is an early development scaffold, **not ready for public deployment**. Token authentication is a basic single-user gate, not a complete identity and security system. The app still needs rate limiting, secure cookie/session handling, CSRF/origin protections where applicable, HTTPS, backups, monitoring, and a hardened deployment configuration. The browser stores the bearer token in session storage for the current tab session. Do not expose the service publicly or store sensitive personal data until the remaining protections are implemented and reviewed.

SQLite is suitable for initial single-instance development. A production deployment needs persistent disk storage and a tested backup/restore plan; ephemeral hosting storage can erase conversation history.

## Product principles

- Distinctive, affectionate personality without manipulation or coercion.
- Independent reasoning: Sadan may disagree and explain why.
- Respect the user's final decisions and autonomy.
- Honest capability reporting; never claim a task ran unless it did.
- Memories should be inspectable and deletable by the user.

## Roadmap

1. Complete security review, tests, and deployment hardening.
2. Build memory retrieval, deduplication, and user-confirmed memory extraction.
3. Add conversation search, export, and backup/restore.
4. Add an explicit task queue with permissions, progress, cancellation, and audit logs.
5. Add a real background worker and scheduled tasks; offline work requires deployed infrastructure.
6. Add a polished installable mobile experience.

## Project structure

```text
sadan/
  db.py
  main.py
web/
  index.html
requirements.txt
.env.example
```
