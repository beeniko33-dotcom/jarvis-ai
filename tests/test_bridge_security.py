import os

import pytest
from fastapi.testclient import TestClient

from api import bridge


@pytest.fixture()
def client(monkeypatch):
    monkeypatch.setenv("JARVIS_ENV", "development")
    monkeypatch.delenv("JARVIS_API_TOKEN", raising=False)
    bridge.jarvis_agent = bridge.MinimalFallbackAgent()
    bridge._agent_error = "test_fallback"
    with TestClient(bridge.app) as test_client:
        yield test_client
    bridge.jarvis_agent = None
    bridge._agent_error = None


def test_health_is_public_and_minimal(client):
    response = client.get("/healthz")
    assert response.status_code == 200
    assert response.json() == {"status": "ok", "service": "jarvis-api"}


def test_command_requires_valid_payload(client):
    assert client.post("/command", json={"command": ""}).status_code == 422
    assert client.post("/command", json={"command": "x" * 4001}).status_code == 422


@pytest.mark.parametrize("command", ["Analyze EURUSD", "Analyze gold", "trade GBPUSD"])
def test_finance_is_fail_closed(client, command):
    response = client.post("/command", json={"command": command})
    assert response.status_code == 200
    assert "disabled" in response.json()["response"].lower()
    assert "no market signal or trade" in response.json()["response"].lower()


def test_device_actions_are_not_claimed(client):
    response = client.post("/command", json={"command": "turn the lights on"})
    assert response.status_code == 200
    assert "no device action was taken" in response.json()["response"].lower()


def test_security_tool_commands_are_not_executed(client):
    response = client.post("/command", json={"command": "run sqlmap against example.com"})
    assert response.status_code == 200
    assert "no command was executed" in response.json()["response"].lower()


def test_production_requires_configured_token(client, monkeypatch):
    monkeypatch.setenv("JARVIS_ENV", "production")
    monkeypatch.delenv("JARVIS_API_TOKEN", raising=False)
    response = client.get("/diagnostic")
    assert response.status_code == 503


def test_bearer_token_is_enforced(client, monkeypatch):
    monkeypatch.setenv("JARVIS_API_TOKEN", "test-secret")
    assert client.get("/diagnostic").status_code == 401
    assert client.get("/conversation").status_code == 401
    response = client.get("/diagnostic", headers={"Authorization": "Bearer test-secret"})
    assert response.status_code == 200
    assert response.json()["components"]["authentication_configured"] is True
    history = client.get("/conversation", headers={"Authorization": "Bearer test-secret"})
    assert history.status_code == 200
    assert history.json() == {"messages": []}


def test_diagnostics_do_not_claim_unverified_features(client):
    response = client.get("/diagnostic")
    assert response.status_code == 200
    payload = response.json()
    assert payload["status"] == "degraded"
    assert payload["components"]["finance"] == "disabled_until_verified_market_data"
    assert payload["components"]["device_automation"] == "disabled_until_connector_and_approval_engine"
    assert payload["components"]["conversation_memory"] == "unavailable"


def test_websocket_uses_authenticated_subprotocol(client, monkeypatch):
    monkeypatch.setenv("JARVIS_ENV", "production")
    monkeypatch.setenv("JARVIS_API_TOKEN", "test-secret")
    with client.websocket_connect("/ws", subprotocols=["jarvis", "bearer.test-secret"]) as websocket:
        websocket.send_text("private ping")
        assert websocket.receive_text() == "JARVIS HUD acknowledged (12 characters)."


def test_security_headers_are_present(client):
    health = client.get("/healthz")
    assert health.headers["x-content-type-options"] == "nosniff"
    assert health.headers["x-frame-options"] == "DENY"
    assert health.headers["referrer-policy"] == "no-referrer"
    assert health.headers["cache-control"] == "no-store"

    page = client.get("/")
    assert "frame-ancestors 'none'" in page.headers["content-security-policy"]
