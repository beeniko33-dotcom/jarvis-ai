# JARVIS + Niko AI Creative Studio and Virtual Presence

This is an approval-first foundation for adding video creation, personalized AI bodies,
and shared virtual environments to the JARVIS runtime.

## What is implemented

- Separate persistent avatar profiles for `jarvis` and `niko`.
- Self-customization proposals: either AI can propose a display name, body archetype,
  palette, voice style, motion style, environment, and optional HTTPS asset.
- Owner approval is required before an avatar proposal becomes the active profile.
- Video briefs are stored in a persistent SQLite queue with an explicit
  `awaiting_owner_approval` state.
- Shared-world manifests support both identities, a selected environment, and HTTPS
  scene assets (for example, glTF/GLB files hosted by an asset service).
- Owner-facing creative routes inherit the API bearer-token dependency.
- Niko-to-JARVIS avatar proposals use a separate HMAC-SHA256 service bridge with a five-minute timestamp window, one-time nonce checks, event idempotency, and mandatory owner approval.

## API

All routes below require the same bearer token as the private JARVIS API.

- `POST /bridge/creative/avatar-proposals` (service-to-service HMAC; no owner bearer token)
- `GET /creative/avatars`
- `GET /creative/avatar-proposals?status=awaiting_owner_approval`
- `POST /creative/avatars/{jarvis|niko}/proposals`
- `POST /creative/avatars/{jarvis|niko}/proposals/{proposal_id}/approve`
- `POST /creative/video-jobs`
- `POST /creative/video-jobs/{job_id}/approve`
- `POST /creative/video-jobs/{job_id}/cancel`
- `GET /creative/video-jobs?limit=20`
- `POST /creative/worlds`
- `GET /creative/worlds/{world_id}`

The default database is `jarvis_creative.sqlite3`; set `JARVIS_CREATIVE_DB` to
a persistent volume path in container deployments.

## Deliberate integration boundaries

This PR does **not** claim that video generation or immersive VR is live.
The API stores approved creative briefs, but a real video provider adapter still
needs to be implemented and configured. The current Runway ChatGPT connector is not automatically available to a separately deployed JARVIS server. Its current connected workspace has no available video models and zero credits; image generation is available but 3D mesh generation is not. Do not place Runway or other provider credentials in source control.

The Niko runtime now exposes a `propose_niko_avatar` tool only when both `JARVIS_CREATIVE_BRIDGE_URL` and `JARVIS_CREATIVE_BRIDGE_SECRET` are configured as server-side Supabase Edge Function secrets. The JARVIS server requires the matching `JARVIS_NIKO_BRIDGE_SECRET`. Generate a unique random secret of at least 32 characters and provision it independently in both server environments. Never put it in browser config, source control, or chat. The Niko tool can create a proposal only; it cannot approve or publish it. The owner can review pending proposals in the Virtual Presence Studio's approval queue and publish an exact proposal revision. The bridge currently supports avatar proposals, not general chat relay, tool execution, or shared user-data access.

The browser viewer includes a procedural 3D preview and WebXR entry path, but headset compatibility has not been validated. World manifests are data contracts rather than a persistent multi-user world server. Validated GLB/glTF loading, rigged animation, lip-sync, spatial voice, and persistent world editing remain future work.

## Security and approval model

- HTTPS-only media and 3D asset URLs; no embedded URL credentials.
- No arbitrary HTML, scripts, shaders, device commands, or shell commands are accepted.
- Avatar edits remain proposals until the authenticated owner approves them.
- Video requests remain queued and are never sent to a paid service by this foundation.
- Existing paper-only Forex, kill-switch, no-production-deploy, and no-spend rules remain unchanged.
- The current JARVIS API is single-user. Do not expose these records to multiple tenants
  until account identity and tenant isolation are independently implemented.


## Niko Studio media providers

The FastAPI bridge includes server-side adapters for Runway Kling 3.0 Standard text-to-video and ElevenLabs Flash v2.5 text-to-speech. Configure `RUNWAYML_API_SECRET` and `ELEVENLABS_API_KEY` only in the backend environment; never ship either value in Flutter, web assets, or a mobile build.

Runway rendering follows the existing creative brief queue: create a brief, record owner approval, then submit a render request with the exact credit confirmation. The adapter uses 9 credits per second for Kling 3.0 Standard with generated audio disabled. A 5-second clip is 45 credits ($0.45) and a 10-second clip is 90 credits ($0.90), before tax. Kling 3.0 Standard accepts 3–15 seconds; the mobile UI currently offers 5 or 10 seconds. Runway task output URLs are temporary, so download results promptly.

ElevenLabs voiceover requests require a voice ID and a separate explicit confirmation. The adapter returns MP3 bytes as base64 for playback by the mobile app. Usage is billed against the configured ElevenLabs account quota or credits; exact account-specific cost depends on the plan and model.

Private routes are protected by the existing JARVIS bearer-token dependency. Provider credentials are never returned by capability/status endpoints. The provider tests use mocked provider responses and do not spend credits.
