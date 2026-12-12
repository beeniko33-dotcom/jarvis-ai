import base64
import json

import pytest
from fastapi.testclient import TestClient

from api import bridge
from api import media_providers


@pytest.fixture()
def media_client(tmp_path, monkeypatch):
    monkeypatch.setenv("JARVIS_ENV", "development")
    monkeypatch.delenv("JARVIS_API_TOKEN", raising=False)
    monkeypatch.setenv("JARVIS_CREATIVE_DB", str(tmp_path / "creative.sqlite3"))
    monkeypatch.delenv("RUNWAYML_API_SECRET", raising=False)
    monkeypatch.delenv("ELEVENLABS_API_KEY", raising=False)
    with TestClient(bridge.app) as client:
        yield client


def _approved_job(client, duration=5):
    created = client.post("/creative/video-jobs", json={
        "prompt": "A cinematic Niko and JARVIS launch film.",
        "duration_seconds": duration,
        "aspect_ratio": "16:9",
    })
    assert created.status_code == 202
    job_id = created.json()["job_id"]
    approved = client.post(f"/creative/video-jobs/{job_id}/approve")
    assert approved.status_code == 200
    return job_id


def test_provider_status_never_exposes_secret_values(media_client, monkeypatch):
    monkeypatch.setenv("RUNWAYML_API_SECRET", "secret-runway-value")
    result = media_client.get("/creative/media/providers").json()
    assert result["runway"]["configured"] is True
    assert "secret-runway-value" not in json.dumps(result)


def test_video_requires_provider_key_and_exact_cost_confirmation(media_client, monkeypatch):
    job_id = _approved_job(media_client, duration=5)
    missing_key = media_client.post(f"/creative/video-jobs/{job_id}/render", json={"confirmed_credits": 45})
    assert missing_key.status_code == 503
    monkeypatch.setenv("RUNWAYML_API_SECRET", "test-key")
    wrong_cost = media_client.post(f"/creative/video-jobs/{job_id}/render", json={"confirmed_credits": 44})
    assert wrong_cost.status_code == 409


def test_video_render_requires_approval_and_tracks_provider_task(media_client, monkeypatch):
    monkeypatch.setenv("RUNWAYML_API_SECRET", "test-key")
    created = media_client.post("/creative/video-jobs", json={
        "prompt": "A cinematic launch film for Niko Studio.",
        "duration_seconds": 5,
        "aspect_ratio": "9:16",
    })
    job_id = created.json()["job_id"]
    blocked = media_client.post(f"/creative/video-jobs/{job_id}/render", json={"confirmed_credits": 45})
    assert blocked.status_code == 409
    media_client.post(f"/creative/video-jobs/{job_id}/approve")
    monkeypatch.setattr(media_providers, "_runway_create", lambda prompt, duration, ratio: {"id": "runway-task-123"})
    submitted = media_client.post(f"/creative/video-jobs/{job_id}/render", json={"confirmed_credits": 45})
    assert submitted.status_code == 202
    assert submitted.json()["provider_task_id"] == "runway-task-123"
    assert submitted.json()["estimated_usd"] == 0.45
    job = media_client.get("/creative/video-jobs").json()["jobs"][0]
    assert job["status"] == "rendering"
    assert job["request"]["provider_task_id"] == "runway-task-123"


def test_video_status_persists_result_url(media_client, monkeypatch):
    monkeypatch.setenv("RUNWAYML_API_SECRET", "test-key")
    job_id = _approved_job(media_client, duration=5)
    monkeypatch.setattr(media_providers, "_runway_create", lambda *args: {"id": "task-456"})
    media_client.post(f"/creative/video-jobs/{job_id}/render", json={"confirmed_credits": 45})
    monkeypatch.setattr(media_providers, "_runway_status", lambda task_id: {"status": "SUCCEEDED", "output": ["https://cdn.example/video.mp4"]})
    response = media_client.get(f"/creative/video-jobs/{job_id}/render")
    assert response.status_code == 200
    assert response.json()["status"] == "succeeded"
    assert response.json()["video_url"] == "https://cdn.example/video.mp4"


def test_voiceover_requires_explicit_confirmation_and_key(media_client, monkeypatch):
    body = {"text": "Hello from Niko Studio.", "voice_id": "JBFqnCBsd6RMkjVDRZzb", "confirmed": False}
    assert media_client.post("/creative/media/voiceover", json=body).status_code == 409
    body["confirmed"] = True
    assert media_client.post("/creative/media/voiceover", json=body).status_code == 503
    monkeypatch.setenv("ELEVENLABS_API_KEY", "test-key")
    monkeypatch.setattr(media_providers, "_elevenlabs_speech", lambda text, voice: b"fake-mp3")
    response = media_client.post("/creative/media/voiceover", json=body)
    assert response.status_code == 200
    assert base64.b64decode(response.json()["audio_base64"]) == b"fake-mp3"
    assert response.json()["characters"] == len(body["text"])
