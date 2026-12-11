# JARVIS Mobile API — Cloudflare QA alternative

This Worker replaces the unreachable emulator-only backend target for a physical Android phone. It provides `/healthz`, `/command`, `/conversation`, `/diagnostic`, and a single-use `/pair` flow for transferring the server-held bearer token to the owner device.

## Why this route
The existing Python/FastAPI service expects a persistent host for SQLite/Chroma and an Ollama process. The account already has Cloudflare Workers access, so this small edge API uses D1 for durable chat history and Workers AI for inference instead of depending on a paid always-on Python host or a local Ollama server.

## Free-first limits (verify in account before use)
Cloudflare currently documents Workers Free at 100,000 requests/day and D1 at 5 million rows read/day plus 100,000 rows written/day. Workers AI has a 10,000-neuron/day free allocation; inference stops when it is exhausted. Do not enable paid usage or upgrade automatically. Keep the model output bounded and monitor the daily allocation.

## Provisioning (QA only)
1. Create a D1 database named `jarvis-mobile-qa`.
2. Copy its ID into `wrangler.toml`.
3. Apply both schemas: `npx wrangler d1 execute jarvis-mobile-qa --remote --file=migrations/0001_messages.sql` and `npx wrangler d1 execute jarvis-mobile-qa --remote --file=migrations/0002_pairing_codes.sql`.
4. Store a random 32-byte token as a Worker secret: `npx wrangler secret put JARVIS_API_TOKEN`. Never commit it or send it in chat.
5. Deploy this Worker to QA: `npx wrangler deploy`.
6. Create a random one-time pairing code locally, store only its SHA-256 hash in `pairing_codes` with a 30-minute expiry, and give the code to the owner privately. The owner enters it at `/pair`; the code is consumed once and the server returns the bearer token. Never put the permanent token in source control or chat.
7. Verify `GET /healthz` returns 200; verify unauthenticated `/diagnostic`, `/command`, and `/conversation` return 401; then test authenticated diagnostics, chat, and conversation restore.
8. Enter the resulting `https://jarvis-mobile-api.<your-subdomain>.workers.dev` URL and the token in the Android app's Connection settings.

Do not use production routes or configure paid billing. Do not deploy until the owner explicitly authorizes QA-only deployment.

## Boundaries
- Single-owner QA service only; no multi-user identity or tenant isolation.
- All private endpoints except the single-use `/pair` exchange require the bearer token.
- Pairing codes are SHA-256 hashed, expire after 30 minutes, and can be consumed once.
- Messages are stored in D1; the token is never stored in client code.
- No Forex orders, device actions, shell execution, payments, or publishing.
- The free AI allocation is finite; reaching it produces a truthful 503 response rather than a fabricated answer.
