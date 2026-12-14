#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail
pkg update -y
pkg upgrade -y
pkg install -y python git curl nano
mkdir -p "$HOME/.jarvis"
cp "$(dirname "$0")/jarvis_local_api.py" "$HOME/.jarvis/jarvis_local_api.py"
chmod 700 "$HOME/.jarvis"
cat > "$PREFIX/bin/jarvis-start" <<'EOF'
#!/data/data/com.termux/files/usr/bin/bash
exec python "$HOME/.jarvis/jarvis_local_api.py"
EOF
chmod +x "$PREFIX/bin/jarvis-start"
cat > "$PREFIX/bin/jarvis-stop" <<'EOF'
#!/data/data/com.termux/files/usr/bin/bash
pkill -f "$HOME/.jarvis/jarvis_local_api.py" || true
EOF
chmod +x "$PREFIX/bin/jarvis-stop"
echo
echo "JARVIS Termux backend installed."
echo "Start it with: jarvis-start"
echo "Keep Termux open while using the local backend."
echo "API: http://127.0.0.1:8765"
echo "A private API token was generated at ~/.jarvis/api.token"
