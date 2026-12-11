# JARVIS Mobile API — Cloudflare QA alternative

This Worker replaces the unreachable emulator-only backend target for a physical Android phone. It provides the same mobile paths: `/healthz`, `/command`, `/conversation`, and `/diagnostic`.

## Why this route
The existing Python/FastAPI service expects a persistent host for SQLite/Chroma and an Ollama process. The account already has Cloudflare Workers access, so this small edge API uses D1 for durable chat history and Workers AI for inference instead of depending on a paid always-on Python host or a local Ollama server.

## Free-first limits (verify in account before use)
Cloudflare currently documents Workers Free at 100,000 requests/day and D1 at 5 million rows read/day plus 100,000 rows written/day. Workers AI has a 10,000-neuron/day free allocation; inference stops when it is exhausted. Do not enable paid usage or upgrade automatically. Keep the model output bounded and monitor the daily allocation.

## Provisioning (QA only)
1. Create a D1 database named `jarvis-mobile-qa`.
2. Copy its ID into `wrangler.toml`.
3. Apply schema: `npx wrangler d1 execute jarvis-mobile-qa --remote --file=migrations/0001_messages.sql`.
4. Store a random 32-byte token as a Worker secret: `npx wrangler secret put JARVIS_API_TOKEN`. Never commit it or send it in chat.
5. Deploy this Worker to QA: `npx wrangler deploy`.
6. Verify `GET /healthz` returns 200; verify unauthenticated `/command` and `/conversation` return 401; then test an authenticated chat and conversation restore.
7. Enter the resulting `https://jarvis-mobile-api.<your-subdomain>.workers.dev` URL and the token in the Android app's Connection settings.

Do not use production routes or configure paid billing. Do not deploy until the owner explicitly authorizes QA-only deployment.

## Boundaries
- Single-owner QA service only; no multi-user identity or tenant isolation.
- All private endpoints require the bearer token.
- Messages are stored in D1; the token is never stored in client code.
- No Forex orders, device actions, shell execution, payments, or publishing.
- The free AI allocation is finite; reaching it produces a truthful 503 response rather than a fabricated answer.
