# JARVIS AI — Mobile Build Guide

## Requirements

- Flutter stable and Dart 3.3 or newer.
- Android builds: Android SDK and Android Studio/ADB.
- iOS builds: macOS, Xcode, and Apple signing for device/App Store release.
- Backend: Python 3.11+, the JARVIS API dependencies, and optional local Ollama.

## 1. Start the API

From the repository root:

```bash
python -m pip install -r requirements-api.txt
cp .env.example .env
uvicorn api.bridge:app --host 127.0.0.1 --port 8000
```

For local development, keep the API on a trusted network. For production, use HTTPS, set `JARVIS_ENV=production`, and configure `JARVIS_API_TOKEN` through a secret manager.

## 2. Generate native project scaffolding

The checked-in Android/iOS folders were incomplete. Generate current platform wrappers using your installed Flutter SDK:

```bash
bash bootstrap_mobile.sh
```

This replaces only the generated `android/` and `ios/` directories after preserving their current contents in the git-ignored `JarvisAppFlutter/.native-scaffold-backup/` folder. It does not modify Dart source. It also configures microphone/speech disclosures and permits cleartext HTTP only for local emulator/loopback hosts; production endpoints must use HTTPS.

## 3. Build one universal Android APK

From the repository root:

```bash
cd JarvisAppFlutter
flutter pub get
flutter analyze --no-fatal-infos
flutter build apk --release
```

The universal output is:

`build/app/outputs/flutter-apk/app-release.apk`

It includes supported Android ABIs in one installer, avoiding the previous ARM64-only split package.

For a local QA build, the Gradle release variant is signed with the local debug keystore so Android can install it. This is **not a production signing identity**. CI QA signatures may change between builds. If Android reports an update/signature conflict, uninstall the older JARVIS app first (this removes its local app data), then install the new APK. For a public release or seamless upgrades, configure a stable owner-controlled upload keystore in protected CI secrets; never commit the keystore or passwords.

Install from ADB:

```bash
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

If installation still fails, capture the exact Android error. With USB debugging enabled, run:

```bash
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb logcat -d -t 500 | grep -iE 'PackageManager|INSTALL_FAILED|signature|parse'
```

## 4. Build iOS (macOS only)

```bash
cd JarvisAppFlutter
flutter pub get
flutter build ios --release --no-codesign
```

For a signed IPA, configure an Apple development team and signing profile in Xcode, then run:

```bash
flutter build ipa --release
```

## API connection settings

Open **Connection settings** inside the mobile app.

- Android emulator default: `http://10.0.2.2:8000`.
- iOS simulator: set `http://127.0.0.1:8000`.
- Physical devices: use a reachable HTTPS API URL. The local Android cleartext allowlist is intentionally restricted to emulator/loopback addresses.
- If the API runs in production mode, paste its bearer token into the app's token field. The token is kept in memory for the current app session and is not stored on disk.

## Niko AI workspace inside the same APK

The home screen includes a **Niko AI workspace** entry. Sign in with the existing Niko QA account; the app uses the Supabase Auth password grant over HTTPS and stores access/refresh tokens only in Android secure storage. The client contains only the QA project's public publishable key. Provider credentials and service-role keys remain server-side.

The Niko workspace connects to the authenticated `niko-api` Edge Function and provides:
- Free-tier Niko chat with automatic research routing when the QA runtime returns sources.
- An optional four-call specialist panel with a synthesis response.
- Read-only task queue, owner-memory and connector-registry tabs, backed by the authenticated Niko API.
- Live runtime diagnostics for free model availability, research, owner memory and connected tools.
- Persistent server-side conversation context, with the current conversation ID stored securely on the device.

The unified app keeps JARVIS's embedded offline assistant, Browser, Content Studio and Optimizer alongside Niko's authenticated workspace. Niko chat is a cloud feature and requires internet access and an existing Niko account; JARVIS standalone mode remains available offline.

**Safety state is intentionally preserved:** paid inference is disabled, Niko external execution is disabled, production mutations are disabled, and Forex remains paper-only. A connector must be separately connected and authorized before it can be used. The specialist panel uses multiple free-tier model calls and is subject to the provider's free-tier quotas.

## Voice and privacy

- Microphone and speech-recognition permission prompts occur only after the user taps **Voice Input**. Bluetooth headset access is intentionally disabled to avoid requesting extra Bluetooth permissions.
- Speech recognition is limited to short command sessions; it is not always-on listening. The platform recognizer may use network services (for example, Google/Apple); do not speak passwords, financial details, or other sensitive information.
- Text commands remain available if speech recognition or text-to-speech is unavailable.
- No background audio service is configured.

## Current limitations

The mobile app connects to the shared single-user JARVIS API token and can restore the last 50 messages from the server-side SQLite conversation store. Per-user identity, tenant isolation, and secure multi-account token storage are not yet implemented. Finance, trading, device automation, and remote security actions remain disabled until their server-side connectors and approval tests exist.
