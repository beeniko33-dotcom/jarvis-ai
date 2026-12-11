import os

load_dotenv()
import time
from dotenv import load_dotenv
from datetime import datetime
import psutil
import speech_recognition as sr
import pyttsx3
import ollama
from collections import deque
import json
import sys
sys.path.append('.')

try:
    from core.memory import VectorMemory
except Exception:
    VectorMemory = None
from core.brain import AdvancedBrain
from optimizer import Optimizer

# For basic memory fallback
MEMORY_FILE = "jarvis_memory.json"

class Memory:
    def __init__(self):
        self.history = deque(maxlen=50)
        self.load()

    def add(self, user_cmd, response):
        self.history.append({"time": datetime.now().isoformat(), "user": user_cmd, "jarvis": response})
        self.save()

    def load(self):
        if os.path.exists(MEMORY_FILE):
            try:
                with open(MEMORY_FILE, 'r') as f:
                    data = json.load(f)
                    self.history = deque(data, maxlen=50)
            except:
                pass

    def save(self):
        with open(MEMORY_FILE, 'w') as f:
            json.dump(list(self.history), f)

    def get_context(self):
        return "\n".join([f"User: {h['user']}\nJarvis: {h['jarvis']}" for h in list(self.history)[-5:]])

class SelfAwareAgent:
    def __init__(self):
        self.memory = Memory()
        self.performance_log = []
        self.optimizer = Optimizer()
        self.brain = AdvancedBrain()
        self.tts_engine = None
        try:
            self.tts_engine = pyttsx3.init()
        except Exception as exc:
            self.optimizer.log_error(exc)
        self.vector_memory = None
        if VectorMemory is not None:
            try:
                self.vector_memory = VectorMemory()
            except Exception as exc:
                self.optimizer.log_error(exc)
        self.cloud_speech_enabled = os.getenv("JARVIS_CLOUD_SPEECH_ENABLED", "false").lower() == "true"

    def speak(self, text):
        print("JARVIS:", text)
        if self.tts_engine is not None:
            try:
                self.tts_engine.say(text)
                self.tts_engine.runAndWait()
            except Exception as exc:
                self.optimizer.log_error(exc)

    def listen(self, device_index=None):
        if not self.cloud_speech_enabled:
            return None
        recognizer = sr.Recognizer()
        try:
            with sr.Microphone(device_index=device_index) as source:
                print("Listening. Audio is sent to Google's speech recognition service.")
                audio = recognizer.listen(source, timeout=5, phrase_time_limit=10)
                return recognizer.recognize_google(audio).lower()
        except sr.WaitTimeoutError:
            return None
        except Exception as exc:
            self.optimizer.log_error(exc)
            return None

    def self_reflect(self, cmd, response):
        # Record activity only; response length is not a quality metric and
        # this routine never changes source code or runtime permissions.
        self.performance_log.append({"cmd": cmd, "response": response, "time": time.time()})
        if len(self.performance_log) > 100:
            self.performance_log = self.performance_log[-100:]

    def process_command(self, cmd):
        context = self.memory.get_context()
        vector_context = ""
        if self.vector_memory is not None:
            try:
                vector_context = "\n".join(self.vector_memory.query(cmd))
            except Exception as exc:
                self.optimizer.log_error(exc)
        full_prompt = f"Context:\n{context}\nVector Recall:\n{vector_context}\nUser: {cmd}\nRespond as a helpful JARVIS assistant:"

        cmd_lower = cmd.lower()
        
        # Fail closed for tools that have no authenticated connector or approval workflow.
        if any(term in cmd_lower for term in ("hacking", "recon", "exploit", "nmap", "msf", "nikto", "whois", "sqlmap", "hydra", "john", "masscan", "theharvester")):
            return "Security-tool execution is disabled. No command was executed."
        if any(kw in cmd_lower for kw in ["forex", "trade", "trading", "eurusd", "gbpusd", "usdjpy", "gold", "device", "execute", "learn ", "remember", "control ", "lights", "thermostat", "tv", "lock"]):
            response = self.brain.process_command(cmd)
        elif "time" in cmd_lower or "clock" in cmd_lower:
            response = f"The current time is {datetime.now().strftime('%I:%M %p')}."
        elif "date" in cmd_lower:
            response = f"Today is {datetime.now().strftime('%A, %B %d, %Y')}."
        elif "diagnostics" in cmd_lower or "status" in cmd_lower or "cpu" in cmd_lower or "ram" in cmd_lower:
            cpu = psutil.cpu_percent()
            mem = psutil.virtual_memory().percent
            response = f"System metrics: CPU {cpu}%, Memory {mem}%. Other integrations were not tested."
        elif "joke" in cmd_lower:
            response = "Why did the AI go to therapy? Too many unresolved issues! Haha."
        elif "weather" in cmd_lower:
            response = "Weather integration is unavailable: no verified weather provider is configured."
        elif "optimize" in cmd_lower or "improve" in cmd_lower:
            self.optimizer.reflect_and_improve("User requested optimization")
            response = "Performance review recorded. JARVIS does not modify its own code automatically."
        elif "switch mic" in cmd_lower or "microphone" in cmd_lower:
            response = "Microphone selection is not implemented in this build."
        elif "reminder" in cmd_lower or "todo" in cmd_lower:
            response = f"Saved locally: {cmd}. No notification was scheduled."
            if self.vector_memory is not None:
                try:
                    self.vector_memory.add(cmd, "User reminder logged.")
                except Exception as exc:
                    self.optimizer.log_error(exc)
        elif "full diagnostic" in cmd_lower or "full system" in cmd_lower:
            cpu = psutil.cpu_percent()
            mem = psutil.virtual_memory().percent
            disk = psutil.disk_usage('/').percent
            response = f"Full System Diagnostic:\nCPU: {cpu}%\nMemory: {mem}%\nDisk: {disk}%\nOnly operating-system metrics were collected; external integrations were not tested."
        elif "shutdown" in cmd_lower or "reboot" in cmd_lower:
            response = "System control command acknowledged but safety protocol prevents actual shutdown."
        elif "search" in cmd_lower or "research" in cmd_lower or "news" in cmd_lower:
            response = "Live research is unavailable: no verified search provider is configured. No live sources were queried."
        else:
            # LLM fallback for everything else
            try:
                resp = ollama.chat(model=os.getenv('JARVIS_OLLAMA_MODEL', 'llama3'), messages=[{'role': 'user', 'content': full_prompt}])
                response = resp['message']['content']
            except Exception as e:
                self.optimizer.log_error(e)
                response = "The local language model is unavailable. Check that Ollama is running and the configured model is installed."

        self.memory.add(cmd, response)
        if self.vector_memory is not None:
            try:
                if self.vector_memory is not None:
            try:
                self.vector_memory.add(f"User: {cmd} | Jarvis: {response}")
            except Exception as exc:
                self.optimizer.log_error(exc)
            except Exception as exc:
                self.optimizer.log_error(exc)
        self.self_reflect(cmd, response)
        return response

class JarvisApp:
    def __init__(self):
        self.agent = SelfAwareAgent()

    def run(self):
        if not self.agent.cloud_speech_enabled:
            self.agent.speak(
                "JARVIS online. Cloud microphone recognition is disabled by default. "
                "Use text commands, or explicitly enable it in your local environment."
            )
            while True:
                try:
                    command = input("You: ").strip()
                except (EOFError, KeyboardInterrupt):
                    break
                if command.lower() in {"exit", "quit"}:
                    break
                if command:
                    self.agent.speak(self.agent.process_command(command))
            return

        self.agent.speak(
            "JARVIS online. Cloud speech recognition is enabled. "
            "Microphone audio may be sent to Google. Say Jarvis to begin."
        )
        try:
            for idx, name in enumerate(sr.Microphone.list_microphone_names()):
                print(f"Microphone {idx}: {name}")
        except Exception as exc:
            self.agent.optimizer.log_error(exc)

        while True:
            command = self.agent.listen()
            if command and "jarvis" in command:
                self.agent.speak("At your service.")
                follow_up = self.agent.listen()
                if follow_up:
                    self.agent.speak(self.agent.process_command(follow_up))
            time.sleep(0.5)


if __name__ == "__main__":
    JarvisApp().run()
