"""Server-side Runway and ElevenLabs adapters for Niko Studio.

Provider credentials stay in environment variables and never leave this backend.
Paid video rendering requires an approved brief plus a matching, explicit credit
confirmation. Voice generation also requires an explicit confirmation flag.
"""
from __future__ import annotations

import base64
import json
import os
import re
import sqlite3
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any
from urllib.error import HTTPError, URLError
from urllib.parse import quote
from urllib.request import Request, urlopen

from fastapi import APIRouter, HTTPException
from pydantic import BaseModel, Field

router = APIRouter(tags=["niko-studio-media"])
RUNWAY_MODEL = "kling3.0_standard"
RUNWAY_CREDITS_PER_SECOND = 9
RUNWAY_VERSION = "2024-11-06"
ELEVENLABS_MODEL = "eleven_flash_v2_5"


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _db() -> sqlite3.Connection:
    path = Path(os.getenv("JARVIS_CREATIVE_DB", "jarvis_creative.sqlite3"))
    path.parent.mkdir(parents=True, exist_ok=True)
    connection = sqlite3.connect(path, timeout=10)
    connection.row_factory = sqlite3.Row
    connection.execute(
        """CREATE TABLE IF NOT EXISTS creative_media_jobs (
        id TEXT PRIMARY KEY, kind TEXT NOT NULL, payload TEXT NOT NULL,
        status TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL
        )"""
    )
    connection.commit()
    return connection


def _safe_provider_error(exc: Exception) -> str:
    if isinstance(exc, HTTPError):
        try:
            body = exc.read(2048).decode("utf-8", "replace")
            data = json.loads(body)
            message = data.get("error") or data.get("message") or data.get("detail")
            if isinstance(message, str):
                return message[:300]
        except Exception:
            pass
        return f"Provider returned HTTP {exc.code}."
    if isinstance(exc, (URLError, TimeoutError)):
        return "Provider could not be reached. Check the provider status and try again."
    return "Provider request failed. No credentials or internal details were exposed."


def _request_json(url: str, *, method: str, headers: dict[str, str], body: dict | None = None) -> dict:
    raw = json.dumps(body).encode("utf-8") if body is not None else None
    request = Request(url, data=raw, headers=headers, method=method)
    try:
        with urlopen(request, timeout=45) as response:
            payload = response.read(8_000_000)
            if not payload:
                return {}
            data = json.loads(payload.decode("utf-8"))
            if not isinstance(data, dict):
                raise ValueError("Unexpected provider response.")
            return data
    except (HTTPError, URLError, TimeoutError, ValueError, json.JSONDecodeError) as exc:
        raise HTTPException(status_code=502, detail=_safe_provider_error(exc)) from None


def _runway_create(prompt: str, duration: int, ratio: str) -> dict:
    key = os.getenv("RUNWAYML_API_SECRET", "").strip()
    if not key:
        raise HTTPException(status_code=503, detail="Runway API key is not configured.")
    return _request_json(
        "https://api.dev.runwayml.com/v1/text_to_video",
        method="POST",
        headers={
            "Authorization": f"Bearer {key}",
            "X-Runway-Version": RUNWAY_VERSION,
            "Content-Type": "application/json",
        },
        body={
            "model": RUNWAY_MODEL,
            "promptText": prompt,
            "duration": duration,
            "ratio": ratio,
            "audio": False,
        },
    )


def _runway_status(task_id: str) -> dict:
    key = os.getenv("RUNWAYML_API_SECRET", "").strip()
    if not key:
        raise HTTPException(status_code=503, detail="Runway API key is not configured.")
    return _request_json(
        f"https://api.dev.runwayml.com/v1/tasks/{quote(task_id, safe='')}",
        method="GET",
        headers={
            "Authorization": f"Bearer {key}",
            "X-Runway-Version": RUNWAY_VERSION,
        },
    )


def _elevenlabs_speech(text: str, voice_id: str) -> bytes:
    key = os.getenv("ELEVENLABS_API_KEY", "").strip()
    if not key:
        raise HTTPException(status_code=503, detail="ElevenLabs API key is not configured.")
    voice = quote(voice_id, safe="")
    url = f"https://api.elevenlabs.io/v1/text-to-speech/{voice}?output_format=mp3_44100_128"
    request = Request(
        url,
        data=json.dumps({"text": text, "model_id": ELEVENLABS_MODEL}).encode("utf-8"),
        headers={"xi-api-key": key, "Content-Type": "application/json", "Accept": "audio/mpeg"},
        method="POST",
    )
    try:
        with urlopen(request, timeout=60) as response:
            audio = response.read(12_000_000)
            if not audio:
                raise ValueError("Empty audio response.")
            return audio
    except (HTTPError, URLError, TimeoutError, ValueError) as exc:
        raise HTTPException(status_code=502, detail=_safe_provider_error(exc)) from None


class RenderConfirmation(BaseModel):
    confirmed_credits: int = Field(ge=1, le=10000)


class VoiceoverRequest(BaseModel):
    text: str = Field(min_length=1, max_length=3000)
    voice_id: str = Field(min_length=1, max_length=64)
    confirmed: bool = False


@router.get("/creative/media/providers")
def media_provider_status():
    return {
        "runway": {"configured": bool(os.getenv("RUNWAYML_API_SECRET", "").strip()), "model": RUNWAY_MODEL},
        "elevenlabs": {"configured": bool(os.getenv("ELEVENLABS_API_KEY", "").strip()), "model": ELEVENLABS_MODEL},
        "video_rate": {"credits_per_second": RUNWAY_CREDITS_PER_SECOND, "audio": False},
    }


@router.post("/creative/video-jobs/{job_id}/render", status_code=202)
def render_approved_video(job_id: str, confirmation: RenderConfirmation):
    with _db() as connection:
        row = connection.execute(
            "SELECT payload, status FROM creative_video_jobs WHERE id=?", (job_id,)
        ).fetchone()
        if row is None:
            raise HTTPException(status_code=404, detail="Video brief not found.")
        if row["status"] != "approved_waiting_provider":
            raise HTTPException(status_code=409, detail="Approve the video brief before rendering.")
        payload = json.loads(row["payload"])

    if payload.get("mode", "text_to_video") != "text_to_video":
        raise HTTPException(status_code=422, detail="This first provider adapter supports text-to-video only.")
    duration = int(payload.get("duration_seconds", 10))
    if duration < 3 or duration > 15:
        raise HTTPException(status_code=422, detail="Kling 3.0 Standard supports 3–15 second clips.")
    expected_credits = duration * RUNWAY_CREDITS_PER_SECOND
    if confirmation.confirmed_credits != expected_credits:
        raise HTTPException(
            status_code=409,
            detail=f"Cost confirmation mismatch. This request requires confirmation of {expected_credits} credits.",
        )
    if not os.getenv("RUNWAYML_API_SECRET", "").strip():
        raise HTTPException(status_code=503, detail="Runway API key is not configured.")

    ratio_map = {"16:9": "1280:720", "9:16": "720:1280", "1:1": "960:960"}
    prompt = str(payload.get("prompt", "")).strip()[:2500]
    if len(prompt) < 2:
        raise HTTPException(status_code=422, detail="Video prompt is too short.")
    result = _runway_create(prompt, duration, ratio_map.get(payload.get("aspect_ratio"), "1280:720"))
    task_id = result.get("id")
    if not isinstance(task_id, str) or not task_id:
        raise HTTPException(status_code=502, detail="Runway did not return a task identifier.")
    payload.update({
        "provider": "runway",
        "provider_model": RUNWAY_MODEL,
        "provider_task_id": task_id,
        "estimated_credits": expected_credits,
        "estimated_usd": round(expected_credits * 0.01, 2),
        "audio_generated": False,
    })
    with _db() as connection:
        connection.execute(
            "UPDATE creative_video_jobs SET payload=?, status='rendering', updated_at=? WHERE id=?",
            (json.dumps(payload), _now(), job_id),
        )
        connection.commit()
    return {
        "job_id": job_id, "provider_task_id": task_id, "status": "rendering",
        "model": RUNWAY_MODEL, "duration_seconds": duration,
        "estimated_credits": expected_credits, "estimated_usd": round(expected_credits * 0.01, 2),
    }


@router.get("/creative/video-jobs/{job_id}/render")
def check_video_render(job_id: str):
    with _db() as connection:
        row = connection.execute(
            "SELECT payload, status FROM creative_video_jobs WHERE id=?", (job_id,)
        ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Video brief not found.")
    payload = json.loads(row["payload"])
    status = row["status"]
    task_id = payload.get("provider_task_id")
    if status == "rendering" and task_id:
        result = _runway_status(str(task_id))
        provider_status = str(result.get("status", "UNKNOWN")).upper()
        status_map = {"SUCCEEDED": "succeeded", "FAILED": "failed", "CANCELED": "cancelled"}
        status = status_map.get(provider_status, "rendering")
        output = result.get("output") or []
        video_url = output[0] if status == "succeeded" and output and isinstance(output[0], str) else None
        if video_url:
            payload["result_url"] = video_url
        if status == "failed":
            payload["failure_code"] = str(result.get("failureCode") or "provider_failed")[:100]
        with _db() as connection:
            connection.execute(
                "UPDATE creative_video_jobs SET payload=?, status=?, updated_at=? WHERE id=?",
                (json.dumps(payload), status, _now(), job_id),
            )
            connection.commit()
    return {
        "job_id": job_id, "status": status,
        "video_url": payload.get("result_url"),
        "estimated_credits": payload.get("estimated_credits"),
        "estimated_usd": payload.get("estimated_usd"),
        "warning": "Runway output URLs are temporary. Save the video promptly." if payload.get("result_url") else None,
    }


@router.post("/creative/media/voiceover")
def create_voiceover(payload: VoiceoverRequest):
    if not payload.confirmed:
        raise HTTPException(status_code=409, detail="Explicit confirmation is required before paid voice generation.")
    if not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", payload.voice_id):
        raise HTTPException(status_code=422, detail="Voice ID contains unsupported characters.")
    audio = _elevenlabs_speech(payload.text.strip(), payload.voice_id)
    job_id = str(uuid.uuid4())
    now = _now()
    with _db() as connection:
        connection.execute(
            "INSERT INTO creative_media_jobs (id, kind, payload, status, created_at, updated_at) VALUES (?, 'voiceover', ?, 'succeeded', ?, ?)",
            (job_id, json.dumps({"provider": "elevenlabs", "model": ELEVENLABS_MODEL, "characters": len(payload.text), "voice_id": payload.voice_id}), now, now),
        )
        connection.commit()
    return {
        "job_id": job_id, "provider": "elevenlabs", "model": ELEVENLABS_MODEL,
        "mime_type": "audio/mpeg", "audio_base64": base64.b64encode(audio).decode("ascii"),
        "characters": len(payload.text),
    }


@router.get("/creative/media/jobs")
def list_media_jobs(limit: int = 30):
    bounded = max(1, min(limit, 100))
    with _db() as connection:
        rows = connection.execute(
            "SELECT id, kind, payload, status, created_at, updated_at FROM creative_media_jobs ORDER BY created_at DESC LIMIT ?",
            (bounded,),
        ).fetchall()
    return {"jobs": [
        {"job_id": row["id"], "kind": row["kind"], "details": json.loads(row["payload"]),
         "status": row["status"], "created_at": row["created_at"], "updated_at": row["updated_at"]}
        for row in rows
    ]}
