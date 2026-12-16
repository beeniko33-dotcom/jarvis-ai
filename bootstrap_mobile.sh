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
CUSTOM_IOS_SOURCE="$PROJECT_DIR/ios/Runner/NikoCreatorEngine.swift"
if [[ -f "$CUSTOM_IOS_SOURCE" ]]; then
  cp "$CUSTOM_IOS_SOURCE" "$TEMP_DIR/NikoCreatorEngine.swift"
fi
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
# Keep the native creator source in the compiled AppDelegate file so the generated
# Xcode project needs no manually maintained PBX file-reference identifiers.
if [[ -f "$TEMP_DIR/NikoCreatorEngine.swift" ]] && ! grep -q "final class NikoCreatorEngine" "$PROJECT_DIR/ios/Runner/AppDelegate.swift"; then
  cat "$TEMP_DIR/NikoCreatorEngine.swift" >> "$PROJECT_DIR/ios/Runner/AppDelegate.swift"
fi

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

# Flutter's generated template can vary across SDK versions. Explicitly declare
# the launcher activity so the QA APK always has a resolvable MAIN/LAUNCHER entry.
activity_name = "com.jarvis.ai.jarvis_app_flutter.MainActivity"
activity = next(
    (item for item in application.findall("activity")
     if item.get(f"{{{android_ns}}}name", "").endswith("MainActivity")),
    None,
)
if activity is None:
    activity = ET.SubElement(application, "activity")
activity.set(f"{{{android_ns}}}name", activity_name)
activity.set(f"{{{android_ns}}}exported", "true")
activity.set(f"{{{android_ns}}}launchMode", "singleTop")
activity.set(f"{{{android_ns}}}theme", "@style/LaunchTheme")
activity.set(
    f"{{{android_ns}}}configChanges",
    "orientation|keyboardHidden|keyboard|screenSize|smallestScreenSize|locale|layoutDirection|fontScale|screenLayout|density|uiMode",
)
activity.set(f"{{{android_ns}}}hardwareAccelerated", "true")
activity.set(f"{{{android_ns}}}windowSoftInputMode", "adjustResize")
for old_filter in list(activity.findall("intent-filter")):
    activity.remove(old_filter)
intent_filter = ET.SubElement(activity, "intent-filter")
ET.SubElement(intent_filter, "action", {f"{{{android_ns}}}name": "android.intent.action.MAIN"})
ET.SubElement(intent_filter, "category", {f"{{{android_ns}}}name": "android.intent.category.LAUNCHER"})
for old_meta in list(activity.findall("meta-data")):
    if old_meta.get(f"{{{android_ns}}}name") == "io.flutter.embedding.android.NormalTheme":
        activity.remove(old_meta)
ET.SubElement(
    activity,
    "meta-data",
    {
        f"{{{android_ns}}}name": "io.flutter.embedding.android.NormalTheme",
        f"{{{android_ns}}}resource": "@style/NormalTheme",
    },
)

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
service_name = "com.jarvis.ai.jarvis_app_flutter.LocalBackendService"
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
info["MinimumOSVersion"] = "13.0"
info["UIRequiredDeviceCapabilities"] = ["arm64"]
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
# A separate QA package avoids update-signature conflicts with older installations.
gradle_lines = gradle.splitlines()
found_application_id = False
found_version_code = False
found_version_name = False
for index, line in enumerate(gradle_lines):
    key = line.strip()
    if key.startswith("applicationId"):
        if gradle_path.name.endswith(".kts"):
            gradle_lines[index] = '        applicationId = "com.jarvis.ai.niko_jarvis_qa"'
        else:
            gradle_lines[index] = "        applicationId 'com.jarvis.ai.niko_jarvis_qa'"
        found_application_id = True
    elif key.startswith("versionCode"):
        gradle_lines[index] = "        versionCode = 4" if gradle_path.name.endswith(".kts") else "        versionCode 4"
        found_version_code = True
    elif key.startswith("versionName"):
        gradle_lines[index] = '        versionName = "0.1.3"' if gradle_path.name.endswith(".kts") else "        versionName '0.1.3'"
        found_version_name = True
if not (found_application_id and found_version_code and found_version_name):
    raise SystemExit("QA application identity/version was not applied to Gradle.")
gradle = "\n".join(gradle_lines) + "\n"
gradle_path.write_text(gradle, encoding="utf-8")
PY

# Register the first-party Niko Creator MethodChannel in the generated iOS host.
APP_DELEGATE="$PROJECT_DIR/ios/Runner/AppDelegate.swift"
if [[ -f "$APP_DELEGATE" ]] && ! grep -q "NikoCreatorEngine.register" "$APP_DELEGATE"; then
  python3 - "$APP_DELEGATE" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
source = path.read_text()
registration = 'NikoCreatorEngine.register(with: self.registrar(forPlugin: "NikoCreatorEngine")!)'
# Flutter templates differ across SDK versions. Prefer the traditional plugin
# registration point; otherwise inject immediately before the superclass launch.
needles = [
    "GeneratedPluginRegistrant.register(with: self)",
    "GeneratedPluginRegistrant.register(with: self)",
]
for needle in needles:
    if needle in source:
        source = source.replace(needle, needle + "\n    " + registration, 1)
        break
else:
    pattern = r"(\s*)return\s+super\.application\("
    match = re.search(pattern, source)
    if not match:
        raise SystemExit("Unsupported generated AppDelegate.swift: no Flutter registration or superclass launch point.")
    source = source[:match.start()] + match.group(1) + registration + "\n" + source[match.start():]
path.write_text(source)
PY
fi
echo "Android and iOS native scaffolding regenerated."
echo "Previous incomplete platform files are preserved in JarvisAppFlutter/.native-scaffold-backup/."
echo "Next run: cd JarvisAppFlutter && flutter pub get"
