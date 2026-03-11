#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE_DIR="$ROOT_DIR/.mobile-mcp"
TARGET_FILE="$STATE_DIR/active-target.json"
CAPS_FILE="$ROOT_DIR/capabilities.json"
APP_QUERY="${APP_QUERY:-${1:-}}"
ANDROID_UDID="${ANDROID_UDID:-}"
WIRELESS_ADB_ADDR="${WIRELESS_ADB_ADDR:-}"
WIRELESS_ADB_PAIR_ADDR="${WIRELESS_ADB_PAIR_ADDR:-}"
WIRELESS_ADB_PAIR_CODE="${WIRELESS_ADB_PAIR_CODE:-}"
MATCH_MODE="${MATCH_MODE:-fuzzy}"

if [[ -z "$ANDROID_UDID" && $# -ge 2 ]]; then
  if [[ "${2:-}" == *.*:* ]]; then
    WIRELESS_ADB_ADDR="${WIRELESS_ADB_ADDR:-${2:-}}"
  else
    ANDROID_UDID="${2:-}"
    WIRELESS_ADB_ADDR="${WIRELESS_ADB_ADDR:-${3:-}}"
  fi
elif [[ $# -ge 2 ]]; then
  WIRELESS_ADB_ADDR="${WIRELESS_ADB_ADDR:-${2:-}}"
fi

if [[ -n "$ANDROID_UDID" && $# -ge 3 ]]; then
  WIRELESS_ADB_ADDR="${WIRELESS_ADB_ADDR:-${3:-}}"
fi

usage() {
  cat <<'EOF' >&2
usage: set-target.sh <package_or_query> [android_udid] [wireless_adb_addr]

Environment:
  APP_QUERY=...                    optional override for app package/query
  ANDROID_UDID=<device_udid>       optional explicit Android device selection
  MATCH_MODE=exact|fuzzy           default: fuzzy
  WIRELESS_ADB_ADDR=IP:PORT        optional adb connect target
  WIRELESS_ADB_PAIR_ADDR=IP:PORT   optional adb pair target
  WIRELESS_ADB_PAIR_CODE=123456    optional Android pairing code

Examples:
  ./scripts/set-target.sh settings
  ./scripts/set-target.sh settings 8e0e0987
  ANDROID_UDID=8e0e0987 ./scripts/set-target.sh settings
  MATCH_MODE=exact ./scripts/set-target.sh com.android.settings
  ./scripts/set-target.sh com.example.app 8e0e0987 192.168.1.10:36543
  WIRELESS_ADB_PAIR_ADDR=192.168.1.10:37099 WIRELESS_ADB_PAIR_CODE=123456 ./scripts/set-target.sh settings 8e0e0987 192.168.1.10:36543
EOF
}

if [[ -z "$APP_QUERY" ]]; then
  usage
  exit 2
fi

mkdir -p "$STATE_DIR"

export APP_QUERY
export MATCH_MODE
if [[ -n "$WIRELESS_ADB_ADDR" ]]; then
  export WIRELESS_ADB_ADDR
fi
if [[ -n "$ANDROID_UDID" ]]; then
  export ANDROID_UDID
fi
if [[ -n "$WIRELESS_ADB_PAIR_ADDR" ]]; then
  export WIRELESS_ADB_PAIR_ADDR
fi
if [[ -n "$WIRELESS_ADB_PAIR_CODE" ]]; then
  export WIRELESS_ADB_PAIR_CODE
fi
export PREFLIGHT_FORCE_FULL_SCAN=1

"$ROOT_DIR/scripts/preflight-app.sh" "$APP_QUERY" "${ANDROID_UDID:-}"

python3 - "$TARGET_FILE" "$CAPS_FILE" "$APP_QUERY" "$MATCH_MODE" "${WIRELESS_ADB_ADDR:-}" <<'PY'
import json
import sys
from pathlib import Path

target_file = Path(sys.argv[1])
caps_file = Path(sys.argv[2])
app_query = sys.argv[3]
match_mode = sys.argv[4]
wireless = sys.argv[5]
caps = json.loads(caps_file.read_text())
android = caps.get("android", {})
target = {
    "appQuery": app_query,
    "matchMode": match_mode,
    "wirelessAdbAddr": wireless or None,
    "appPackage": android.get("appium:appPackage"),
    "appActivity": android.get("appium:appActivity"),
    "deviceName": android.get("appium:deviceName"),
    "udid": android.get("appium:udid"),
}
target_file.write_text(json.dumps(target, ensure_ascii=True, indent=2) + "\n")
print(target_file)
PY

echo
echo "Active target updated."
echo "Next:"
echo "  ./scripts/start-session.sh smoke"
