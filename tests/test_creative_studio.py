import json

import pytest
from fastapi.testclient import TestClient

from api import bridge


@pytest.fixture()
def creative_client(tmp_path, monkeypatch):
    monkeypatch.setenv("JARVIS_ENV", "development")
    monkeypatch.delenv("JARVIS_API_TOKEN", raising=False)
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
    assert result["video_generation"] == "not_configured"
    assert result["immersive_runtime"] == "webxr_browser_path_implemented_hardware_unverified"
    assert result["niko_runtime_bridge"] == "not_connected"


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
