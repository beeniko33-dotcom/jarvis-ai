import os
from datetime import datetime

try:
    import ollama
    OLLAMA_AVAILABLE = True
except ImportError:
    OLLAMA_AVAILABLE = False

try:
    import psutil
    PSUTIL_AVAILABLE = True
except ImportError:
    PSUTIL_AVAILABLE = False

try:
    from core.memory import VectorMemory
except Exception:
    VectorMemory = None

try:
    from core.conversations import ConversationStore
except Exception:
    ConversationStore = None

from core.brain import AdvancedBrain
from optimizer import Optimizer


class SelfAwareAgent:
    def __init__(self):
        self.optimizer = Optimizer()
        self.brain = AdvancedBrain()
        self.memory = []
        self.conversation_store = None
        self.conversation_error = None
        if ConversationStore is not None:
            try:
                self.conversation_store = ConversationStore()
                self.memory = self.conversation_store.recent_messages(limit=50)
            except Exception as exc:
                self.conversation_error = type(exc).__name__
                self.optimizer.log_error(exc)

        self.vector_memory = None
        self.memory_error = None
        if VectorMemory is not None:
            try:
                self.vector_memory = VectorMemory()
            except Exception as exc:
                self.memory_error = type(exc).__name__
                self.optimizer.log_error(exc)

    def get_conversation(self, limit=50):
        if self.conversation_store is not None:
            try:
                return self.conversation_store.recent_messages(limit=limit)
            except Exception as exc:
                self.conversation_error = type(exc).__name__
                self.optimizer.log_error(exc)
        return self.memory[-max(1, min(int(limit), 100)):]

    def _record_turn(self, command, response):
        if self.conversation_store is not None:
            try:
                self.conversation_store.append_turn(command, response)
                self.memory = self.conversation_store.recent_messages(limit=50)
            except Exception as exc:
                self.conversation_error = type(exc).__name__
                self.optimizer.log_error(exc)
                self.memory.extend([
                    {"role": "user", "content": command},
                    {"role": "assistant", "content": response},
                ])
                self.memory = self.memory[-50:]
        else:
            self.memory.extend([
                {"role": "user", "content": command},
                {"role": "assistant", "content": response},
            ])
            self.memory = self.memory[-50:]

        if self.vector_memory is not None:
            try:
                self.vector_memory.add(f"User: {command} | JARVIS: {response}")
            except Exception as exc:
                self.memory_error = type(exc).__name__
                self.optimizer.log_error(exc)
        return response

    def speak(self, text):
        print("JARVIS:", text)
        try:
            import pyttsx3
            engine = pyttsx3.init()
            engine.say(text)
            engine.runAndWait()
        except Exception:
            pass

    def process_command(self, cmd):
        cmd_lower = cmd.lower()

        # These actions remain disabled until verified connectors and approvals exist.
        if any(term in cmd_lower for term in (
            "nmap", "whois", "nikto", "msfconsole", "exploit", "hacking",
            "theharvester", "sqlmap", "hydra", "john", "masscan", "metasploit",
        )):
            return self._record_turn(cmd, "Security-tool execution is disabled. No command was executed.")

        if any(term in cmd_lower for term in (
            "forex", "trade", "trading", "eurusd", "gbpusd", "usdjpy", "gold",
        )):
            return self._record_turn(
                cmd,
                "Forex intelligence is disabled until verified market data is connected. No market signal or trade was generated.",
            )
        elif any(term in cmd_lower for term in (
            "device", "control", "execute", "lights", "thermostat", "tv", "lock",
        )):
            return self._record_turn(
                cmd,
                "Device automation is not connected to an authenticated approval workflow. No device action was taken.",
            )
        elif "time" in cmd_lower or "clock" in cmd_lower:
            response = f"The current time is {datetime.now().astimezone().strftime('%I:%M %p')}."
        elif "date" in cmd_lower:
            response = f"Today is {datetime.now().astimezone().strftime('%A, %B %d, %Y')}."
        elif "diagnostics" in cmd_lower or "status" in cmd_lower or "cpu" in cmd_lower or "ram" in cmd_lower:
            if PSUTIL_AVAILABLE:
                cpu = psutil.cpu_percent()
                mem = psutil.virtual_memory().percent
                response = f"System metrics: CPU {cpu}%, Memory {mem}%. Other integrations were not tested."
            else:
                response = "System metrics are unavailable; no integration health checks were performed."
        elif "joke" in cmd_lower:
            response = "Why did the AI go to therapy? Too many unresolved issues! Haha."
        elif "weather" in cmd_lower:
            response = "Weather integration is unavailable: no verified weather provider is configured."
        elif "optimize" in cmd_lower or "improve" in cmd_lower:
            self.optimizer.reflect_and_improve("User requested optimization")
            response = "Performance review recorded. JARVIS does not modify its own code automatically."
        elif "search" in cmd_lower or "research" in cmd_lower or "news" in cmd_lower:
            response = "Live research is unavailable: no verified search provider is configured. No live sources were queried."
        elif "learn" in cmd_lower or "remember" in cmd_lower:
            response = self.brain.process_command(cmd)
        elif "who are you" in cmd_lower or "yourself" in cmd_lower:
            response = self.brain.process_command(cmd)
        elif "consciousness" in cmd_lower or "awareness" in cmd_lower:
            response = self.brain.process_command(cmd)
        elif "think" in cmd_lower:
            response = self.brain.process_command(cmd)
        elif "full diagnostic" in cmd_lower or "full system" in cmd_lower:
            if PSUTIL_AVAILABLE:
                cpu = psutil.cpu_percent()
                mem = psutil.virtual_memory().percent
                disk = psutil.disk_usage('/').percent
                net = psutil.net_io_counters()
                response = (
                    f"Full System Diagnostic:\nCPU: {cpu}%\nMemory: {mem}%\nDisk: {disk}%\n"
                    f"Bytes Sent: {net.bytes_sent}\nBytes Recv: {net.bytes_recv}\n"
                    "Only operating-system metrics were collected; external integrations were not tested."
                )
            else:
                response = "Full diagnostic unavailable: psutil is not installed; external integrations were not tested."
        else:
            if OLLAMA_AVAILABLE:
                try:
                    messages = [
                        {"role": item["role"], "content": item["content"]}
                        for item in self.memory[-20:]
                        if item.get("role") in {"user", "assistant"} and item.get("content")
                    ]
                    messages.append({"role": "user", "content": cmd})
                    resp = ollama.chat(
                        model=os.getenv("JARVIS_OLLAMA_MODEL", "llama3"),
                        messages=messages,
                    )
                    response = resp["message"]["content"]
                except Exception as exc:
                    self.optimizer.log_error(exc)
                    response = "The local language model is unavailable. Check that Ollama is running and the configured model is installed."
            else:
                response = "The local language-model client is not installed. No generated answer is available."

        return self._record_turn(cmd, response)
