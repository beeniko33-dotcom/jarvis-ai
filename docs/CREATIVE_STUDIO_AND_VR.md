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
- All creative routes inherit the API bearer-token dependency.

## API

All routes below require the same bearer token as the private JARVIS API.

- `GET /creative/capabilities`
- `GET /creative/avatars`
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
needs to be implemented and configured. The current Runway ChatGPT connector is
not automatically available to a separately deployed JARVIS server. Do not place
Runway or other provider credentials in source control.

Likewise, world manifests are data contracts, not a running WebXR renderer.
A later client phase must add a WebXR-capable browser viewer (with a non-VR fallback),
load validated glTF assets, implement avatar animation and voice, and pass browser
permission and device compatibility tests.

## Security and approval model

- HTTPS-only media and 3D asset URLs; no embedded URL credentials.
- No arbitrary HTML, scripts, shaders, device commands, or shell commands are accepted.
- Avatar edits remain proposals until the authenticated owner approves them.
- Video requests remain queued and are never sent to a paid service by this foundation.
- Existing paper-only Forex, kill-switch, no-production-deploy, and no-spend rules remain unchanged.
- The current JARVIS API is single-user. Do not expose these records to multiple tenants
  until account identity and tenant isolation are independently implemented.
