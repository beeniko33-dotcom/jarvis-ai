#!/bin/bash
# Build JARVIS Windows EXE
# Run on Windows with Python/PyInstaller or use wine on Linux

set -e

echo "Building JARVIS Windows EXE..."

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT_DIR"

echo "1. Installing dependencies..."
pip install -r requirements.txt
pip install pyinstaller requests

echo "2. Building executable..."
pyinstaller jarvis.spec

echo "3. Locating output files..."
ls -la dist/

echo "✅ EXE build complete!"
echo "Run with: dist/JARVIS_AI/JARVIS_AI.exe"