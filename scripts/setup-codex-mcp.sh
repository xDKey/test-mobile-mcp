#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE_NAME="${IMAGE_NAME:-mobile-mcp-test/appium-mcp}"
SERVER_NAME="${SERVER_NAME:-appium-mcp-docker}"
TEMP_SERVER_NAME="${SERVER_NAME}__validate__$$"
CURRENT_SESSION_DIR="$ROOT_DIR/artifacts/current-session"
SESSION_DIR="/workspace/artifacts/current-session"
SCREENSHOTS_DIR="$SESSION_DIR/screenshots"
SOURCE_DIR="$SESSION_DIR/source"
REPORTS_DIR="$SESSION_DIR/reports"
TMP_DIR="$(mktemp -d)"
PREVIOUS_CONFIG_JSON="$TMP_DIR/${SERVER_NAME}.json"

cleanup() {
  codex mcp remove "$TEMP_SERVER_NAME" >/dev/null 2>&1 || true
  rm -rf "$TMP_DIR"
}

add_server() {
  local server_name="$1"
  shift

  codex mcp add "$server_name" \
    --env IMAGE_NAME="$IMAGE_NAME" \
    --env CAPABILITIES_CONFIG=/workspace/capabilities.json \
    --env SESSION_DIR="$SESSION_DIR" \
    --env SCREENSHOTS_DIR="$SCREENSHOTS_DIR" \
    --env SOURCE_DIR="$SOURCE_DIR" \
    --env REPORTS_DIR="$REPORTS_DIR" \
    --env NO_UI=true \
    -- "$@"
}

restore_server_from_snapshot() {
  local server_name="$1"
  local snapshot_path="$2"

  [[ -s "$snapshot_path" ]] || return 1

  local -a restore_args=()
  mapfile -d '' -t restore_args < <(
    node - "$snapshot_path" <<'NODE'
const fs = require("fs");

const snapshotPath = process.argv[2];
const config = JSON.parse(fs.readFileSync(snapshotPath, "utf8"));
const transport = config.transport ?? {};

if (transport.type !== "stdio") {
  console.error("Only stdio MCP transports can be restored by this script.");
  process.exit(1);
}

for (const [key, value] of Object.entries(transport.env ?? {})) {
  process.stdout.write("--env\0");
  process.stdout.write(`${key}=${String(value)}\0`);
}

process.stdout.write("--\0");
process.stdout.write(`${transport.command}\0`);

for (const arg of transport.args ?? []) {
  process.stdout.write(`${String(arg)}\0`);
}
NODE
  )

  codex mcp add "$server_name" "${restore_args[@]}"
}

trap cleanup EXIT

mkdir -p \
  "$ROOT_DIR/artifacts/sessions/bootstrap/screenshots" \
  "$ROOT_DIR/artifacts/sessions/bootstrap/source" \
  "$ROOT_DIR/artifacts/sessions/bootstrap/logs" \
  "$ROOT_DIR/artifacts/sessions/bootstrap/reports"
if [[ ! -L "$CURRENT_SESSION_DIR" && ! -e "$CURRENT_SESSION_DIR" ]]; then
  ln -sfn "sessions/bootstrap" "$CURRENT_SESSION_DIR"
fi

echo "[1/3] Building Docker image $IMAGE_NAME"
docker build -t "$IMAGE_NAME" -f "$ROOT_DIR/docker/appium-mcp/Dockerfile" "$ROOT_DIR"

echo "[2/3] Refreshing Codex MCP server '$SERVER_NAME'"
had_previous_registration=false
if codex mcp get "$SERVER_NAME" >/dev/null 2>&1; then
  had_previous_registration=true
  codex mcp get "$SERVER_NAME" --json >"$PREVIOUS_CONFIG_JSON"
fi

echo "[3/3] Validating and updating Codex MCP server '$SERVER_NAME'"
add_server "$TEMP_SERVER_NAME" node "$ROOT_DIR/scripts/appium-mcp-bridge.js"
codex mcp get "$TEMP_SERVER_NAME" --json >/dev/null

if $had_previous_registration; then
  codex mcp remove "$SERVER_NAME"
fi

if ! add_server "$SERVER_NAME" node "$ROOT_DIR/scripts/appium-mcp-bridge.js"; then
  if $had_previous_registration; then
    echo "Failed to update '$SERVER_NAME'. Restoring previous MCP registration..." >&2
    codex mcp remove "$SERVER_NAME" >/dev/null 2>&1 || true
    restore_server_from_snapshot "$SERVER_NAME" "$PREVIOUS_CONFIG_JSON"
  fi
  exit 1
fi

echo
echo "Codex MCP setup is ready."
echo "Server name: $SERVER_NAME"
echo "Workspace: $ROOT_DIR"
echo
echo "Verify with:"
echo "  codex mcp list"
echo "  codex mcp get $SERVER_NAME"
