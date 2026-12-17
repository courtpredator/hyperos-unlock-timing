#!/usr/bin/env bash
# Installs a daily cron job that starts the unlock-request attempt 4 min before the
# quota reset (00:00 Beijing = 23:56 Beijing start), converted to this machine's time zone.
# The engine itself waits precisely for the reset and fires timed to the ms.
#
# Run:   bash scripts/setup_cron.sh         # install
#        bash scripts/setup_cron.sh remove  # uninstall
set -euo pipefail
PROJ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TAG="# pocox7pro-unlock"
# 23:56 Beijing in local time (works in any time zone).
read -r H M < <(date -d 'TZ="Asia/Shanghai" 23:56' '+%-H %-M')
CH=$(( (H + 21) % 24 ))   # daily check 3 h before
LINE="$M $H * * * /usr/bin/env bash $PROJ/scripts/run_unlock_attempt.sh >> $PROJ/logs/cron.log 2>&1 $TAG"
CHECK="0 $CH * * * /usr/bin/env bash $PROJ/scripts/daily_check.sh >> $PROJ/logs/cron.log 2>&1 $TAG"

current="$(crontab -l 2>/dev/null || true)"
cleaned="$(printf '%s\n' "$current" | grep -vF "$TAG" || true)"

if [[ "${1:-}" == "remove" ]]; then
  printf '%s\n' "$cleaned" | crontab -
  echo "Cron job removido."
  exit 0
fi

{ printf '%s\n' "$cleaned"; printf '%s\n' "$CHECK" "$LINE"; } | crontab -
echo "Cron instalado:"
crontab -l | grep -F "$TAG"
echo
echo "Reset da cota: 00:00 Pequim. O cron inicia 4 min antes ($(printf '%02d:%02d' "$H" "$M") local);"
echo "o engine aguarda o instante exato."
echo "IMPORTANTE: a máquina precisa estar ligada e sem suspender ao meio-dia."
