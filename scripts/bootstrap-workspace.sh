#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE_DIR="$ROOT_DIR/.mobile-mcp"

mkdir -p "$STATE_DIR"

echo "[1/2] Preparing Codex MCP integration"
"$ROOT_DIR/scripts/setup-codex-mcp.sh"

echo "[2/2] Initializing local workspace state"
python3 - "$STATE_DIR" <<'PY'
import json
import sys
from pathlib import Path

state_dir = Path(sys.argv[1])
state_dir.mkdir(parents=True, exist_ok=True)
target_file = state_dir / "active-target.json"
if not target_file.exists():
    target_file.write_text(
        json.dumps(
            {
                "appQuery": None,
                "matchMode": "fuzzy",
                "wirelessAdbAddr": None,
                "appPackage": None,
                "appActivity": None,
                "deviceName": None,
                "udid": None,
            },
            ensure_ascii=True,
            indent=2,
        )
        + "\n"
    )
PY

echo
echo "Workspace is ready."
echo "Primary commands:"
echo "  ./scripts/bootstrap-workspace.sh"
echo "  ./scripts/start-session.sh <session_name>"
echo
echo "Rare target switch:"
echo "  ./scripts/set-target.sh <package_or_query> [wireless_adb_addr]"
