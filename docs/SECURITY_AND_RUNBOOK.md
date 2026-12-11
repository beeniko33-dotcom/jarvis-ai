# JARVIS Personal AI OS — Security and Runtime Baseline

## Current operating mode

This repository is a personal-assistant prototype, not yet a production multi-tenant operating system. The API is intentionally single-user. Durable SQLite conversation history is implemented, but identity, tenant isolation, per-user memory separation, and role-based authorization are not.

## Security behavior

- In development, the API can run without a bearer token. Bind it to localhost.
- In production, set `JARVIS_ENV=production` and a strong `JARVIS_API_TOKEN` (prefer 32 random bytes encoded as hexadecimal so it is safe in the WebSocket subprotocol). Private endpoints fail closed if the token is absent.
- Set `JARVIS_ALLOWED_ORIGINS` to the exact browser origins that need access. Wildcard origins and credentialed CORS are not used.
- WebSocket messages are acknowledged only to the originating connection; messages are never broadcast to other clients.
- Do not expose the development server directly to the public internet.
- Do not put secrets in source control, client-side JavaScript, logs, or issue comments.

## Explicitly disabled until real integrations exist

- Forex signals and trading: no verified market-data provider is configured. The API refuses to generate market claims or execute trades.
- Device control: no authenticated device connector or approval engine is configured. No device action is performed.
- Security-tool execution: remote command execution is disabled in the API bridge.
- Autonomous background learning: disabled by default; generated placeholder knowledge is not evidence or live research.

## Local API startup

1. Install Python 3.11 or newer.
2. Install API dependencies: `python -m pip install -r requirements-api.txt`.
3. Copy `.env.example` to `.env` and keep development mode bound to localhost.
4. Start: `uvicorn api.bridge:app --host 127.0.0.1 --port 8000`.
5. Check liveness: `GET /healthz`.
6. Check private diagnostics: `GET /diagnostic` (add `Authorization: Bearer <token>` when a token is configured).
7. Retrieve the latest 50 messages: `GET /conversation` (same bearer-token requirement). The SQLite store retains at most 1,000 messages per local conversation; it is single-user and not encrypted at rest.

## Production container

The Docker image starts the FastAPI application with Uvicorn, runs as a non-root user, and exposes only the liveness endpoint without authentication. Production must receive `JARVIS_API_TOKEN` through the deployment platform's secret manager. No deployment is performed by this change.

## Roadmap gates

1. Identity and tenant isolation before multi-user memory.
2. Encrypted data lifecycle, retention controls, and user export/delete operations.
3. Provider registry with timeouts, budgets, provenance, and explicit fallback labels.
4. Agent orchestration with bounded tools and specialist receipts.
5. Approval records with expiry, replay protection, and audit history.
6. Verified finance data and paper-trading simulator only.
7. Device integrations with least-privilege scopes and reversible actions.
8. End-to-end acceptance tests before any public release.

A capability is not considered operational merely because a UI label, configuration flag, or diagnostic string says it is enabled.
