#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMPOSE_FILE="$ROOT_DIR/docker-compose.real-device.yml"
CAPS_FILE="$ROOT_DIR/capabilities.json"
STATE_DIR="$ROOT_DIR/.mobile-mcp"
TARGET_FILE="$STATE_DIR/active-target.json"
APP_QUERY="${APP_QUERY:-${1:-}}"
ANDROID_UDID="${ANDROID_UDID:-${2:-}}"
MATCH_MODE="${MATCH_MODE:-fuzzy}"
WIRELESS_ADB_ADDR="${WIRELESS_ADB_ADDR:-}"
WIRELESS_ADB_PAIR_ADDR="${WIRELESS_ADB_PAIR_ADDR:-}"
WIRELESS_ADB_PAIR_CODE="${WIRELESS_ADB_PAIR_CODE:-}"
APPIUM_STATUS_URL="${APPIUM_STATUS_URL:-http://127.0.0.1:4723/status}"
APPIUM_WAIT_SECONDS="${APPIUM_WAIT_SECONDS:-20}"
PREFLIGHT_FORCE_FULL_SCAN="${PREFLIGHT_FORCE_FULL_SCAN:-0}"

usage() {
  cat <<'EOF' >&2
usage: preflight-app.sh <package_or_query> [android_udid]

Environment:
  ANDROID_UDID=<device_udid>      optional explicit Android device selection
  WIRELESS_ADB_ADDR=IP:PORT       optional adb connect target
  WIRELESS_ADB_PAIR_ADDR=IP:PORT  optional adb pair target
  WIRELESS_ADB_PAIR_CODE=123456   optional Android pairing code
  MATCH_MODE=exact|fuzzy          default: fuzzy

Examples:
  ./scripts/preflight-app.sh settings
  ./scripts/preflight-app.sh settings 8e0e0987
  ANDROID_UDID=8e0e0987 ./scripts/preflight-app.sh settings
  MATCH_MODE=exact ./scripts/preflight-app.sh com.android.settings
  WIRELESS_ADB_ADDR=192.168.1.10:36543 ./scripts/preflight-app.sh com.android.settings
  WIRELESS_ADB_PAIR_ADDR=192.168.1.10:37099 WIRELESS_ADB_PAIR_CODE=123456 WIRELESS_ADB_ADDR=192.168.1.10:36543 ./scripts/preflight-app.sh com.android.settings
EOF
}

appium_container_id() {
  docker compose -f "$COMPOSE_FILE" ps -q appium
}

appium_container_state() {
  local container_id="$1"

  docker inspect --format '{{.State.Status}}' "$container_id"
}

appium_container_health() {
  local container_id="$1"

  docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$container_id"
}

appium_container_health_detail() {
  local container_id="$1"

  docker inspect --format '{{if .State.Health}}{{range .State.Health.Log}}{{printf "%s" .Output}}{{end}}{{end}}' "$container_id" \
    | tr -d '\r' \
    | awk 'NF { line = $0 } END { print line }'
}

probe_appium_http_endpoint() {
  local status_url="$1"

  python3 - "$status_url" <<'PY'
import json
import sys
import urllib.request

status_url = sys.argv[1]

try:
    with urllib.request.urlopen(status_url, timeout=3) as response:
        body = response.read().decode("utf-8", errors="replace")
except Exception as exc:
    print(f"unreachable\t{exc}")
    raise SystemExit(1)

try:
    payload = json.loads(body)
except Exception as exc:
    print(f"invalid-json\t{exc}")
    raise SystemExit(1)

if payload.get("value", {}).get("ready", True):
    print(body)
    raise SystemExit(0)

print(f"not-ready\t{body}")
raise SystemExit(2)
PY
}

wait_for_appium_ready() {
  local wait_seconds="$1"
  local deadline=$((SECONDS + wait_seconds))
  local container_id=""
  local container_state=""
  local container_health=""
  local health_detail=""
  local probe_output=""
  local probe_code=0
  local last_diag="Appium readiness check did not start."

  while (( SECONDS < deadline )); do
    container_id="$(appium_container_id)"
    if [[ -z "$container_id" ]]; then
      last_diag="container down: docker compose did not create the appium container"
      sleep 1
      continue
    fi

    container_state="$(appium_container_state "$container_id")"
    container_health="$(appium_container_health "$container_id")"

    if [[ "$container_state" != "running" ]]; then
      last_diag="container down: state=$container_state"
      if [[ "$container_state" != "created" && "$container_state" != "restarting" ]]; then
        break
      fi
      sleep 1
      continue
    fi

    if [[ "$container_health" == "unhealthy" ]]; then
      health_detail="$(appium_container_health_detail "$container_id")"
      last_diag="container unhealthy${health_detail:+: $health_detail}"
      break
    fi

    if probe_output="$(probe_appium_http_endpoint "$APPIUM_STATUS_URL")"; then
      return 0
    fi
    probe_code=$?

    case "$probe_code" in
      2)
        last_diag="HTTP endpoint responded but Appium is not ready yet: ${probe_output#*$'\t'}"
        ;;
      *)
        last_diag="HTTP endpoint unavailable at $APPIUM_STATUS_URL: ${probe_output#*$'\t'}"
        ;;
    esac

    if [[ "$container_health" == "starting" ]]; then
      last_diag="container starting: $last_diag"
    fi

    sleep 1
  done

  echo "Appium readiness check failed after ${wait_seconds}s: $last_diag" >&2
  return 1
}

read_active_target_udid() {
  if [[ ! -f "$TARGET_FILE" ]]; then
    return 0
  fi

  python3 - "$TARGET_FILE" <<'PY'
import json
import sys
from pathlib import Path

target = json.loads(Path(sys.argv[1]).read_text())
print(target.get("udid") or "")
PY
}

read_active_target_field() {
  local field_name="$1"

  if [[ ! -f "$TARGET_FILE" ]]; then
    return 0
  fi

  python3 - "$TARGET_FILE" "$field_name" <<'PY'
import json
import sys
from pathlib import Path

target = json.loads(Path(sys.argv[1]).read_text())
print(target.get(sys.argv[2]) or "")
PY
}

device_model() {
  local udid="$1"

  docker compose -f "$COMPOSE_FILE" exec -T appium adb -s "$udid" shell getprop ro.product.model \
    | tr -d '\r'
}

select_device_interactively() {
  local devices=("$@")
  local count="${#devices[@]}"
  local choice=""
  local udid=""
  local model=""

  if [[ "$count" -eq 0 ]]; then
    return 1
  fi

  echo "Multiple Android devices detected. Select one:" >&2
  for idx in "${!devices[@]}"; do
    udid="${devices[$idx]}"
    model="$(device_model "$udid")"
    if [[ -n "$model" ]]; then
      printf '  [%d] %s (%s)\n' "$((idx + 1))" "$udid" "$model" >&2
    else
      printf '  [%d] %s\n' "$((idx + 1))" "$udid" >&2
    fi
  done

  while true; do
    printf 'Enter number (1-%d): ' "$count" > /dev/tty
    IFS= read -r choice < /dev/tty || return 1
    if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= count )); then
      printf '%s\n' "${devices[$((choice - 1))]}"
      return 0
    fi
    echo "Invalid choice, try again." >&2
  done
}

select_match_interactively() {
  local matches=("$@")
  local count="${#matches[@]}"
  local choice=""

  if [[ "$count" -eq 0 ]]; then
    return 1
  fi

  echo "Multiple packages matched. Select one:" >&2
  for idx in "${!matches[@]}"; do
    printf '  [%d] %s\n' "$((idx + 1))" "${matches[$idx]}" >&2
  done

  while true; do
    printf 'Enter number (1-%d): ' "$count" > /dev/tty
    IFS= read -r choice < /dev/tty || return 1
    if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= count )); then
      printf '%s\n' "${matches[$((choice - 1))]}"
      return 0
    fi
    echo "Invalid choice, try again." >&2
  done
}

print_match_candidates_non_interactive() {
  local query="$1"
  local device_udid="$2"
  shift 2
  local matches=("$@")
  local package_name=""

  echo "Query '$query' matched multiple installed packages on device '$device_udid'." >&2
  echo "Non-interactive mode cannot choose one package automatically." >&2
  echo "Candidates:" >&2

  for package_name in "${matches[@]}"; do
    printf '  %s\n' "$package_name" >&2
  done

  echo "Run again with an exact package name or set MATCH_MODE=exact. Example:" >&2
  printf '  MATCH_MODE=exact %s/scripts/preflight-app.sh %s %s\n' "$ROOT_DIR" "${matches[0]}" "$device_udid" >&2
}

package_installed() {
  local device_udid="$1"
  local package_name="$2"

  docker compose -f "$COMPOSE_FILE" exec -T appium adb -s "$device_udid" shell pm path "$package_name" \
    | tr -d '\r' \
    | awk 'NF { found = 1 } END { exit(found ? 0 : 1) }'
}

resolve_launcher_activity() {
  local device_udid="$1"
  local package_name="$2"

  docker compose -f "$COMPOSE_FILE" exec -T appium adb -s "$device_udid" shell cmd package resolve-activity --brief "$package_name" \
    | tail -n 1 \
    | tr -d '\r' \
    | awk -F/ '{print $2}'
}

if [[ -z "$APP_QUERY" ]]; then
  usage
  exit 2
fi

echo "[1/5] Ensuring Appium container is running"
docker compose -f "$COMPOSE_FILE" up -d appium >/dev/null

if [[ -n "$WIRELESS_ADB_ADDR" ]]; then
  echo "[2/5] Connecting wireless ADB device $WIRELESS_ADB_ADDR"
  if [[ -n "$WIRELESS_ADB_PAIR_CODE" ]]; then
    PAIR_ADDR="$WIRELESS_ADB_PAIR_ADDR" \
      "$ROOT_DIR/scripts/connect-wireless.sh" "$WIRELESS_ADB_ADDR" "$WIRELESS_ADB_PAIR_CODE"
  else
    "$ROOT_DIR/scripts/connect-wireless.sh" "$WIRELESS_ADB_ADDR"
  fi
else
  echo "[2/5] Skipping wireless ADB connect"
fi

echo "[3/5] Checking Appium HTTP endpoint"
wait_for_appium_ready "$APPIUM_WAIT_SECONDS"

echo "[4/5] Resolving app package and generating capabilities for '$APP_QUERY'"
mapfile -t CONNECTED_DEVICES < <(
  docker compose -f "$COMPOSE_FILE" exec -T appium adb devices \
    | awk 'NR>1 && $2=="device" {print $1}'
)

if [[ "${#CONNECTED_DEVICES[@]}" -eq 0 ]]; then
  echo "No connected Android device with status 'device' found." >&2
  echo "Check container adb with:" >&2
  echo "  docker compose -f $COMPOSE_FILE exec -T appium adb devices -l" >&2
  echo "If you are using USB in WSL, verify USB attach and confirm 'Allow USB debugging' on the phone." >&2
  exit 1
fi

ACTIVE_TARGET_UDID=""
if [[ -z "$ANDROID_UDID" ]]; then
  ACTIVE_TARGET_UDID="$(read_active_target_udid)"
fi

if [[ -n "$ANDROID_UDID" ]]; then
  DEVICE_UDID="$ANDROID_UDID"
elif [[ -n "$ACTIVE_TARGET_UDID" ]]; then
  DEVICE_UDID="$ACTIVE_TARGET_UDID"
elif [[ "${#CONNECTED_DEVICES[@]}" -eq 1 ]]; then
  DEVICE_UDID="${CONNECTED_DEVICES[0]}"
elif [[ -t 0 && -t 1 ]]; then
  DEVICE_UDID="$(select_device_interactively "${CONNECTED_DEVICES[@]}")"
else
  echo "Multiple Android devices are connected. Explicit device selection is required." >&2
  echo "Provide ANDROID_UDID, pass <android_udid>, or run from an interactive TTY." >&2
  printf 'Connected devices:\n' >&2
  for udid in "${CONNECTED_DEVICES[@]}"; do
    printf '  %s\n' "$udid" >&2
  done
  exit 3
fi

if ! printf '%s\n' "${CONNECTED_DEVICES[@]}" | grep -Fx -- "$DEVICE_UDID" >/dev/null; then
  echo "Selected Android device '$DEVICE_UDID' is not connected with status 'device'." >&2
  printf 'Connected devices:\n' >&2
  for udid in "${CONNECTED_DEVICES[@]}"; do
    printf '  %s\n' "$udid" >&2
  done
  exit 1
fi

DEVICE_NAME="$(
  device_model "$DEVICE_UDID"
)"

CACHED_APP_QUERY="$(read_active_target_field "appQuery")"
CACHED_PACKAGE_NAME="$(read_active_target_field "appPackage")"
CACHED_ACTIVITY_NAME="$(read_active_target_field "appActivity")"
CACHED_TARGET_UDID="$(read_active_target_field "udid")"

PACKAGE_NAME=""
ACTIVITY_NAME=""

if [[ "$PREFLIGHT_FORCE_FULL_SCAN" != "1" ]] \
  && [[ -n "$CACHED_PACKAGE_NAME" ]] \
  && [[ -n "$CACHED_ACTIVITY_NAME" ]] \
  && [[ "$APP_QUERY" == "$CACHED_APP_QUERY" ]] \
  && [[ "$DEVICE_UDID" == "$CACHED_TARGET_UDID" ]]; then
  echo "     Reusing confirmed target package '$CACHED_PACKAGE_NAME' on $DEVICE_UDID"

  if ! package_installed "$DEVICE_UDID" "$CACHED_PACKAGE_NAME" >/dev/null; then
    echo "Cached target package '$CACHED_PACKAGE_NAME' is no longer installed on device $DEVICE_NAME ($DEVICE_UDID)." >&2
    echo "Run ./scripts/set-target.sh $APP_QUERY to refresh the active target." >&2
    exit 1
  fi

  RESOLVED_ACTIVITY_NAME="$(resolve_launcher_activity "$DEVICE_UDID" "$CACHED_PACKAGE_NAME")"
  if [[ -z "$RESOLVED_ACTIVITY_NAME" ]]; then
    echo "Could not resolve launcher activity for cached package '$CACHED_PACKAGE_NAME'." >&2
    echo "Run ./scripts/set-target.sh $APP_QUERY to refresh the active target." >&2
    exit 1
  fi

  PACKAGE_NAME="$CACHED_PACKAGE_NAME"
  ACTIVITY_NAME="$CACHED_ACTIVITY_NAME"
  if [[ "$RESOLVED_ACTIVITY_NAME" != "$CACHED_ACTIVITY_NAME" ]]; then
    echo "     Cached activity '$CACHED_ACTIVITY_NAME' is stale; using '$RESOLVED_ACTIVITY_NAME'"
    ACTIVITY_NAME="$RESOLVED_ACTIVITY_NAME"
  fi
else
  PACKAGE_LIST="$(
    docker compose -f "$COMPOSE_FILE" exec -T appium adb -s "$DEVICE_UDID" shell pm list packages \
      | tr -d '\r' \
      | sed 's/^package://'
  )"

  if [[ "$MATCH_MODE" == "exact" ]]; then
    MATCHES="$(printf '%s\n' "$PACKAGE_LIST" | awk -v q="$APP_QUERY" '$0 == q')"
  else
    MATCHES="$(printf '%s\n' "$PACKAGE_LIST" | grep -i -- "$APP_QUERY" || true)"
  fi

  MATCH_COUNT="$(printf '%s\n' "$MATCHES" | awk 'NF{count++} END{print count+0}')"

  if [[ "$MATCH_COUNT" -eq 0 ]]; then
    echo "No installed package matched '$APP_QUERY' on device $DEVICE_NAME ($DEVICE_UDID)." >&2
    exit 1
  fi

  if [[ "$MATCH_COUNT" -gt 1 ]]; then
    if [[ -t 0 ]]; then
      mapfile -t MATCH_ARRAY < <(printf '%s\n' "$MATCHES" | awk 'NF')
      PACKAGE_NAME="$(select_match_interactively "${MATCH_ARRAY[@]}")"
    else
      mapfile -t MATCH_ARRAY < <(printf '%s\n' "$MATCHES" | awk 'NF')
      print_match_candidates_non_interactive "$APP_QUERY" "$DEVICE_UDID" "${MATCH_ARRAY[@]}"
      exit 3
    fi
  else
    PACKAGE_NAME="$(printf '%s\n' "$MATCHES" | awk 'NF{print; exit}')"
  fi

  ACTIVITY_NAME="$(resolve_launcher_activity "$DEVICE_UDID" "$PACKAGE_NAME")"
fi

if [[ -z "$ACTIVITY_NAME" ]]; then
  echo "Could not resolve launcher activity for package '$PACKAGE_NAME'." >&2
  exit 1
fi

python3 "$ROOT_DIR/scripts/update_capabilities.py" \
  "$CAPS_FILE" \
  "$DEVICE_NAME" \
  "$DEVICE_UDID" \
  "$PACKAGE_NAME" \
  "$ACTIVITY_NAME"

echo "[5/5] Verifying capabilities.json"
python3 - "$CAPS_FILE" <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
data = json.loads(path.read_text())
android = data.get("android", {})
required = [
    "platformName",
    "appium:deviceName",
    "appium:udid",
    "appium:appPackage",
    "appium:appActivity",
]
missing = [key for key in required if not android.get(key)]
if missing:
    print(f"capabilities.json is missing required android keys: {', '.join(missing)}", file=sys.stderr)
    raise SystemExit(1)

print("capabilities.json android section is ready")
print(f"deviceName={android['appium:deviceName']}")
print(f"udid={android['appium:udid']}")
print(f"appPackage={android['appium:appPackage']}")
print(f"appActivity={android['appium:appActivity']}")
PY

cat <<EOF

Preflight passed.

Next:
1. Start or continue a 'codex' session in $ROOT_DIR
2. Use MCP server 'appium-mcp-docker'
3. Create Appium session with:
   - platform=android
   - remoteServerUrl=http://127.0.0.1:4723
   - settings from $CAPS_FILE
4. Run either:
   - prompts/01-discover-screen.txt
   - prompts/02-safe-smoke.txt
   - prompts/03-run-task-from-goal.txt
   - prompts/04-change-target.txt
EOF
