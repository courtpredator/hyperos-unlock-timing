#!/usr/bin/env bash
# Full timing dry-run (~90s). Sends NO unlock request. No cookie needed.
source "$(dirname "$0")/common.sh"
exec "$PY" "$ENGINE" --rehearsal
