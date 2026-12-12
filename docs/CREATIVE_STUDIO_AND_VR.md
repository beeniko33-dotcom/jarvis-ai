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


## Local-first Creator Studio

The mobile Creator Studio builds original content drafts, scripts, outlines and four-scene storyboards locally. It stores drafts in device secure storage and uses the phone's built-in text-to-speech engine for optional narration. It does not call Runway, ElevenLabs, or another paid media API. The browser-based Niko Creator Studio additionally renders a simple animated WebM video with the browser Canvas and MediaRecorder APIs and exports script, package and SRT subtitle files. Browser video rendering is local to the device; it is not a photorealistic generative video model. The phone app provides an animated storyboard preview rather than claiming MP4 rendering. No external media-provider credentials are needed.