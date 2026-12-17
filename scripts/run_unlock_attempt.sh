#!/usr/bin/env bash
# REAL attempt: waits for the next 00:00 Beijing quota reset
# and sends the official "Apply for unlocking" request, timed to the ms.
# This only requests PERMISSION on your account. It does NOT unlock the device,
# does NOT wipe anything, and is NOT irreversible.
# Designed to be launched by cron a few minutes before noon local time.
source "$(dirname "$0")/common.sh"

if [[ ! -s "$COOKIE" ]]; then
  echo "[ERRO] cookie.txt vazio ou inexistente: $COOKIE" >&2
  echo "       Cole o new_bbs_serviceToken da sua conta Xiaomi (veja scripts/README)." >&2
  exit 2
fi

echo "===== $(date '+%F %T %Z') : iniciando tentativa ====="  >> "$LOG"

# Offset de chegada (ms após 00:00 Pequim). Editável em scripts/offsets.conf
# sem precisar mexer no cron. Se o arquivo não existir, usa o padrão do engine.
OFFSETS_FILE="$(dirname "$0")/offsets.conf"
OFFSET_ARG=()
if [[ -s "$OFFSETS_FILE" ]]; then
  OFF="$(grep -vE '^\s*#' "$OFFSETS_FILE" | tr -d '[:space:]' | head -1)"
  [[ -n "$OFF" ]] && OFFSET_ARG=("--offset=$OFF")   # "=": offsets podem ser negativos
fi

# --no-margin: a mira é decidida pelo calibrador (sonda a fronteira do reset).
"$PY" "$ENGINE" --yes --no-margin --cookie "$COOKIE" --log "$LOG" "${OFFSET_ARG[@]}" || true

# Calibração automática + tratamento de aprovação/erro (não interativo).
bash "$(dirname "$0")/analyze_and_calibrate.sh" || true
