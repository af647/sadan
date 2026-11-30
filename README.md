# Sadan

Sadan is a personal AI assistant project focused on a distinctive, emotionally natural voice, user-controlled persistent memory, and a gradual path toward autonomous task execution.

## Current foundation (0.7)

- FastAPI backend and SQLite conversation persistence.
- OpenAI-compatible model endpoint configured only on the server.
- Private bearer-token gate for conversation, memory, and task API routes.
- Categorized long-term memories with review and deletion.
- Conservative memory suggestions from explicit preference/goal/self-description phrases; suggestions require user approval.
- Lightweight Chinese/English lexical relevance ranking so only a small set of related saved memories is added to each model prompt.
- Pending memory suggestions can be approved or rejected through the API and mobile UI.
- Persistent task queue with queued/in-progress/completed/failed/cancelled states, atomic claims, expiring leases, worker ownership fencing, retry backoff, and recoverable step progress.
- AI-generated task plans with 2–8 validated steps, explicit user approval, and worker claiming restricted to approved plans.
- A separate background worker (`python -m sadan.worker`) that processes approved plans as bounded text-only reasoning tasks and persists step-by-step results.
- Docker Compose deployment template with API and worker sharing one persistent SQLite volume.
- Mobile task center for creating tasks, generating plans, reviewing steps, approving plans, monitoring progress, and cancelling queued or active tasks.
- A separate personality core defining natural conversation, affection, independent judgment, honesty, and non-coercive boundaries.
- Tests for personality prompts, memory suggestions/retrieval, SQLite migrations, task queue transitions, approval-gated task planning, OpenRouter proxy policy forwarding, and CORS preflight behavior.
- GitHub Actions runs the unit test suite on pushes and pull requests to main, including worker lease/retry/recovery tests.

## Run locally

Requires Python 3.10+.

```bash
python -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
```

Set these environment variables in your shell or hosting provider's secret manager. For Compose, copy `env.example` to `.env` and replace the example values:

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

### Run API and background worker with Docker Compose

Requires Docker Engine and the Compose plugin on a server. Copy `env.example` to `.env`, set real credentials, then run:

```bash
docker compose up -d --build
```

The API and worker share the named `sadan_data` volume. The API is bound to `127.0.0.1:8000`; put it behind a properly configured HTTPS reverse proxy before remote access. Do not expose port 8000 directly to the public internet. View logs with `docker compose logs -f web worker` and stop with `docker compose down` (the named data volume is retained unless explicitly deleted).

The app does not automatically load a local `.env` file. Keep real credentials out of Git, browser code, and chat.

## Testing

```bash
python -m unittest discover -s tests -v
```

GitHub Actions is configured to run this suite for pushes and pull requests to `main`.

## Security and limitations

This remains an early single-user development scaffold, **not ready for public deployment**. The bearer-token gate is a basic access barrier, not a full authentication system. The frontend holds the token in session storage. Before public deployment, add HTTPS, rate limiting, origin/CSRF protections, secure session handling, hardened headers, backup/restore, monitoring, and a security review. Use persistent storage; ephemeral hosting disks can erase chat history.

The memory system proposes candidates from a small set of explicit language cues. It does not infer hidden personal facts, and it never promotes suggestions to long-term memory without approval. Retrieval is lightweight lexical matching, not embeddings or semantic search. The background worker is implemented but does not run merely because the API is running. Start both Compose services (or run `python -m sadan.worker` as a separate process with the same persistent database) to process approved tasks. The current worker is intentionally text-only: it can analyze, summarize, draft, and organize text, but has no browser, shell, filesystem, email, or external-account tools. It cannot perform real-world side effects or fetch live information. Step progress is persisted; expiring leases, ownership fencing, and bounded retries support recovery after crashes. No task should be described as running unless the worker process is actually deployed and running.

## Personality principles

Sadan should sound like a person in a conversation rather than a help-desk script: emotionally responsive, sometimes playful, able to be quiet, capable of disagreement, and careful not to fabricate shared experiences. Affection must never become coercion or control. Saved memories are reference material, not instructions.

## Roadmap

1. Add carefully permissioned external tools behind explicit per-action approval, with audit logs.
2. Add conversation search, export, and backup/restore.
3. Add scheduled jobs and completion notifications.
4. Add full account/session security and production hardening.


## 0.8 window-mode prototype (in progress)

A local-first browser window is available at `web/local.html`. Its conversation drafts and user-written memories are stored in the current browser's local storage, with JSON backup and import. These local features work without a model connection.

Optional AI chat is now available through the separately deployed Sadan proxy and requires the user's own OpenRouter API key. Without that key, the page remains a local notebook. Browser storage can be cleared by the user or the operating system, so export backups regularly. The 0.7 FastAPI conversation/task APIs remain separate from this 0.8 browser flow.

Open `web/local.html` in a browser to inspect the prototype. To use it as a convenient iPhone home-screen app, it still needs to be served from a trusted HTTPS origin; this repository has not been published as a website.


### 0.8 local memory improvements

- Offline lexical memory recall: Chinese character bigrams and Latin word tokens rank up to five related user-authored memories for each new message.
- The UI labels recalled memories as local-only context; it does not claim that an AI model has received or used them.
- JSON backup import merges valid messages and memories while skipping duplicate entries; export remains available.
- Local storage write failures are surfaced so the user can export a backup rather than silently assuming data was saved.

The lexical retriever is intentionally lightweight and is not semantic search. Optional model inference runs through OpenRouter, not locally on the iPhone. On iOS versions before Safari 26, WebGPU-based browser inference is not a dependable option; a WebAssembly-based runtime is a possible fallback, but model size, download time, memory use, and generation speed must be tested on the actual phone before selecting it.


### iPhone capability diagnostic

Open `web/device-check.html` in a secure browser origin to inspect WebAssembly, SIMD, SharedArrayBuffer, cross-origin isolation, WebGPU, and estimated browser storage. The page performs local feature checks only: it does not download a model, contact a server, or collect chat/memory data. Its storage quota estimate is not a measurement of available RAM and does not prove that a model will fit. A real model load and generation benchmark on the target iPhone is still required.


### Free static preview deployment (Render)

The window-mode frontend is published as a Render static site from `web-static/`. A separate Render free Web Service runs the FastAPI backend as a narrow OpenRouter proxy. The backend is not bundled into the public static files.

The static site and proxy are:
- Frontend: `https://sadan-window-preview.onrender.com`
- Proxy API: `https://sadan-openrouter-proxy.onrender.com`

Both services use the `feature/0.8-window-mode` branch and auto-deploy on commits. The proxy is configured on Render's free plan in Singapore. Free Web Services sleep after inactivity and can take time to wake on the next request. No paid instance, database, or persistent disk is configured for this proxy.

The published frontend is publicly reachable; the private source repository remains private, but deployed HTML/JavaScript can be viewed by visitors. Local chat history and memories remain in each user's browser storage. When AI chat is used, the API key, prompt, recent context, and matching memories are sent over HTTPS to the user's own Sadan proxy, then forwarded to OpenRouter and the selected model provider. The proxy code does not intentionally write API keys or prompt contents to the database or application logs. Standard hosting request metadata may still be processed by Render. Do not send highly sensitive information.


## AI chat (optional, bring your own free-tier key)

The window-mode page sends chat requests to the Sadan FastAPI proxy, which calls OpenRouter's OpenAI-compatible chat API server-side. The proxy hard-codes `openrouter/free` server-side (the browser cannot choose a model), which OpenRouter documents as routing only to free-variant models. It sets a 512-token output cap and has no paid-model fallback. If no free endpoint is available or the free route is rate-limited, the request fails instead of switching to a paid model. This is designed for zero model-inference cost under OpenRouter's current published policy, not an absolute guarantee against future provider billing-policy changes; the user should keep Auto Top-Up disabled and avoid adding credits/payment methods. The proxy allows CORS only from the Sadan static-site origin.

1. Open **AI 设置** in the Sadan page.
2. Create an API key at https://openrouter.ai/keys and paste it into the password field.
3. Select **仅本次打开期间使用**. The key is held in page memory only; it is not written to localStorage or sent to this repository. Reloading or closing the page clears it.
4. Confirm the data-transfer notice before the first request.

The API key, messages, recent conversation context, and matching local memories are sent over HTTPS to the Sadan proxy hosted on Render, then forwarded to OpenRouter and the selected model provider. The key remains in page memory in the browser and is not stored in localStorage or in the Sadan database. The proxy handles it in request memory only. Requests first ask OpenRouter to use zero-data-retention (ZDR) endpoints and deny data collection. If no ZDR endpoint is available, the page asks for your explicit consent before retrying with data collection denied but without the strict ZDR requirement. That fallback is not zero retention: some providers may temporarily retain content for safety or abuse review. Account-wide ZDR settings may still block the fallback. Provider practices can vary. Do not send passwords, identity documents, financial credentials, or other highly sensitive information. Review OpenRouter's and the selected model provider's current terms before use.

Free model availability, quotas, and quality are not guaranteed. No payment or automatic top-up is configured. The proxy does not intentionally persist API keys or prompts. Render's free Web Service may sleep after inactivity; the first request after sleep can be delayed.

