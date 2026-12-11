#!/usr/bin/env python3
"""JARVIS local-first API for Termux. Binds to loopback only."""
import json, os, re, sqlite3, urllib.request, urllib.error
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path.home() / ".jarvis"
ROOT.mkdir(parents=True, exist_ok=True)
DB = ROOT / "jarvis.sqlite3"
HOST, PORT = "127.0.0.1", int(os.environ.get("JARVIS_PORT", "8765"))
MODEL_URL = os.environ.get("JARVIS_MODEL_URL", "").rstrip("/")
MODEL_NAME = os.environ.get("JARVIS_MODEL", "local-model")
TOKEN_FILE = ROOT / "api.token"
if not TOKEN_FILE.exists():
    import secrets
    TOKEN_FILE.write_text(secrets.token_urlsafe(32))
TOKEN = TOKEN_FILE.read_text().strip()

def db():
    con = sqlite3.connect(DB)
    con.row_factory = sqlite3.Row
    con.execute("""CREATE TABLE IF NOT EXISTS messages(
        id INTEGER PRIMARY KEY AUTOINCREMENT, role TEXT NOT NULL,
        content TEXT NOT NULL, created_at TEXT NOT NULL)""")
    return con

def local_reply(text):
    q = text.strip()
    low = q.lower()
    if re.match(r"^(hi|hello|hey|good morning|good afternoon|good evening)\b", low):
        hour = datetime.now().hour
        greet = "Good morning" if hour < 12 else "Good afternoon" if hour < 17 else "Good evening"
        return f"{greet}. JARVIS local assistant is online. I can help with notes, calculations, planning and device-local information."
    if re.search(r"\b(time|what time)\b", low):
        return "Device time: " + datetime.now().astimezone().strftime("%I:%M %p")
    if re.search(r"\b(date|today|what day)\b", low):
        return "Today is " + datetime.now().astimezone().strftime("%A, %B %d, %Y")
    if low.startswith(("remember ", "note ", "save note ")):
        note = re.sub(r"^(remember|note|save note)[: ]+", "", q, flags=re.I)
        with db() as con:
            con.execute("INSERT INTO messages(role,content,created_at) VALUES(?,?,?)",
                        ("note", note, datetime.now(timezone.utc).isoformat()))
        return "Saved your note locally on this phone."
    if low in ("show notes", "list notes", "my notes"):
        with db() as con:
            rows = con.execute("SELECT content FROM messages WHERE role='note' ORDER BY id DESC LIMIT 50").fetchall()
        return "Your local notes:\n" + ("\n".join(f"{i+1}. {r['content']}" for i,r in enumerate(rows)) if rows else "No notes saved yet.")
    if low.startswith(("clear notes", "delete all notes")):
        with db() as con: con.execute("DELETE FROM messages WHERE role='note'")
        return "Local notes cleared."
    m = re.fullmatch(r"\s*(-?\d+(?:\.\d+)?)\s*([+*/-])\s*(-?\d+(?:\.\d+)?)\s*[?=]?\s*", q)
    if m:
        a, op, b = float(m.group(1)), m.group(2), float(m.group(3))
        if op == "/" and b == 0: return "Division by zero is undefined."
        v = {"+":a+b, "-":a-b, "*":a*b, "/":a/b}[op]
        return f"The answer is {int(v) if v.is_integer() else v}."
    if re.search(r"\b(forex|trade|trading|payment|transfer money|buy|sell|execute|shutdown|reboot)\b", low):
        return "This local build does not execute financial or device actions. No action was taken. Forex remains paper-only."
    if low in ("help", "what can you do"):
        return "I can chat through the optional local language model, save and list private notes, calculate simple expressions, and report local date/time. External actions and live trading are disabled."
    return ("The local language model is not configured yet. I am still online and can handle notes, date/time and simple arithmetic. "
            "To enable open-ended offline AI, configure a llama.cpp server at JARVIS_MODEL_URL (OpenAI-compatible /v1/chat/completions).")

def model_reply(text):
    if not MODEL_URL: return None
    with db() as con:
        rows=con.execute("SELECT role,content FROM messages WHERE role IN ('user','assistant') ORDER BY id DESC LIMIT 10").fetchall()
    messages=[{"role":"system","content":"You are JARVIS, a private local-first assistant. Be useful and honest. Do not claim external actions. No financial transactions or live Forex trades."}]
    messages += [{"role":r["role"],"content":r["content"]} for r in reversed(rows)]
    messages.append({"role":"user","content":text})
    payload=json.dumps({"model":MODEL_NAME,"messages":messages,"temperature":0.4}).encode()
    req=urllib.request.Request(MODEL_URL+"/v1/chat/completions",data=payload,headers={"Content-Type":"application/json"})
    try:
        with urllib.request.urlopen(req,timeout=75) as res:
            data=json.loads(res.read())
            return data["choices"][0]["message"]["content"].strip()
    except Exception:
        return None

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_): pass
    def send_json(self, data, status=200):
        raw=json.dumps(data).encode()
        self.send_response(status); self.send_header("Content-Type","application/json")
        self.send_header("Content-Length",str(len(raw))); self.send_header("Cache-Control","no-store"); self.end_headers()
        self.wfile.write(raw)
    def authorized(self):
        return self.headers.get("Authorization","") == "Bearer "+TOKEN
    def do_GET(self):
        if self.path == "/healthz":
            return self.send_json({"status":"ok","service":"jarvis-termux","runtime":"android-termux"})
        if not self.authorized(): return self.send_json({"detail":"Authentication required."},401)
        if self.path == "/diagnostic":
            return self.send_json({"status":"online","runtime":"android-termux","model":"configured" if MODEL_URL else "rules-only","database":"sqlite","forex":"paper_only","external_actions":"disabled"})
        if self.path == "/conversation":
            with db() as con: rows=con.execute("SELECT role,content,created_at FROM messages WHERE role IN ('user','assistant') ORDER BY id DESC LIMIT 50").fetchall()
            return self.send_json({"messages":[dict(r) for r in reversed(rows)]})
        return self.send_json({"detail":"Not found."},404)
    def do_POST(self):
        if self.path != "/command": return self.send_json({"detail":"Not found."},404)
        if not self.authorized(): return self.send_json({"detail":"Authentication required."},401)
        try:
            size=int(self.headers.get("Content-Length","0"))
            if size < 2 or size > 8192: return self.send_json({"detail":"Invalid request size."},413)
            body=json.loads(self.rfile.read(size)); text=body.get("command","").strip()
            if not isinstance(text,str) or not text or len(text)>4000: return self.send_json({"detail":"Command must be 1-4000 characters."},422)
        except Exception: return self.send_json({"detail":"Invalid JSON."},400)
        with db() as con: con.execute("INSERT INTO messages(role,content,created_at) VALUES(?,?,?)",("user",text,datetime.now(timezone.utc).isoformat()))
        answer=model_reply(text) or local_reply(text)
        with db() as con: con.execute("INSERT INTO messages(role,content,created_at) VALUES(?,?,?)",("assistant",answer,datetime.now(timezone.utc).isoformat()))
        return self.send_json({"response":answer,"runtime":"termux-local"})
    def do_OPTIONS(self): self.send_response(204); self.end_headers()

if __name__ == "__main__":
    print(f"JARVIS local API listening on http://{HOST}:{PORT}")
    print(f"API token stored privately at {TOKEN_FILE}")
    ThreadingHTTPServer((HOST,PORT),Handler).serve_forever()
