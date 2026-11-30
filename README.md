# Sadan

Sadan — an independent AI assistant with persistent memory.

This repository now contains the first runnable MVP scaffold: a FastAPI backend, SQLite persistence, a mobile-friendly web chat, and explicit user-managed long-term memories.

## Current capabilities

- Create conversations and store message history in SQLite.
- Send chat messages to an OpenAI-compatible Chat Completions endpoint from the server.
- Configure the model, API base URL, and database path through environment variables.
- Add, list, and delete explicit memory notes.
- Use a responsive Chinese-first web interface on mobile.

## Requirements

- Python 3.10+
- An API key for a compatible model endpoint

## Run locally

```bash
python -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env
```

Set `OPENAI_API_KEY` in your environment (or load the values from `.env` with your preferred environment manager), then start the server:

```bash
uvicorn sadan.main:app --reload
```

Open http://127.0.0.1:8000 .

## Configuration

| Variable | Purpose | Default |
|---|---|---|
| `OPENAI_API_KEY` | Server-side model API key | Required for chat |
| `OPENAI_MODEL` | Model name | `gpt-4.1-mini` |
| `OPENAI_BASE_URL` | OpenAI-compatible API base URL | `https://api.openai.com/v1` |
| `SADAN_DB_PATH` | SQLite database file | `./sadan.sqlite3` |

Never put real API keys in source code, the browser, or committed files.

## Important security status

This is an early development scaffold, **not yet ready for public deployment**. Authentication, per-user data isolation, rate limiting, HTTPS/reverse-proxy configuration, backups, and deployment hardening have not been implemented. Do not expose this server to the public internet or store sensitive personal data in it until those protections are added.

## Roadmap

1. Add authentication and private user data isolation.
2. Add memory review, edit, and deletion controls in the interface.
3. Add a safer memory extraction/confirmation workflow.
4. Add deployment configuration and persistent storage/backup strategy.
5. Add tests, observability, and background task scheduling.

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
