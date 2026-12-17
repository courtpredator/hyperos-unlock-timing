#!/usr/bin/env bash
# Read-only: shows the Xiaomi account unlock status. Sends NO unlock request.
source "$(dirname "$0")/common.sh"
exec "$PY" "$ENGINE" --check --cookie "$COOKIE"
