#!/usr/bin/env bash
# Shared config for the POCO X7 Pro (rodin) unlock-request automation.
# Engine: repos/hyperos-unlock-request (talks ONLY to official Xiaomi API).
set -euo pipefail

PROJ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PY="$PROJ/.venv/bin/python"
ENGINE="$PROJ/scripts/unlock_engine.py"   # fork local do hyperos-unlock-request (calibração pelo relógio do servidor)
COOKIE="$PROJ/cookie.txt"
LOG="$PROJ/logs/attempts.log"

mkdir -p "$PROJ/logs"
