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
from core.brain import AdvancedBrain
from optimizer import Optimizer

class SelfAwareAgent:
    def __init__(self):
        self.memory = []
        self.optimizer = Optimizer()
        self.brain = AdvancedBrain()
        self.vector_memory = None
        self.memory_error = None
        if VectorMemory is not None:
            try:
                self.vector_memory = VectorMemory()
            except Exception as exc:
                self.memory_error = type(exc).__name__
                self.optimizer.log_error(exc)

    def speak(self, text):
        print("JARVIS:", text)
        if OLLAMA_AVAILABLE:
            try:
                import pyttsx3
                engine = pyttsx3.init()
                engine.say(text)
                engine.runAndWait()
            except Exception:
                pass

    def process_command(self, cmd):
        cmd_lower = cmd.lower()
        
        # API and desktop runtime do not execute arbitrary security tools.
        if any(term in cmd_lower for term in ("nmap", "whois", "nikto", "msfconsole", "exploit", "hacking", "theharvester", "sqlmap", "hydra", "john", "masscan", "metasploit")):
            return "Security-tool execution is disabled. No command was executed."
        if any(term in cmd_lower for term in ("forex", "trade", "trading", "eurusd", "gbpusd", "usdjpy", "gold")):
            return "Forex intelligence is disabled until verified market data is connected. No signal or trade was generated."
        elif any(term in cmd_lower for term in ("device", "control", "execute", "lights", "thermostat", "tv", "lock")):
            return "Device automation is not connected to an authenticated approval workflow. No device action was taken."
        elif "time" in cmd_lower or "clock" in cmd_lower:
            response = f"The current time is {datetime.now().strftime('%I:%M %p')}."
        elif "date" in cmd_lower:
            response = f"Today is {datetime.now().strftime('%A, %B %d, %Y')}."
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
                response = f"Full System Diagnostic:\nCPU: {cpu}%\nMemory: {mem}%\nDisk: {disk}%\nBytes Sent: {net.bytes_sent}\nBytes Recv: {net.bytes_recv}\nOnly operating-system metrics were collected; external integrations were not tested."
            else:
                response = "Full diagnostic unavailable: psutil is not installed; external integrations were not tested."
        else:
            if OLLAMA_AVAILABLE:
                try:
                    resp = ollama.chat(model='llama3', messages=[{'role': 'user', 'content': cmd}])
                    response = resp['message']['content']
                except Exception as e:
                    self.optimizer.log_error(e)
                    response = "The local language model is unavailable. Check that Ollama is running and the configured model is installed."
            else:
                response = "The local language-model client is not installed. No generated answer is available."
        
        self.memory.append({"cmd": cmd, "response": response})
        if self.vector_memory is not None:
            try:
                self.vector_memory.add(f"User: {cmd} | Jarvis: {response}")
            except Exception as exc:
                self.memory_error = type(exc).__name__
                self.optimizer.log_error(exc)
        return response