"""JARVIS API bridge.

Security defaults:
- Local development may run without a token, but should bind to localhost.
- Production refuses private API access unless JARVIS_API_TOKEN is configured.
- WebSocket messages are private to their connection; there is no cross-user broadcast.
- Finance, device-control, and security-tool actions fail closed until real connectors exist.
"""
from __future__ import annotations

import hmac
import importlib
import os
from datetime import datetime, timezone
from pathlib import Path
from typing import Optional

from fastapi import Depends, FastAPI, HTTPException, WebSocket, WebSocketDisconnect
from fastapi.middleware.cors import CORSMiddleware
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from fastapi.staticfiles import StaticFiles
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field
from starlette.concurrency import run_in_threadpool

ROOT = Path(__file__).resolve().parent.parent
WEB_DIR = ROOT / "web"
TOKEN_ENV = "JARVIS_API_TOKEN"

try:
    from dotenv import load_dotenv
    load_dotenv(ROOT / ".env")
except ImportError:
    pass
bearer = HTTPBearer(auto_error=False)


def _is_production() -> bool:
    return os.getenv("JARVIS_ENV", "development").strip().lower() == "production"


def _api_token() -> str:
    return os.getenv(TOKEN_ENV, "").strip()


def _allowed_origins() -> list[str]:
    raw = os.getenv(
        "JARVIS_ALLOWED_ORIGINS",
        "http://localhost:8000,http://127.0.0.1:8000",
    )
    return [origin.strip() for origin in raw.split(",") if origin.strip()]


app = FastAPI(
    title="JARVIS Personal AI API",
    version="0.2.0",
    description="Approval-first personal assistant API. Unconfigured integrations remain disabled.",
    docs_url=None if _is_production() else "/docs",
    redoc_url=None if _is_production() else "/redoc",
    openapi_url=None if _is_production() else "/openapi.json",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=_allowed_origins(),
    allow_credentials=False,
    allow_methods=["GET", "POST"],
    allow_headers=["Authorization", "Content-Type"],
)

if WEB_DIR.is_dir():
    app.mount("/static", StaticFiles(directory=str(WEB_DIR)), name="static")


@app.middleware("http")
async def add_security_headers(request, call_next):
    response = await call_next(request)
    response.headers.setdefault("X-Content-Type-Options", "nosniff")
    response.headers.setdefault("X-Frame-Options", "DENY")
    response.headers.setdefault("Referrer-Policy", "no-referrer")
    response.headers.setdefault("Permissions-Policy", "microphone=()")
    if request.url.path in {"/command", "/diagnostic", "/brain-stats", "/conversation", "/healthz"}:
        response.headers["Cache-Control"] = "no-store"
    if request.url.path == "/":
        response.headers["Content-Security-Policy"] = (
            "default-src 'self'; "
            "script-src 'self' 'unsafe-inline' https://cdnjs.cloudflare.com; "
            "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; "
            "font-src 'self' data: https://fonts.gstatic.com; "
            "img-src 'self' data: https:; "
            "connect-src 'self' ws: wss:; "
            "object-src 'none'; base-uri 'self'; frame-ancestors 'none'"
        )
    return response


class CommandRequest(BaseModel):
    command: str = Field(min_length=1, max_length=4000)


class MinimalFallbackAgent:
    """Honest, non-executing fallback used when the full runtime is unavailable."""

    def process_command(self, command: str) -> str:
        lowered = command.lower()
        if any(term in lowered for term in ("forex", "trade", "trading", "eurusd", "gbpusd", "usdjpy", "gold")):
            return "Forex intelligence is unavailable: no verified live market-data provider is configured. No signal or trade was generated."
        if any(term in lowered for term in ("device", "control", "execute", "lights", "thermostat", "lock", "tv")):
            return "Device automation is not connected. No device action was taken."
        if "time" in lowered or "clock" in lowered:
            return f"The current time is {datetime.now().astimezone().strftime('%I:%M %p %Z')}."
        if "date" in lowered:
            return f"Today is {datetime.now().astimezone().strftime('%A, %B %d, %Y')}."
        if any(term in lowered for term in ("diagnostic", "status", "cpu", "ram")):
            return "The API is responding, but the full JARVIS runtime is not loaded. See /diagnostic for verified component status."
        if any(term in lowered for term in ("nmap", "msf", "exploit", "nikto", "hacking", "whois", "sqlmap", "hydra", "john", "masscan", "theharvester", "metasploit")):
            return "Security-tool execution is disabled in the API bridge. No command was executed."
        return f"JARVIS received your message, but its full intelligence runtime is unavailable: {command[:300]}"


jarvis_agent = None
_agent_error: Optional[str] = None


def _ensure_agent():
    global jarvis_agent, _agent_error
    if jarvis_agent is not None:
        return jarvis_agent
    try:
        service = importlib.import_module("core.service")
        jarvis_agent = service.SelfAwareAgent()
        _agent_error = None
    except Exception as exc:
        jarvis_agent = MinimalFallbackAgent()
        _agent_error = type(exc).__name__
    return jarvis_agent


def _require_auth(credentials: Optional[HTTPAuthorizationCredentials] = Depends(bearer)) -> None:
    configured = _api_token()
    if not configured:
        if _is_production():
            raise HTTPException(status_code=503, detail="API authentication is not configured.")
        return
    supplied = credentials.credentials if credentials else ""
    if not supplied or not hmac.compare_digest(supplied, configured):
        raise HTTPException(status_code=401, detail="A valid bearer token is required.")


def _safe_runtime_status() -> dict:
    agent = _ensure_agent()
    runtime_loaded = not isinstance(agent, MinimalFallbackAgent)
    return {
        "runtime": "loaded" if runtime_loaded else "fallback",
        "runtime_error": _agent_error,
        "memory": "available" if getattr(agent, "vector_memory", None) is not None else "unavailable",
        "memory_error": getattr(agent, "memory_error", None),
        "conversation_memory": "available" if getattr(agent, "conversation_store", None) is not None else "unavailable",
        "conversation_error": getattr(agent, "conversation_error", None),
        "authentication_configured": bool(_api_token()),
        "environment": "production" if _is_production() else "development",
        "finance": "disabled_until_verified_market_data",
        "device_automation": "disabled_until_connector_and_approval_engine",
        "security_tool_execution": "disabled",
        "websocket_scope": "connection_private",
    }


@app.get("/healthz")
def healthz():
    """Public liveness only; deliberately exposes no machine or user data."""
    return {"status": "ok", "service": "jarvis-api"}


@app.post("/command")
async def receive_command(payload: CommandRequest, _: None = Depends(_require_auth)):
    command = payload.command.strip()
    lowered = command.lower()
    if not command:
        raise HTTPException(status_code=422, detail="Command cannot be empty.")

    # Never represent unimplemented integrations as live capabilities.
    if any(term in lowered for term in ("forex", "trade", "trading", "eurusd", "gbpusd", "usdjpy", "gold")):
        return {"response": "Forex intelligence is disabled until a verified market-data provider and tested paper-trading boundary are configured. No signal or trade was generated."}
    if any(term in lowered for term in ("device", "control", "execute", "lights", "thermostat", "lock", "tv")):
        return {"response": "Device automation is disabled until an authenticated device connector and explicit approval workflow are configured. No action was taken."}
    if any(term in lowered for term in ("nmap", "msf", "exploit", "nikto", "hacking", "whois", "sqlmap", "hydra", "john", "masscan", "theharvester", "metasploit")):
        return {"response": "Security-tool execution is disabled in the API bridge. No command was executed."}

    agent = _ensure_agent()
    try:
        response = await run_in_threadpool(agent.process_command, command)
        return {"response": str(response)}
    except Exception:
        # Do not leak provider credentials, filesystem paths, or tracebacks to clients.
        return {"response": "JARVIS encountered an internal processing error. No external action was taken."}


@app.get("/diagnostic")
def system_diagnostic(_: None = Depends(_require_auth)):
    status = _safe_runtime_status()
    metrics = {"cpu_percent": None, "memory_percent": None, "disk_percent": None}
    try:
        psutil = importlib.import_module("psutil")
        metrics["cpu_percent"] = psutil.cpu_percent(interval=0.1)
        metrics["memory_percent"] = psutil.virtual_memory().percent
        metrics["disk_percent"] = psutil.disk_usage(str(ROOT)).percent
    except Exception:
        status["system_metrics"] = "unavailable"
    else:
        status["system_metrics"] = "available"
    return {
        "status": "online" if status["runtime"] == "loaded" else "degraded",
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "diagnostics": metrics,
        "components": status,
    }


@app.get("/brain-stats")
def brain_stats(_: None = Depends(_require_auth)):
    try:
        brain_module = importlib.import_module("core.brain")
        brain = brain_module.AdvancedBrain()
        return {"status": "available", "stats": brain.get_stats()}
    except Exception as exc:
        return {"status": "unavailable", "reason": type(exc).__name__}


@app.get("/conversation")
def get_conversation(_: None = Depends(_require_auth)):
    agent = _ensure_agent()
    getter = getattr(agent, "get_conversation", None)
    if not callable(getter):
        return {"messages": []}
    try:
        return {"messages": getter(limit=50)}
    except Exception as exc:
        raise HTTPException(status_code=503, detail="Conversation history is unavailable") from exc


@app.websocket("/ws")
async def websocket_endpoint(websocket: WebSocket):
    configured = _api_token()
    offered = [part.strip() for part in websocket.headers.get("sec-websocket-protocol", "").split(",")]
    supplied = next((part[7:] for part in offered if part.startswith("bearer.")), "")
    if configured and (not supplied or not hmac.compare_digest(supplied, configured)):
        await websocket.close(code=4401, reason="Authentication required")
        return
    if _is_production() and not configured:
        await websocket.close(code=1013, reason="API authentication is not configured")
        return

    await websocket.accept(subprotocol="jarvis" if "jarvis" in offered else None)
    try:
        while True:
            message = await websocket.receive_text()
            # Private acknowledgement only; never broadcast one user's message to others.
            await websocket.send_text(f"JARVIS HUD acknowledged ({len(message)} characters).")
    except WebSocketDisconnect:
        return


@app.get("/")
def root():
    index = WEB_DIR / "index.html"
    if not index.is_file():
        raise HTTPException(status_code=404, detail="JARVIS web interface is not installed.")
    return FileResponse(str(index), media_type="text/html")


@app.get("/test")
def test_page():
    test_file = WEB_DIR / "local_test.html"
    if not test_file.is_file():
        raise HTTPException(status_code=404, detail="Test page is not installed.")
    return FileResponse(str(test_file), media_type="text/html")
