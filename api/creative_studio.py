"""Approval-first creative studio primitives for JARVIS and Niko AI.

This module stores video-generation requests, avatar proposals and VR scene
manifests. It deliberately does not call a paid media provider or publish
avatar/world changes: those actions need a separately configured provider
adapter and an explicit approval workflow.
"""
from __future__ import annotations

import hashlib
import hmac
import json
import os
import sqlite3
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Literal
from urllib.parse import urlparse

from fastapi import APIRouter, HTTPException, Request
from pydantic import BaseModel, Field, field_validator

router = APIRouter(tags=["creative-studio"])
bridge_router = APIRouter(tags=["creative-bridge"])
AGENTS = {"jarvis", "niko"}


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _db_path() -> Path:
    return Path(os.getenv("JARVIS_CREATIVE_DB", "jarvis_creative.sqlite3"))


def _connect() -> sqlite3.Connection:
    path = _db_path()
    path.parent.mkdir(parents=True, exist_ok=True)
    connection = sqlite3.connect(path, timeout=10)
    connection.row_factory = sqlite3.Row
    connection.execute("PRAGMA journal_mode=WAL")
    connection.execute("PRAGMA foreign_keys=ON")
    connection.executescript(
        """
        CREATE TABLE IF NOT EXISTS creative_video_jobs (
            id TEXT PRIMARY KEY, payload TEXT NOT NULL, status TEXT NOT NULL,
            created_at TEXT NOT NULL, updated_at TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS creative_avatar_profiles (
            agent_id TEXT PRIMARY KEY, profile TEXT NOT NULL,
            revision INTEGER NOT NULL DEFAULT 1, updated_at TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS creative_avatar_proposals (
            id TEXT PRIMARY KEY, agent_id TEXT NOT NULL, proposer TEXT NOT NULL,
            profile TEXT NOT NULL, status TEXT NOT NULL, created_at TEXT NOT NULL,
            FOREIGN KEY(agent_id) REFERENCES creative_avatar_profiles(agent_id)
        );
        CREATE TABLE IF NOT EXISTS creative_worlds (
            id TEXT PRIMARY KEY, payload TEXT NOT NULL, status TEXT NOT NULL,
            created_at TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS creative_bridge_nonces (
            nonce TEXT PRIMARY KEY, created_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS creative_bridge_events (
            event_id TEXT PRIMARY KEY, proposal_id TEXT NOT NULL, created_at TEXT NOT NULL
        );
        """
    )
    defaults = {
        "jarvis": {
            "display_name": "JARVIS", "body_style": "sleek_humanoid",
            "palette": ["#163B68", "#8CCBFF"], "voice_style": "calm_precise",
            "motion_style": "measured", "environment": "orbital_command_deck",
            "asset_url": None,
        },
        "niko": {
            "display_name": "Niko AI", "body_style": "adaptive_humanoid",
            "palette": ["#087F73", "#E4B65A"], "voice_style": "warm_confident",
            "motion_style": "expressive", "environment": "living_knowledge_studio",
            "asset_url": None,
        },
    }
    for agent_id, profile in defaults.items():
        connection.execute(
            "INSERT OR IGNORE INTO creative_avatar_profiles "
            "(agent_id, profile, revision, updated_at) VALUES (?, ?, 1, ?)",
            (agent_id, json.dumps(profile), _now()),
        )
    connection.commit()
    return connection


def _agent(agent_id: str) -> str:
    value = agent_id.strip().lower()
    if value not in AGENTS:
        raise HTTPException(status_code=404, detail="Unknown AI identity.")
    return value


def _https_url(value: str) -> str:
    parsed = urlparse(value)
    if parsed.scheme != "https" or not parsed.netloc or parsed.username or parsed.password:
        raise ValueError("Asset URLs must be public HTTPS URLs without embedded credentials.")
    return value


class VideoJobRequest(BaseModel):
    prompt: str = Field(min_length=8, max_length=4000)
    requested_by: Literal["owner", "jarvis", "niko"] = "owner"
    mode: Literal["text_to_video", "image_to_video", "video_edit"] = "text_to_video"
    duration_seconds: int = Field(default=10, ge=1, le=60)
    aspect_ratio: Literal["16:9", "9:16", "1:1"] = "16:9"
    reference_assets: list[str] = Field(default_factory=list, max_length=5)

    @field_validator("reference_assets")
    @classmethod
    def validate_assets(cls, values: list[str]) -> list[str]:
        return [_https_url(value) for value in values]


class AvatarProposal(BaseModel):
    proposed_by: Literal["owner", "jarvis", "niko"]
    display_name: str = Field(min_length=1, max_length=48)
    body_style: Literal["sleek_humanoid", "adaptive_humanoid", "robotic", "abstract"]
    palette: list[str] = Field(min_length=1, max_length=4)
    voice_style: str = Field(min_length=2, max_length=48)
    motion_style: str = Field(min_length=2, max_length=48)
    environment: str = Field(min_length=2, max_length=64)
    asset_url: str | None = None

    @field_validator("palette")
    @classmethod
    def validate_palette(cls, values: list[str]) -> list[str]:
        for value in values:
            if len(value) not in (4, 7) or not value.startswith("#") or any(
                char not in "0123456789abcdefABCDEF" for char in value[1:]
            ):
                raise ValueError("Palette entries must be hex colors.")
        return values

    @field_validator("asset_url")
    @classmethod
    def validate_asset(cls, value: str | None) -> str | None:
        return _https_url(value) if value else value


class WorldRequest(BaseModel):
    name: str = Field(min_length=2, max_length=64)
    description: str = Field(default="", max_length=1000)
    environment: Literal["command_center", "studio", "library", "neutral_space", "custom"] = "neutral_space"
    participants: list[Literal["jarvis", "niko"]] = Field(default_factory=lambda: ["jarvis", "niko"], min_length=1, max_length=2)
    assets: list[str] = Field(default_factory=list, max_length=20)

    @field_validator("assets")
    @classmethod
    def validate_assets(cls, values: list[str]) -> list[str]:
        return [_https_url(value) for value in values]


@router.get("/creative/capabilities")
def creative_capabilities():
    """Report implemented primitives separately from unavailable generation services."""
    runway_ready = bool(os.getenv("RUNWAYML_API_SECRET", "").strip())
    elevenlabs_ready = bool(os.getenv("ELEVENLABS_API_KEY", "").strip())
    return {
        "video_request_queue": "available",
        "video_generation": "ready" if runway_ready else "adapter_installed_provider_key_missing",
        "voice_generation": "ready" if elevenlabs_ready else "adapter_installed_provider_key_missing",
        "configured_provider": ["runway"] if runway_ready else [],
        "provider_adapter": "runway_and_elevenlabs_installed",
        "avatar_profiles": "available",
        "avatar_self_customization": "proposal_only",
        "avatar_publication": "owner_approval_required",
        "virtual_world_manifests": "available",
        "immersive_runtime": "webxr_browser_path_implemented_hardware_unverified",
        "niko_runtime_bridge": "hmac_receiver_implemented_awaiting_secret_configuration",
        "bridge_secret_configured": bool(os.getenv("JARVIS_NIKO_BRIDGE_SECRET", "").strip()),
        "notes": [
            "Runway rendering requires an approved brief, a configured API key, and exact credit confirmation.",
            "ElevenLabs voice generation requires a configured API key and explicit per-request confirmation.",
            "Avatar changes remain drafts until approved.",
            "World records are scene manifests, not a live VR session.",
        ],
    }


@router.get("/creative/avatars")
def list_avatars():
    with _connect() as connection:
        rows = connection.execute(
            "SELECT agent_id, profile, revision, updated_at FROM creative_avatar_profiles ORDER BY agent_id"
        ).fetchall()
    return {"avatars": [
        {"agent_id": row["agent_id"], "profile": json.loads(row["profile"]),
         "revision": row["revision"], "updated_at": row["updated_at"]}
        for row in rows
    ]}


@router.post("/creative/avatars/{agent_id}/proposals", status_code=202)
def propose_avatar(agent_id: str, payload: AvatarProposal):
    agent_id = _agent(agent_id)
    proposal_id = str(uuid.uuid4())
    profile = payload.model_dump(exclude={"proposed_by"})
    with _connect() as connection:
        connection.execute(
            "INSERT INTO creative_avatar_proposals "
            "(id, agent_id, proposer, profile, status, created_at) VALUES (?, ?, ?, ?, 'awaiting_owner_approval', ?)",
            (proposal_id, agent_id, payload.proposed_by, json.dumps(profile), _now()),
        )
        connection.commit()
    return {"proposal_id": proposal_id, "agent_id": agent_id, "status": "awaiting_owner_approval"}




@router.get("/creative/avatar-proposals")
def list_avatar_proposals(status: str = "awaiting_owner_approval", limit: int = 20):
    allowed = {"awaiting_owner_approval", "approved", "rejected", "all"}
    if status not in allowed:
        raise HTTPException(status_code=422, detail="Unsupported proposal status.")
    bounded = max(1, min(limit, 100))
    with _connect() as connection:
        if status == "all":
            rows = connection.execute(
                "SELECT id, agent_id, proposer, profile, status, created_at "
                "FROM creative_avatar_proposals ORDER BY created_at DESC LIMIT ?", (bounded,)
            ).fetchall()
        else:
            rows = connection.execute(
                "SELECT id, agent_id, proposer, profile, status, created_at "
                "FROM creative_avatar_proposals WHERE status=? ORDER BY created_at DESC LIMIT ?",
                (status, bounded),
            ).fetchall()
    return {"proposals": [
        {"proposal_id": row["id"], "agent_id": row["agent_id"], "proposed_by": row["proposer"],
         "profile": json.loads(row["profile"]), "status": row["status"], "created_at": row["created_at"]}
        for row in rows
    ]}


@router.post("/creative/avatars/{agent_id}/proposals/{proposal_id}/approve")
def approve_avatar(agent_id: str, proposal_id: str):
    agent_id = _agent(agent_id)
    with _connect() as connection:
        proposal = connection.execute(
            "SELECT profile, status FROM creative_avatar_proposals WHERE id=? AND agent_id=?",
            (proposal_id, agent_id),
        ).fetchone()
        if proposal is None:
            raise HTTPException(status_code=404, detail="Avatar proposal not found.")
        if proposal["status"] != "awaiting_owner_approval":
            raise HTTPException(status_code=409, detail="Proposal is no longer awaiting approval.")
        current = connection.execute(
            "SELECT revision FROM creative_avatar_profiles WHERE agent_id=?", (agent_id,)
        ).fetchone()
        revision = int(current["revision"]) + 1
        connection.execute(
            "UPDATE creative_avatar_profiles SET profile=?, revision=?, updated_at=? WHERE agent_id=?",
            (proposal["profile"], revision, _now(), agent_id),
        )
        connection.execute(
            "UPDATE creative_avatar_proposals SET status='approved' WHERE id=?", (proposal_id,)
        )
        connection.commit()
    return {"agent_id": agent_id, "revision": revision, "status": "published"}


@router.post("/creative/video-jobs", status_code=202)
def create_video_job(payload: VideoJobRequest):
    job_id = str(uuid.uuid4())
    now = _now()
    record = payload.model_dump()
    with _connect() as connection:
        connection.execute(
            "INSERT INTO creative_video_jobs (id, payload, status, created_at, updated_at) "
            "VALUES (?, ?, 'awaiting_owner_approval', ?, ?)",
            (job_id, json.dumps(record), now, now),
        )
        connection.commit()
    return {
        "job_id": job_id,
        "status": "awaiting_owner_approval",
        "execution": "not_submitted",
        "message": "Video brief saved. Approve it and configure a real provider adapter before generation.",
    }


@router.post("/creative/video-jobs/{job_id}/approve")
def approve_video_job(job_id: str):
    with _connect() as connection:
        row = connection.execute(
            "SELECT status FROM creative_video_jobs WHERE id=?", (job_id,)
        ).fetchone()
        if row is None:
            raise HTTPException(status_code=404, detail="Video job not found.")
        if row["status"] != "awaiting_owner_approval":
            raise HTTPException(status_code=409, detail="Video job is no longer awaiting approval.")
        connection.execute(
            "UPDATE creative_video_jobs SET status='approved_waiting_provider', updated_at=? WHERE id=?",
            (_now(), job_id),
        )
        connection.commit()
    return {
        "job_id": job_id,
        "status": "approved_waiting_provider",
        "execution": "not_submitted",
        "message": "Owner approval recorded. A provider adapter is still required before rendering.",
    }


@router.post("/creative/video-jobs/{job_id}/cancel")
def cancel_video_job(job_id: str):
    with _connect() as connection:
        row = connection.execute(
            "SELECT status FROM creative_video_jobs WHERE id=?", (job_id,)
        ).fetchone()
        if row is None:
            raise HTTPException(status_code=404, detail="Video job not found.")
        if row["status"] not in {"awaiting_owner_approval", "approved_waiting_provider"}:
            raise HTTPException(status_code=409, detail="Video job cannot be cancelled in its current state.")
        connection.execute(
            "UPDATE creative_video_jobs SET status='cancelled', updated_at=? WHERE id=?",
            (_now(), job_id),
        )
        connection.commit()
    return {"job_id": job_id, "status": "cancelled", "execution": "not_submitted"}


@router.get("/creative/video-jobs")
def list_video_jobs(limit: int = 20):
    bounded = max(1, min(limit, 100))
    with _connect() as connection:
        rows = connection.execute(
            "SELECT id, payload, status, created_at, updated_at FROM creative_video_jobs "
            "ORDER BY created_at DESC LIMIT ?", (bounded,)
        ).fetchall()
    return {"jobs": [
        {"job_id": row["id"], "request": json.loads(row["payload"]), "status": row["status"],
         "created_at": row["created_at"], "updated_at": row["updated_at"]}
        for row in rows
    ]}


@router.post("/creative/worlds", status_code=202)
def create_world(payload: WorldRequest):
    world_id = str(uuid.uuid4())
    record = payload.model_dump()
    with _connect() as connection:
        connection.execute(
            "INSERT INTO creative_worlds (id, payload, status, created_at) VALUES (?, ?, 'draft', ?)",
            (world_id, json.dumps(record), _now()),
        )
        connection.commit()
    return {"world_id": world_id, "status": "draft", "runtime": "manifest_only"}


@router.get("/creative/worlds/{world_id}")
def get_world(world_id: str):
    with _connect() as connection:
        row = connection.execute(
            "SELECT payload, status, created_at FROM creative_worlds WHERE id=?", (world_id,)
        ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Virtual world not found.")
    return {"world_id": world_id, "world": json.loads(row["payload"]),
            "status": row["status"], "created_at": row["created_at"]}


@bridge_router.post("/bridge/creative/avatar-proposals", status_code=202)
async def receive_niko_avatar_proposal(request: Request):
    """Accept only signed, replay-protected Niko proposals; never publish without owner approval."""
    secret = os.getenv("JARVIS_NIKO_BRIDGE_SECRET", "").strip()
    if len(secret) < 32:
        raise HTTPException(status_code=503, detail="Niko creative bridge is not configured.")
    if request.headers.get("content-type", "").split(";", 1)[0].strip().lower() != "application/json":
        raise HTTPException(status_code=415, detail="Bridge requests must be JSON.")
    try:
        content_length = int(request.headers.get("content-length", "0"))
    except ValueError:
        raise HTTPException(status_code=400, detail="Invalid content length.")
    if content_length > 8192:
        raise HTTPException(status_code=413, detail="Bridge event is too large.")
    timestamp = request.headers.get("x-jarvis-timestamp", "")
    nonce = request.headers.get("x-jarvis-nonce", "")
    signature = request.headers.get("x-jarvis-signature", "")
    try:
        sent_at = int(timestamp)
        uuid.UUID(nonce)
    except (TypeError, ValueError):
        raise HTTPException(status_code=401, detail="Invalid bridge authentication headers.")
    if abs(time.time() - sent_at) > 300:
        raise HTTPException(status_code=401, detail="Bridge request has expired.")
    raw = await request.body()
    if len(raw) > 8192:
        raise HTTPException(status_code=413, detail="Bridge event is too large.")
    signed = timestamp.encode() + b"." + nonce.encode() + b"." + raw
    expected = hmac.new(secret.encode(), signed, hashlib.sha256).hexdigest()
    if not hmac.compare_digest(signature, expected):
        raise HTTPException(status_code=401, detail="Invalid bridge signature.")
    try:
        envelope = json.loads(raw)
        event_id = str(uuid.UUID(str(envelope["event_id"])))
        payload = AvatarProposal.model_validate(envelope["proposal"])
    except (ValueError, KeyError, TypeError):
        raise HTTPException(status_code=422, detail="Invalid avatar proposal event.")
    if payload.proposed_by != "niko":
        raise HTTPException(status_code=403, detail="Only Niko proposals are accepted on this bridge.")
    proposal_id = str(uuid.uuid4())
    with _connect() as connection:
        existing = connection.execute(
            "SELECT proposal_id FROM creative_bridge_events WHERE event_id=?", (event_id,)
        ).fetchone()
        try:
            connection.execute(
                "INSERT INTO creative_bridge_nonces (nonce, created_at) VALUES (?, ?)",
                (nonce, time.time()),
            )
        except sqlite3.IntegrityError:
            raise HTTPException(status_code=409, detail="Bridge nonce has already been used.")
        if existing:
            connection.commit()
            return {
                "event_id": event_id, "proposal_id": existing["proposal_id"],
                "agent_id": "niko", "status": "awaiting_owner_approval", "duplicate": True,
            }
        connection.execute(
            "INSERT INTO creative_avatar_proposals "
            "(id, agent_id, proposer, profile, status, created_at) "
            "VALUES (?, 'niko', 'niko', ?, 'awaiting_owner_approval', ?)",
            (proposal_id, json.dumps(payload.model_dump(exclude={"proposed_by"})), _now()),
        )
        connection.execute(
            "INSERT INTO creative_bridge_events (event_id, proposal_id, created_at) VALUES (?, ?, ?)",
            (event_id, proposal_id, _now()),
        )
        # Keep the replay table bounded; the five-minute signature window is the security boundary.
        connection.execute(
            "DELETE FROM creative_bridge_nonces WHERE created_at < ?", (time.time() - 3600,)
        )
        connection.commit()
    return {
        "event_id": event_id, "proposal_id": proposal_id, "agent_id": "niko",
        "status": "awaiting_owner_approval", "duplicate": False,
    }
