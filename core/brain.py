"""Conservative JARVIS brain runtime.

This module intentionally avoids simulated research, invented market prices,
unapproved device actions, and background self-modification. Real integrations
must be registered explicitly before their capabilities are advertised.
"""
from __future__ import annotations

import json
import os
from datetime import datetime
from pathlib import Path
from typing import Any

try:
    import ollama
except ImportError:
    ollama = None

try:
    import psutil
except ImportError:
    psutil = None


class AdvancedBrain:
    def __init__(self, knowledge_path: str | None = None):
        self.knowledge_path = Path(
            knowledge_path or os.getenv("JARVIS_KNOWLEDGE_PATH", "jarvis_brain.json")
        )
        try:
            self.max_knowledge_entries = max(
                100,
                min(int(os.getenv("JARVIS_KNOWLEDGE_MAX_ENTRIES", "1000")), 10000),
            )
        except ValueError:
            self.max_knowledge_entries = 1000
        self.knowledge_base: dict[str, Any] = {}
        self.forex_preference = "balanced"
        self.self_learning_enabled = False
        self.device_controllers: dict[str, Any] = {}
        self._load_knowledge()

    def _load_knowledge(self) -> None:
        if not self.knowledge_path.is_file():
            return
        try:
            payload = json.loads(self.knowledge_path.read_text(encoding="utf-8"))
            stored = payload.get("knowledge", {})
            if isinstance(stored, dict):
                self.knowledge_base = stored
        except (OSError, ValueError, TypeError):
            self.knowledge_base = {}

    def _save_knowledge(self) -> None:
        self.knowledge_path.parent.mkdir(parents=True, exist_ok=True)
        temporary = self.knowledge_path.with_suffix(self.knowledge_path.suffix + ".tmp")
        temporary.write_text(
            json.dumps(
                {
                    "knowledge": self.knowledge_base,
                    "updated": datetime.now().astimezone().isoformat(),
                },
                indent=2,
            ),
            encoding="utf-8",
        )
        temporary.replace(self.knowledge_path)

    def _store_knowledge(self, item: str) -> None:
        self.knowledge_base[datetime.now().astimezone().isoformat()] = item
        if len(self.knowledge_base) > self.max_knowledge_entries:
            stale_keys = sorted(self.knowledge_base)[:-self.max_knowledge_entries]
            for key in stale_keys:
                self.knowledge_base.pop(key, None)
        self._save_knowledge()

    def process_command(self, command: str) -> str:
        text = command.strip()
        if not text:
            return "Please provide a command."
        lowered = text.lower()

        # Explicit memory requests store text only; they never execute the described action.
        if lowered == "learn":
            return "Tell me what you would like JARVIS to learn."
        if lowered.startswith("learn "):
            item = text[6:].strip()
            if not item:
                return "Tell me what you would like JARVIS to learn."
            self._store_knowledge(item)
            return "Saved that note to local JARVIS knowledge."
        if lowered.startswith("remember "):
            item = text[len("remember "):].strip()
            if item:
                self._store_knowledge(item)
                return "Saved that note to local JARVIS knowledge."
        if lowered == "remember" or "remember" in lowered:
            return f"JARVIS has {len(self.knowledge_base)} locally stored knowledge entries."

        if "time" in lowered or "clock" in lowered:
            return f"The current time is {datetime.now().astimezone().strftime('%I:%M %p %Z')}."
        if "date" in lowered:
            return f"Today is {datetime.now().astimezone().strftime('%A, %B %d, %Y')}."

        if any(
            term in lowered
            for term in ("forex", "trade", "trading", "eurusd", "gbpusd", "usdjpy", "gold")
        ):
            return (
                "Forex intelligence is disabled until verified market data and paper-trading "
                "tests are connected. No market signal or trade was generated."
            )
        if any(
            term in lowered
            for term in ("device", "control", "execute", "lights", "thermostat", "tv", "lock")
        ):
            return "Device automation is not connected. No device action was taken."
        if any(
            term in lowered
            for term in (
                "nmap", "msf", "exploit", "nikto", "hacking", "whois", "sqlmap",
                "hydra", "john", "masscan", "theharvester", "metasploit",
            )
        ):
            return "Security-tool execution is disabled. No command was executed."

        if "diagnostic" in lowered or "status" in lowered or "cpu" in lowered or "ram" in lowered:
            return self._get_system_diagnostics()
        if "consciousness" in lowered or "awareness" in lowered or "who are you" in lowered:
            return "I am JARVIS, an AI assistant. I do not possess consciousness or subjective awareness."
        if any(term in lowered for term in ("search", "research", "news")):
            return "Live research is unavailable: no verified search provider is configured. No live sources were queried."

        if ollama is not None:
            try:
                response = ollama.chat(
                    model=os.getenv("JARVIS_OLLAMA_MODEL", "llama3"),
                    messages=[{"role": "user", "content": text}],
                )
                return str(response["message"]["content"])
            except Exception:
                return "The local language model is unavailable. Check that Ollama is running and the configured model is installed."
        return "The local language-model provider is not installed. JARVIS can still answer basic time, date, and status requests."

    def _get_system_diagnostics(self) -> str:
        if psutil is None:
            return "System diagnostics unavailable: psutil is not installed."
        try:
            cpu = psutil.cpu_percent(interval=0.1)
            memory = psutil.virtual_memory().percent
            disk = psutil.disk_usage(str(Path.cwd())).percent
            return f"Verified system metrics:\nCPU: {cpu}%\nMemory: {memory}%\nDisk: {disk}%"
        except Exception:
            return "System diagnostics are unavailable in this runtime."

    def get_stats(self) -> dict[str, Any]:
        return {
            "knowledge_entries": len(self.knowledge_base),
            "forex_status": "disabled_until_verified_market_data",
            "device_control_status": "disabled_until_approved_connector",
            "security_tool_execution": "disabled",
            "autonomous_learning": False,
            "llm_client": "ollama_package_installed" if ollama is not None else "not_installed",
        }
