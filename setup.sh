#!/usr/bin/env bash
# Local-first JARVIS API setup. Does not download LLM models automatically.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT_DIR"

python -m pip install --upgrade pip
python -m pip install -r requirements-api.txt

if ! command -v ollama >/dev/null 2>&1; then
  echo "Optional: install Ollama separately if you want local LLM inference."
else
  echo "Ollama is installed. Pull a model manually when you are ready, for example: ollama pull llama3"
fi

echo "API dependencies installed."
echo "Start locally with: python -m uvicorn api.bridge:app --host 127.0.0.1 --port 8000"
