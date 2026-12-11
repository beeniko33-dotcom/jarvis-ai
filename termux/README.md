# JARVIS Standalone Android + Termux backend

This companion backend runs on the same Android phone, independent of Cloudflare, Supabase, or a hosted API.

## Install
1. Install Termux from the official F-Droid or Termux GitHub release source. Do not use the obsolete Play Store build.
2. Copy this folder to the phone or clone the repository in Termux.
3. Run: `bash install-termux.sh`
4. Start the backend: `jarvis-start`
5. In JARVIS app settings choose Local Termux API: `http://127.0.0.1:8765`.
6. Read the local token with `cat ~/.jarvis/api.token` inside Termux and paste it into the app's secure token field.

The backend binds only to 127.0.0.1; it is not exposed to the local Wi-Fi network. SQLite chat history is stored under ~/.jarvis. No cloud account or payment is needed.

## Optional offline language model
The included service is usable without a model for greetings, notes, date/time and arithmetic. For full open-ended offline AI, install/build a compatible llama.cpp server in Termux and download a quantized GGUF model that fits available RAM/storage. Then set:
- `JARVIS_MODEL_URL=http://127.0.0.1:8080`
- `JARVIS_MODEL=<model-name>`

Start the llama.cpp server separately before JARVIS. Model weights are intentionally not embedded in the APK: they are large, device-specific files and require user choice and storage. This repository does not silently download multi-gigabyte models.

## Safety
No shell-execution endpoint, live trading, payment, or device-control actions exist. Forex remains paper-only. The API token is generated locally and never committed.
