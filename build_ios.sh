#!/bin/bash
# Build JARVIS IPA (iOS)
# Run on macOS with Xcode and Flutter installed

set -euo pipefail

echo "Building JARVIS iOS IPA..."

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
bash "$ROOT_DIR/bootstrap_mobile.sh"
cd "$ROOT_DIR/JarvisAppFlutter"

echo "1. Getting dependencies..."
flutter pub get

echo "2. Installing iOS pods..."
cd ios && pod install && cd ..

echo "3. Building IPA..."
flutter build ipa --release

echo "4. Locating output files..."
find build/ios -name "*.ipa" -type f

echo "✅ IPA build complete!"
echo "Deploy via Xcode or Transporter to App Store"