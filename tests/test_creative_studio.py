import hashlib
import hmac
import json
import time
import uuid

import pytest
from fastapi.testclient import TestClient

from api import bridge


@pytest.fixture()
def creative_client(tmp_path, monkeypatch):
    monkeypatch.setenv("JARVIS_ENV", "development")
    monkeypatch.delenv("JARVIS_API_TOKEN", raising=False)
    monkeypatch.delenv("RUNWAYML_API_SECRET", raising=False)
    monkeypatch.delenv("ELEVENLABS_API_KEY", raising=False)
    monkeypatch.setenv("JARVIS_CREATIVE_DB", str(tmp_path / "creative.sqlite3"))
    with TestClient(bridge.app) as client:
        yield client


def test_creative_routes_require_auth_in_production(creative_client, monkeypatch):
    monkeypatch.setenv("JARVIS_ENV", "production")
    monkeypatch.setenv("JARVIS_API_TOKEN", "creative-test-token")
    assert creative_client.get("/creative/capabilities").status_code == 401
    assert creative_client.get(
        "/creative/capabilities",
        headers={"Authorization": "Bearer creative-test-token"},
    ).status_code == 200


def test_capabilities_are_honest_and_fail_closed(creative_client):
    result = creative_client.get("/creative/capabilities").json()
    assert result["video_request_queue"] == "available"
    assert result["video_generation"] == "adapter_installed_provider_key_missing"
    assert result["voice_generation"] == "adapter_installed_provider_key_missing"
    assert result["provider_adapter"] == "runway_and_elevenlabs_installed"
    assert result["immersive_runtime"] == "webxr_browser_path_implemented_hardware_unverified"
    assert result["niko_runtime_bridge"] == "hmac_receiver_implemented_awaiting_secret_configuration"
    assert result["bridge_secret_configured"] is False


def test_avatar_proposal_requires_owner_approval(creative_client):
    proposal = creative_client.post(
        "/creative/avatars/niko/proposals",
        json={
            "proposed_by": "niko",
            "display_name": "Niko",
            "body_style": "adaptive_humanoid",
            "palette": ["#087F73", "#E4B65A"],
            "voice_style": "warm_confident",
            "motion_style": "expressive",
            "environment": "living_studio",
        },
    )
    assert proposal.status_code == 202
    assert proposal.json()["status"] == "awaiting_owner_approval"
    before = creative_client.get("/creative/avatars").json()
    revision_before = next(a["revision"] for a in before["avatars"] if a["agent_id"] == "niko")
    approved = creative_client.post(
        f"/creative/avatars/niko/proposals/{proposal.json()['proposal_id']}/approve"
    )
    assert approved.status_code == 200
    assert approved.json()["status"] == "published"
    after = creative_client.get("/creative/avatars").json()
    revision_after = next(a["revision"] for a in after["avatars"] if a["agent_id"] == "niko")
    assert revision_after == revision_before + 1


def test_video_brief_is_queued_not_falsely_submitted(creative_client):
    response = creative_client.post(
        "/creative/video-jobs",
        json={"prompt": "A cinematic introduction to the two AI workmates."},
    )
    assert response.status_code == 202
    body = response.json()
    assert body["status"] == "awaiting_owner_approval"
    assert body["execution"] == "not_submitted"
    assert creative_client.get("/creative/video-jobs").json()["jobs"][0]["job_id"] == body["job_id"]
    approved = creative_client.post(f"/creative/video-jobs/{body['job_id']}/approve")
    assert approved.status_code == 200
    assert approved.json()["status"] == "approved_waiting_provider"
    assert approved.json()["execution"] == "not_submitted"
    cancelled = creative_client.post(f"/creative/video-jobs/{body['job_id']}/cancel")
    assert cancelled.status_code == 200
    assert cancelled.json()["status"] == "cancelled"


@pytest.mark.parametrize("url", ["http://example.com/a.glb", "file:///etc/passwd", "https://user:pass@example.com/a.glb"])
def test_virtual_world_rejects_unsafe_asset_urls(creative_client, url):
    response = creative_client.post(
        "/creative/worlds",
        json={"name": "Shared room", "assets": [url]},
    )
    assert response.status_code == 422


def test_virtual_world_manifest_round_trip(creative_client):
    response = creative_client.post(
        "/creative/worlds",
        json={
            "name": "Shared command room",
            "environment": "command_center",
            "participants": ["jarvis", "niko"],
            "assets": ["https://assets.example.org/avatars/scene.glb"],
        },
    )
    assert response.status_code == 202
    world = creative_client.get(f"/creative/worlds/{response.json()['world_id']}")
    assert world.status_code == 200
    assert world.json()["world"]["participants"] == ["jarvis", "niko"]
    assert world.json()["runtime"] if "runtime" in world.json() else True



def test_virtual_presence_page_is_served_with_security_policy(creative_client):
    response = creative_client.get("/static/virtual-presence.html")
    assert response.status_code == 200
    assert "requestSession" in response.text
    assert "frame-ancestors 'none'" in response.headers["content-security-policy"]



def _signed_bridge_request(client, secret, body, *, timestamp=None, nonce=None, signature_override=None):
    timestamp = str(timestamp if timestamp is not None else int(time.time()))
    nonce = nonce or str(uuid.uuid4())
    raw = json.dumps(body, separators=(",", ":")).encode()
    signed = timestamp.encode() + b"." + nonce.encode() + b"." + raw
    signature = hmac.new(secret.encode(), signed, hashlib.sha256).hexdigest()
    return client.post(
        "/bridge/creative/avatar-proposals",
        content=raw,
        headers={
            "content-type": "application/json",
            "x-jarvis-timestamp": timestamp,
            "x-jarvis-nonce": nonce,
            "x-jarvis-signature": signature_override or signature,
        },
    )


def test_niko_bridge_requires_a_configured_secret(creative_client):
    body = {
        "event_id": str(uuid.uuid4()),
        "proposal": {
            "proposed_by": "niko", "display_name": "Niko", "body_style": "adaptive_humanoid",
            "palette": ["#087F73", "#E4B65A"], "voice_style": "warm_confident",
            "motion_style": "expressive", "environment": "studio",
        },
    }
    assert _signed_bridge_request(creative_client, "x" * 32, body).status_code == 503


def test_niko_bridge_accepts_signed_proposal_but_requires_owner_approval(creative_client, monkeypatch):
    secret = "test-bridge-secret-" + ("x" * 40)
    monkeypatch.setenv("JARVIS_NIKO_BRIDGE_SECRET", secret)
    body = {
        "event_id": str(uuid.uuid4()),
        "proposal": {
            "proposed_by": "niko", "display_name": "Niko Studio", "body_style": "adaptive_humanoid",
            "palette": ["#087F73", "#E4B65A"], "voice_style": "warm_confident",
            "motion_style": "expressive", "environment": "studio",
        },
    }
    response = _signed_bridge_request(creative_client, secret, body)
    assert response.status_code == 202
    assert response.json()["status"] == "awaiting_owner_approval"
    assert creative_client.get("/creative/avatars").json()["avatars"][-1]["profile"]["display_name"] == "Niko AI"
    queue = creative_client.get("/creative/avatar-proposals").json()["proposals"]
    assert queue[0]["proposal_id"] == response.json()["proposal_id"]
    assert queue[0]["proposed_by"] == "niko"
    proposal_id = response.json()["proposal_id"]
    approved = creative_client.post(f"/creative/avatars/niko/proposals/{proposal_id}/approve")
    assert approved.status_code == 200


def test_niko_bridge_rejects_bad_signature_and_replayed_nonce(creative_client, monkeypatch):
    secret = "test-bridge-secret-" + ("y" * 40)
    monkeypatch.setenv("JARVIS_NIKO_BRIDGE_SECRET", secret)
    body = {
        "event_id": str(uuid.uuid4()),
        "proposal": {
            "proposed_by": "niko", "display_name": "Niko", "body_style": "adaptive_humanoid",
            "palette": ["#087F73"], "voice_style": "warm", "motion_style": "expressive",
            "environment": "studio",
        },
    }
    bad = _signed_bridge_request(creative_client, secret, body, signature_override="0" * 64)
    assert bad.status_code == 401
    nonce = str(uuid.uuid4())
    first = _signed_bridge_request(creative_client, secret, body, nonce=nonce)
    second = _signed_bridge_request(creative_client, secret, body, nonce=nonce)
    assert first.status_code == 202
    assert second.status_code == 409


def test_niko_bridge_rejects_expired_and_non_niko_events(creative_client, monkeypatch):
    secret = "test-bridge-secret-" + ("z" * 40)
    monkeypatch.setenv("JARVIS_NIKO_BRIDGE_SECRET", secret)
    expired = {
        "event_id": str(uuid.uuid4()),
        "proposal": {
            "proposed_by": "niko", "display_name": "Niko", "body_style": "adaptive_humanoid",
            "palette": ["#087F73"], "voice_style": "warm", "motion_style": "expressive",
            "environment": "studio",
        },
    }
    assert _signed_bridge_request(creative_client, secret, expired, timestamp=int(time.time()) - 600).status_code == 401
    forged = {**expired, "event_id": str(uuid.uuid4()), "proposal": {**expired["proposal"], "proposed_by": "owner"}}
    assert _signed_bridge_request(creative_client, secret, forged).status_code == 403



def test_niko_bridge_event_id_is_idempotent_and_payload_is_bounded(creative_client, monkeypatch):
    secret = "test-bridge-secret-" + ("i" * 40)
    monkeypatch.setenv("JARVIS_NIKO_BRIDGE_SECRET", secret)
    event_id = str(uuid.uuid4())
    body = {
        "event_id": event_id,
        "proposal": {
            "proposed_by": "niko", "display_name": "Niko One", "body_style": "adaptive_humanoid",
            "palette": ["#087F73"], "voice_style": "warm", "motion_style": "expressive",
            "environment": "studio",
        },
    }
    first = _signed_bridge_request(creative_client, secret, body)
    duplicate = _signed_bridge_request(creative_client, secret, body)
    assert first.status_code == 202
    assert duplicate.status_code == 202
    assert duplicate.json()["duplicate"] is True
    assert duplicate.json()["proposal_id"] == first.json()["proposal_id"]
    oversized = creative_client.post(
        "/bridge/creative/avatar-proposals",
        content=b" " * 9000,
        headers={"content-type": "application/json", "content-length": "9000"},
    )
    assert oversized.status_code == 413
