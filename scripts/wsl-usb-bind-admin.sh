#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WIN_PS1_PATH="$(wslpath -w "$SCRIPT_DIR/wsl-usb-bind-admin.ps1")"

BUSID=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --busid)
      BUSID="${2:-}"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      echo "Usage: ./scripts/wsl-usb-bind-admin.sh [--busid <BUSID>]" >&2
      exit 1
      ;;
  esac
done

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$WIN_PS1_PATH" -BusId "$BUSID"
