#!/usr/bin/env bash
# Start the JARVIS API locally without killing unrelated or existing processes.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT_DIR"

HOST="${JARVIS_HOST:-127.0.0.1}"
PORT="${JARVIS_PORT:-8000}"
ENVIRONMENT="${JARVIS_ENV:-development}"

if [[ "$ENVIRONMENT" == "production" && -z "${JARVIS_API_TOKEN:-}" ]]; then
  echo "Refusing production startup: set JARVIS_API_TOKEN through a secret manager." >&2
  exit 1
fi

if [[ "$HOST" == "0.0.0.0" && "$ENVIRONMENT" != "production" ]]; then
  echo "Refusing unauthenticated development bind to 0.0.0.0. Use 127.0.0.1 or configure production auth." >&2
  exit 1
fi

echo "Starting JARVIS API on $HOST:$PORT ($ENVIRONMENT)."
echo "Finance, device automation, live research and remote security actions remain disabled until verified connectors are installed."
exec python -m uvicorn api.bridge:app --host "$HOST" --port "$PORT"
