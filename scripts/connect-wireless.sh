#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMPOSE_FILE="$ROOT_DIR/docker-compose.real-device.yml"

if [[ $# -lt 1 || $# -gt 2 ]]; then
  cat <<'EOF' >&2
usage: connect-wireless.sh <connect_ip:port> [pairing_code]

Environment:
  PAIR_ADDR=IP:PORT  optional pairing address from Wireless debugging -> Pair device with pairing code

Examples:
  ./scripts/connect-wireless.sh 192.168.1.10:36543
  PAIR_ADDR=192.168.1.10:37099 ./scripts/connect-wireless.sh 192.168.1.10:36543 123456
EOF
  exit 2
fi

CONNECT_ADDR="$1"
PAIRING_CODE="${2:-}"
PAIR_ADDR="${PAIR_ADDR:-}"

if ! docker compose -f "$COMPOSE_FILE" ps appium | grep -q "Up"; then
  echo "Appium is not running. Start it with:" >&2
  echo "docker compose -f $COMPOSE_FILE up -d appium" >&2
  exit 1
fi

if [[ -n "$PAIRING_CODE" ]]; then
  if [[ -z "$PAIR_ADDR" ]]; then
    echo "PAIR_ADDR is required when pairing_code is provided." >&2
    echo "Use the address shown in Android: Wireless debugging -> Pair device with pairing code." >&2
    exit 2
  fi
  echo "Pairing $PAIR_ADDR"
  docker compose -f "$COMPOSE_FILE" exec -T appium adb pair "$PAIR_ADDR" "$PAIRING_CODE"
fi

echo "Connecting $CONNECT_ADDR"
docker compose -f "$COMPOSE_FILE" exec -T appium adb connect "$CONNECT_ADDR"

echo
echo "Connected devices:"
docker compose -f "$COMPOSE_FILE" exec -T appium adb devices -l
