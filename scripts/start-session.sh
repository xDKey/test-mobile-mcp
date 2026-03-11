#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARTIFACTS_DIR="$ROOT_DIR/artifacts"
SESSIONS_DIR="$ARTIFACTS_DIR/sessions"
CURRENT_SESSION_LINK="$ARTIFACTS_DIR/current-session"
STATE_DIR="$ROOT_DIR/.mobile-mcp"
TARGET_FILE="$STATE_DIR/active-target.json"
CAPS_FILE="$ROOT_DIR/capabilities.json"
APP_QUERY="${APP_QUERY:-${2:-}}"
SESSION_NAME="${SESSION_NAME:-${1:-}}"
MATCH_MODE="${MATCH_MODE:-fuzzy}"
WIRELESS_ADB_ADDR="${WIRELESS_ADB_ADDR:-${3:-}}"
WIRELESS_ADB_PAIR_ADDR="${WIRELESS_ADB_PAIR_ADDR:-}"
WIRELESS_ADB_PAIR_CODE="${WIRELESS_ADB_PAIR_CODE:-}"

usage() {
  cat <<'EOF' >&2
usage: start-session.sh <session_name> [package_or_query] [wireless_adb_addr]

Environment:
  SESSION_NAME=...                 optional override for session name
  APP_QUERY=...                    optional override for app package/query; if omitted, active target is used
  MATCH_MODE=exact|fuzzy           default: fuzzy
  WIRELESS_ADB_ADDR=IP:PORT        optional adb connect target
  WIRELESS_ADB_PAIR_ADDR=IP:PORT   optional adb pair target
  WIRELESS_ADB_PAIR_CODE=123456    optional Android pairing code

Examples:
  ./scripts/start-session.sh smoke settings
  ./scripts/start-session.sh smoke
  MATCH_MODE=exact ./scripts/start-session.sh login com.example.app
  ./scripts/start-session.sh onboarding com.example.app 192.168.1.10:36543
  WIRELESS_ADB_PAIR_ADDR=192.168.1.10:37099 WIRELESS_ADB_PAIR_CODE=123456 ./scripts/start-session.sh smoke settings 192.168.1.10:36543
EOF
}

slugify() {
  printf '%s' "$1" \
    | tr '[:upper:]' '[:lower:]' \
    | sed 's/[^a-z0-9._-]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//'
}

if [[ -z "$SESSION_NAME" ]]; then
  usage
  exit 2
fi

mkdir -p "$STATE_DIR"

if [[ -z "$APP_QUERY" && -f "$TARGET_FILE" ]]; then
  APP_QUERY="$(python3 - "$TARGET_FILE" <<'PY'
import json
import sys
from pathlib import Path

target = json.loads(Path(sys.argv[1]).read_text())
print(target.get("appQuery") or "")
PY
)"
fi

if [[ -z "$WIRELESS_ADB_ADDR" && -f "$TARGET_FILE" ]]; then
  WIRELESS_ADB_ADDR="$(python3 - "$TARGET_FILE" <<'PY'
import json
import sys
from pathlib import Path

target = json.loads(Path(sys.argv[1]).read_text())
print(target.get("wirelessAdbAddr") or "")
PY
)"
fi

if [[ "$MATCH_MODE" == "fuzzy" && -f "$TARGET_FILE" ]]; then
  TARGET_MATCH_MODE="$(python3 - "$TARGET_FILE" <<'PY'
import json
import sys
from pathlib import Path

target = json.loads(Path(sys.argv[1]).read_text())
print(target.get("matchMode") or "fuzzy")
PY
)"
  MATCH_MODE="${TARGET_MATCH_MODE:-fuzzy}"
fi

if [[ -z "$APP_QUERY" ]]; then
  echo "No app query provided and no active target is configured." >&2
  echo "Run ./scripts/set-target.sh <package_or_query> [wireless_adb_addr] first." >&2
  exit 2
fi

TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
SESSION_SLUG="$(slugify "$SESSION_NAME")"
if [[ -z "$SESSION_SLUG" ]]; then
  echo "Session name '$SESSION_NAME' produced an empty slug." >&2
  exit 1
fi

SESSION_DIR="$SESSIONS_DIR/$TIMESTAMP-$SESSION_SLUG"
SCREENSHOTS_DIR="$SESSION_DIR/screenshots"
SOURCE_DIR="$SESSION_DIR/source"
LOGS_DIR="$SESSION_DIR/logs"
REPORTS_DIR="$SESSION_DIR/reports"
CURRENT_SESSION_TMP_LINK="$ARTIFACTS_DIR/.current-session.tmp.$$"
CURRENT_SESSION_REL_TARGET="sessions/$TIMESTAMP-$SESSION_SLUG"
SESSION_COMMITTED=0

cleanup_session() {
  if [[ "$SESSION_COMMITTED" -eq 1 ]]; then
    return
  fi

  rm -f "$CURRENT_SESSION_TMP_LINK"
  rm -rf "$SESSION_DIR"
}

trap cleanup_session EXIT

mkdir -p "$SCREENSHOTS_DIR" "$SOURCE_DIR" "$LOGS_DIR" "$REPORTS_DIR"

echo "[session] $SESSION_DIR"
echo "[1/4] Created session folders"

export SESSION_DIR
export SCREENSHOTS_DIR
export SOURCE_DIR
export LOGS_DIR
export REPORTS_DIR
export APP_QUERY
export MATCH_MODE
if [[ -n "$WIRELESS_ADB_ADDR" ]]; then
  export WIRELESS_ADB_ADDR
fi
if [[ -n "$WIRELESS_ADB_PAIR_ADDR" ]]; then
  export WIRELESS_ADB_PAIR_ADDR
fi
if [[ -n "$WIRELESS_ADB_PAIR_CODE" ]]; then
  export WIRELESS_ADB_PAIR_CODE
fi
export PREFLIGHT_FORCE_FULL_SCAN=0

echo "[2/4] Running preflight"
"$ROOT_DIR/scripts/preflight-app.sh" "$APP_QUERY" | tee "$LOGS_DIR/preflight.log"

echo "[3/4] Saving session metadata"
cp "$CAPS_FILE" "$SESSION_DIR/capabilities.snapshot.json"

python3 - "$SESSION_DIR" "$CAPS_FILE" "$SESSION_NAME" "$APP_QUERY" "$MATCH_MODE" "${WIRELESS_ADB_ADDR:-}" <<'PY'
import json
import shlex
import sys
from datetime import datetime, timezone
from pathlib import Path

session_dir = Path(sys.argv[1])
caps_file = Path(sys.argv[2])
session_name = sys.argv[3]
app_query = sys.argv[4]
match_mode = sys.argv[5]
wireless = sys.argv[6]
caps = json.loads(caps_file.read_text())
android = caps.get("android", {})
metadata = {
    "createdAtUtc": datetime.now(timezone.utc).isoformat(),
    "sessionName": session_name,
    "appQuery": app_query,
    "matchMode": match_mode,
    "wirelessAdbAddr": wireless or None,
    "deviceName": android.get("appium:deviceName"),
    "udid": android.get("appium:udid"),
    "appPackage": android.get("appium:appPackage"),
    "appActivity": android.get("appium:appActivity"),
    "paths": {
        "sessionDir": str(session_dir),
        "screenshotsDir": str(session_dir / "screenshots"),
        "sourceDir": str(session_dir / "source"),
        "logsDir": str(session_dir / "logs"),
        "reportsDir": str(session_dir / "reports"),
    },
}
(session_dir / "session.json").write_text(json.dumps(metadata, ensure_ascii=True, indent=2) + "\n")

def env_line(key, value):
    return f"{key}={shlex.quote('' if value is None else str(value))}"

(session_dir / "session.env").write_text(
    "\n".join(
        [
            env_line("SESSION_NAME", session_name),
            env_line("APP_QUERY", app_query),
            env_line("MATCH_MODE", match_mode),
            env_line("WIRELESS_ADB_ADDR", wireless),
            env_line("SESSION_DIR", session_dir),
            env_line("SCREENSHOTS_DIR", session_dir / "screenshots"),
            env_line("SOURCE_DIR", session_dir / "source"),
            env_line("LOGS_DIR", session_dir / "logs"),
            env_line("REPORTS_DIR", session_dir / "reports"),
            env_line("APPIUM_APP_PACKAGE", android.get("appium:appPackage", "")),
            env_line("APPIUM_APP_ACTIVITY", android.get("appium:appActivity", "")),
            env_line("APPIUM_UDID", android.get("appium:udid", "")),
        ]
    )
    + "\n"
)
PY

cat > "$REPORTS_DIR/runbook.md" <<EOF
# Session Runbook

Session: $SESSION_NAME
Session dir: $SESSION_DIR
App query: $APP_QUERY

Next:
1. Start \`codex\` in \`$ROOT_DIR\`
2. For direct execution use one of:
   - \`prompts/01-discover-screen.txt\`
   - \`prompts/02-safe-smoke.txt\`
   - \`prompts/03-run-task-from-goal.txt\`

Artifacts for this session should be stored under:
- screenshots: $SCREENSHOTS_DIR
- source: $SOURCE_DIR
- logs: $LOGS_DIR
- reports: $REPORTS_DIR
EOF

ln -s "$CURRENT_SESSION_REL_TARGET" "$CURRENT_SESSION_TMP_LINK"
mv -Tf "$CURRENT_SESSION_TMP_LINK" "$CURRENT_SESSION_LINK"
SESSION_COMMITTED=1

echo "[4/4] Session is ready"
echo
echo "Current session:"
echo "  $SESSION_DIR"
echo
echo "Active target:"
echo "  $APP_QUERY"
echo
echo "Next commands:"
echo "  cd $ROOT_DIR"
echo "  codex"
echo
echo "Recommended prompts:"
echo "  prompts/01-discover-screen.txt"
echo "  prompts/02-safe-smoke.txt"
echo "  prompts/03-run-task-from-goal.txt"
