#!/usr/bin/env bash
# Regenerate missing native Flutter scaffolding without touching Dart source.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$ROOT_DIR/JarvisAppFlutter"

if [[ ! -d "$PROJECT_DIR" ]]; then
  echo "Flutter project directory not found: $PROJECT_DIR" >&2
  exit 1
fi
if ! command -v flutter >/dev/null 2>&1; then
  echo "Flutter SDK is required. Install Flutter stable first." >&2
  exit 1
fi

# The checked-in Android/iOS folders were incomplete (no Gradle wrapper and
# an incomplete Xcode project). Replace only those generated native folders.
if [[ -x "$PROJECT_DIR/android/gradlew" && -s "$PROJECT_DIR/ios/Runner.xcodeproj/project.pbxproj" && -f "$PROJECT_DIR/ios/Podfile" ]]; then
  echo "Native Flutter scaffolding is already present."
  exit 0
fi

TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TEMP_DIR"' EXIT
GENERATED="$TEMP_DIR/jarvis_app_flutter"
CUSTOM_KOTLIN_DIR="$TEMP_DIR/custom-kotlin"
CUSTOM_KOTLIN_SOURCE="$PROJECT_DIR/android/app/src/main/kotlin"
if [[ -d "$CUSTOM_KOTLIN_SOURCE" ]]; then
  mkdir -p "$CUSTOM_KOTLIN_DIR"
  cp -R "$CUSTOM_KOTLIN_SOURCE/." "$CUSTOM_KOTLIN_DIR/"
fi

flutter create \
  --platforms=android,ios \
  --project-name jarvis_app_flutter \
  --org com.jarvis.ai \
  --no-pub \
  "$GENERATED"

# Preserve the incomplete native folders once before replacing generated files.
BACKUP_DIR="$PROJECT_DIR/.native-scaffold-backup"
if [[ ! -d "$BACKUP_DIR" ]]; then
  mkdir -p "$BACKUP_DIR"
  [[ ! -d "$PROJECT_DIR/android" ]] || cp -R "$PROJECT_DIR/android" "$BACKUP_DIR/android"
  [[ ! -d "$PROJECT_DIR/ios" ]] || cp -R "$PROJECT_DIR/ios" "$BACKUP_DIR/ios"
fi

rm -rf "$PROJECT_DIR/android" "$PROJECT_DIR/ios"
cp -R "$GENERATED/android" "$PROJECT_DIR/android"
cp -R "$GENERATED/ios" "$PROJECT_DIR/ios"

# Restore app-owned Kotlin sources after Flutter regenerates platform scaffolding.
if [[ -d "$CUSTOM_KOTLIN_DIR" ]]; then
  mkdir -p "$PROJECT_DIR/android/app/src/main/kotlin"
  cp -R "$CUSTOM_KOTLIN_DIR/." "$PROJECT_DIR/android/app/src/main/kotlin/"
fi

python3 - "$PROJECT_DIR" <<'PY'
import plistlib
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

project = Path(sys.argv[1])
android_ns = "http://schemas.android.com/apk/res/android"
ET.register_namespace("android", android_ns)

manifest_path = project / "android/app/src/main/AndroidManifest.xml"
tree = ET.parse(manifest_path)
root = tree.getroot()
application = root.find("application")
if application is None:
    raise SystemExit("Generated Android manifest has no application element.")

# Keep Android manifest element order valid: permissions, queries, application.
queries = root.find("queries")
if queries is not None and list(root).index(queries) > list(root).index(application):
    root.remove(queries)
    root.insert(list(root).index(application), queries)
if queries is None:
    queries = ET.Element("queries")
    root.insert(list(root).index(application), queries)

required_permissions = {
    "android.permission.INTERNET",
    "android.permission.ACCESS_NETWORK_STATE",
    "android.permission.RECORD_AUDIO",
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.FOREGROUND_SERVICE_DATA_SYNC",
    "android.permission.POST_NOTIFICATIONS",
}
existing_permissions = {
    item.get(f"{{{android_ns}}}name")
    for item in root.findall("uses-permission")
}
insert_at = list(root).index(queries)
for permission in sorted(required_permissions - existing_permissions):
    root.insert(
        insert_at,
        ET.Element("uses-permission", {f"{{{android_ns}}}name": permission}),
    )
    insert_at += 1

# Android 11+ package visibility for the platform speech recognition service.
speech_action = "android.speech.RecognitionService"
existing_actions = {
    action.get(f"{{{android_ns}}}name")
    for action in queries.findall(".//action")
}
if speech_action not in existing_actions:
    intent = ET.SubElement(queries, "intent")
    ET.SubElement(intent, "action", {f"{{{android_ns}}}name": speech_action})

# Register the embedded loopback backend as a non-exported foreground service.
service_name = ".LocalBackendService"
if not any(
    item.get(f"{{{android_ns}}}name") == service_name
    for item in application.findall("service")
):
    ET.SubElement(
        application,
        "service",
        {
            f"{{{android_ns}}}name": service_name,
            f"{{{android_ns}}}enabled": "true",
            f"{{{android_ns}}}exported": "false",
            f"{{{android_ns}}}stopWithTask": "false",
            f"{{{android_ns}}}foregroundServiceType": "dataSync",
        },
    )

application.set(f"{{{android_ns}}}label", "Niko AI + JARVIS")
application.set(f"{{{android_ns}}}usesCleartextTraffic", "false")
application.set(
    f"{{{android_ns}}}networkSecurityConfig",
    "@xml/network_security_config",
)
tree.write(manifest_path, encoding="utf-8", xml_declaration=True)

network_config = project / "android/app/src/main/res/xml/network_security_config.xml"
network_config.parent.mkdir(parents=True, exist_ok=True)
network_config.write_text(
    """<?xml version="1.0" encoding="utf-8"?>
<network-security-config>
    <base-config cleartextTrafficPermitted="false" />
    <domain-config cleartextTrafficPermitted="true">
        <domain includeSubdomains="false">10.0.2.2</domain>
        <domain includeSubdomains="false">localhost</domain>
        <domain includeSubdomains="false">127.0.0.1</domain>
    </domain-config>
</network-security-config>
""",
    encoding="utf-8",
)

plist_path = project / "ios/Runner/Info.plist"
with plist_path.open("rb") as source:
    info = plistlib.load(source)
info["CFBundleDisplayName"] = "Niko AI + JARVIS"
info["NSMicrophoneUsageDescription"] = (
    "JARVIS uses the microphone only when you activate voice input."
)
info["NSSpeechRecognitionUsageDescription"] = (
    "JARVIS converts your spoken command into text when you activate voice input."
)
info["NSAppTransportSecurity"] = {"NSAllowsLocalNetworking": True}
info.pop("UIBackgroundModes", None)
with plist_path.open("wb") as target:
    plistlib.dump(info, target)

# Flutter's generated Android project replaces the tracked native Gradle files.
# Re-apply an installable QA signing config after every regeneration.
gradle_candidates = [
    project / "android/app/build.gradle",
    project / "android/app/build.gradle.kts",
]
gradle_path = next((path for path in gradle_candidates if path.is_file()), None)
if gradle_path is None:
    raise SystemExit("Generated Android app Gradle file was not found.")
gradle = gradle_path.read_text(encoding="utf-8")
if "signingConfigs.debug" not in gradle and 'signingConfigs.getByName("debug")' not in gradle:
    if gradle_path.name.endswith(".kts"):
        gradle, count = re.subn(
            r"(release\s*\{)",
            r'\1\n            signingConfig = signingConfigs.getByName("debug")',
            gradle,
            count=1,
        )
    else:
        gradle, count = re.subn(
            r"(release\s*\{)",
            r'\1\n            signingConfig signingConfigs.debug',
            gradle,
            count=1,
        )
    if count != 1:
        raise SystemExit("Could not insert QA signing config into generated Gradle release build.")
    gradle_path.write_text(gradle, encoding="utf-8")

# Keep QA package identity/version stable across regenerated native scaffolding.
# The distinct QA application ID avoids signature conflicts with earlier builds
# and allows the QA candidate to be installed alongside the legacy app.
if gradle_path.name.endswith(".kts"):
    gradle = re.sub(r'(?m)^\s*applicationId\s*=.*
gradle_path.write_text(gradle, encoding="utf-8")
PY

echo "Android and iOS native scaffolding regenerated."
echo "Previous incomplete platform files are preserved in JarvisAppFlutter/.native-scaffold-backup/."
echo "Next run: cd JarvisAppFlutter && flutter pub get"
, '        applicationId = "com.jarvis.ai.niko_jarvis_qa"', gradle)
    gradle = re.sub(r'(?m)^\s*versionCode\s*=.*
gradle_path.write_text(gradle, encoding="utf-8")
PY

echo "Android and iOS native scaffolding regenerated."
echo "Previous incomplete platform files are preserved in JarvisAppFlutter/.native-scaffold-backup/."
echo "Next run: cd JarvisAppFlutter && flutter pub get"
, '        versionCode = 4', gradle)
    gradle = re.sub(r'(?m)^\s*versionName\s*=.*
gradle_path.write_text(gradle, encoding="utf-8")
PY

echo "Android and iOS native scaffolding regenerated."
echo "Previous incomplete platform files are preserved in JarvisAppFlutter/.native-scaffold-backup/."
echo "Next run: cd JarvisAppFlutter && flutter pub get"
, '        versionName = "0.1.3"', gradle)
else:
    gradle = re.sub(r"(?m)^\s*applicationId\s+.*$", "        applicationId 'com.jarvis.ai.niko_jarvis_qa'", gradle)
    gradle = re.sub(r'(?m)^\s*versionCode\s+.*
gradle_path.write_text(gradle, encoding="utf-8")
PY

echo "Android and iOS native scaffolding regenerated."
echo "Previous incomplete platform files are preserved in JarvisAppFlutter/.native-scaffold-backup/."
echo "Next run: cd JarvisAppFlutter && flutter pub get"
, '        versionCode 4', gradle)
    gradle = re.sub(r"(?m)^\s*versionName\s+.*$", "        versionName '0.1.3'", gradle)
if "com.jarvis.ai.niko_jarvis_qa" not in gradle or not re.search(r'(?m)^\s*versionCode\s*(?:=\s*)?4\s*
gradle_path.write_text(gradle, encoding="utf-8")
PY

echo "Android and iOS native scaffolding regenerated."
echo "Previous incomplete platform files are preserved in JarvisAppFlutter/.native-scaffold-backup/."
echo "Next run: cd JarvisAppFlutter && flutter pub get"
, gradle):
    raise SystemExit("QA application identity/version was not applied to Gradle.")
gradle_path.write_text(gradle, encoding="utf-8")
PY

echo "Android and iOS native scaffolding regenerated."
echo "Previous incomplete platform files are preserved in JarvisAppFlutter/.native-scaffold-backup/."
echo "Next run: cd JarvisAppFlutter && flutter pub get"
