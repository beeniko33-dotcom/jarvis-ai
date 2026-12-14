# JARVIS AI — Personal Assistant Foundation

JARVIS is a local-first personal assistant prototype with a Python runtime, FastAPI bridge, browser HUD, Electron shell, and Flutter mobile client. This repository is the canonical source tree; old duplicate version folders have been removed.

## Current verified scope

- Python assistant runtime with optional local Ollama inference.
- FastAPI command bridge and public liveness endpoint.
- SQLite-backed persistent single-user conversation history (last 1,000 messages per thread), restored by the browser HUD and Flutter client and available as model context.
- Local ChromaDB-backed semantic memory adapter with a configurable 5,000-entry default retention cap.
- Browser HUD with real API diagnostics and optional bearer-token entry.
- Electron shell with renderer isolation and same-origin navigation restrictions.
- Flutter client source.
- CI checks for Python syntax, API safety tests, and Flutter analysis.

The following are deliberately **not enabled** until real integrations and acceptance tests exist:
- Live Forex feeds, signal generation, and all trade execution.
- Device control and computer automation.
- Remote security-tool or shell execution.
- Live web research and multi-agent external actions.
- Autonomous self-modification.

JARVIS does not claim a capability is working because a UI label or configuration flag says so.

## Local development

Use Python 3.11 or newer.

```bash
python -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip
python -m pip install -r requirements-api.txt pytest httpx
cp .env.example .env
uvicorn api.bridge:app --host 127.0.0.1 --port 8000
```

Open http://127.0.0.1:8000. The development server is intended for localhost only. The public `/healthz` endpoint reports liveness; `/diagnostic`, `/command`, and `/conversation` require a bearer token when one is configured.

For local Ollama chat, install Ollama separately, pull the configured model (default `llama3`), and start the Ollama service. The API will truthfully report a degraded/fallback runtime if optional dependencies are unavailable. The browser and mobile clients can restore the latest 50 single-user conversation messages from the authenticated `/conversation` endpoint. Desktop microphone wake-word mode is disabled by default; setting `JARVIS_CLOUD_SPEECH_ENABLED=true` explicitly enables Google speech recognition, which may transmit microphone audio to Google.

## Cloudflare QA mobile API alternative

The original FastAPI/Ollama service requires a persistent Python host and local model runtime. For a free-first physical Android connection, a separate Cloudflare Worker implementation is available in `cloudflare/jarvis-mobile-api/`. It exposes the mobile-compatible `/healthz`, `/command`, `/conversation`, and `/diagnostic` endpoints, uses D1 for durable chat history, and Workers AI for inference. It is single-owner QA only and fails closed for financial execution and device actions.

See [Cloudflare mobile API setup](cloudflare/jarvis-mobile-api/README.md). Do not provision or deploy it until QA-only deployment is explicitly authorized. It is not yet deployed, and no API URL or secret exists yet.

## Production API configuration

Generate a token with:

```bash
python -c "import secrets; print(secrets.token_hex(32))"
```

Set these values through the hosting platform's secret/environment configuration (never commit the real token):

- `JARVIS_ENV=production`
- `JARVIS_API_TOKEN=<64-character-hex-token>`
- `JARVIS_ALLOWED_ORIGINS=https://your-exact-frontend-origin`

Production private endpoints fail closed if the token is missing. The browser HUD and Flutter client accept the token for the current session; neither persists it to disk. Desktop voice is text-first by default; cloud speech recognition requires explicit opt-in. WebSocket authentication uses a subprotocol header, not a URL query parameter.

**Important:** the current API uses one shared bearer token and is single-user. It does not yet provide account identity, tenant isolation, per-user memory separation, refresh tokens, or role-based access. Do not expose it as a multi-user SaaS until those controls are implemented and independently tested.

## Creative Studio and virtual presence

The approval-first Creative Studio is available at `/static/virtual-presence.html` when the API is running. It includes separate JARVIS and Niko avatar profiles, editable avatar proposals with owner approval, a procedural 3D preview, a WebXR entry point on supported HTTPS browsers/headsets, video-brief queuing, and shared-world manifests.

Video generation itself is not enabled until a real provider adapter is installed and configured. Avatar models are currently procedural primitives; detailed GLB/glTF loading, skeletal animation, lip-sync, spatial voice, and headset compatibility acceptance remain future work. See [docs/CREATIVE_STUDIO_AND_VR.md](docs/CREATIVE_STUDIO_AND_VR.md).

Set `JARVIS_CREATIVE_DB` to a persistent volume path. Creative endpoints require the same bearer token as the private API. The current API remains single-user; do not expose these records as multi-tenant data.

## Docker

```bash
docker build -t jarvis-ai .
export JARVIS_API_TOKEN="$(python -c 'import secrets; print(secrets.token_hex(32))')"
docker run --rm -p 8000:8000 \
  -v jarvis-data:/data \
  -e JARVIS_ENV=production \
  -e JARVIS_API_TOKEN="$JARVIS_API_TOKEN" \
  -e JARVIS_CHROMA_PATH=/data/chroma_db \
  -e JARVIS_KNOWLEDGE_PATH=/data/jarvis_brain.json \
  -e JARVIS_CONVERSATIONS_DB=/data/conversations.sqlite3 \
  jarvis-ai
# Use this same shell's $JARVIS_API_TOKEN as the HUD/API bearer token.
```

The image runs Uvicorn as a non-root user. Mount the named `jarvis-data` volume to persist conversation history, Chroma memory, and local knowledge across container replacements. Conversation history is single-user only; it is not tenant-isolated or encrypted at rest. Runtime memory stores, logs, and local secrets are excluded from the Docker build context.

## Tests

```bash
python -m pip install -r requirements-api.txt pytest httpx
pytest -q tests
python -m compileall -q api core optimizer.py main.py jarvis_standalone.py
```

## Clients

- Browser HUD: served by the FastAPI application.
- Electron: `cd web && npm install && npm start`; start the API first. Set `JARVIS_WEB_URL` if the API is not at the local default.
- Android: run `bash bootstrap_mobile.sh`, then `cd JarvisAppFlutter && flutter pub get && flutter build apk --release --split-per-abi`. The Android emulator default is `http://10.0.2.2:8000`; physical devices should use HTTPS.
- iOS: run `bash bootstrap_mobile.sh`, then build on macOS with Xcode and Apple signing. CI compiles an unsigned iOS app artifact only.

## Security and release gates

See [docs/SECURITY_AND_RUNBOOK.md](docs/SECURITY_AND_RUNBOOK.md). No deployment, live trading, payment processing, or paid provider activation is performed by repository changes.


Niko-to-JARVIS avatar proposals require the matching `JARVIS_NIKO_BRIDGE_SECRET` on the JARVIS server and `JARVIS_CREATIVE_BRIDGE_URL` plus `JARVIS_CREATIVE_BRIDGE_SECRET` in Niko's Supabase Edge Function secrets. Use a unique random secret of at least 32 characters, provision it only server-side, and see [docs/CREATIVE_STUDIO_AND_VR.md](docs/CREATIVE_STUDIO_AND_VR.md). The bridge only submits owner-reviewable proposals.
