#!/usr/bin/env bash
# Checagem read-only da conta (NÃO envia solicitação). Roda pelo cron antes do
# meio-dia para avisar a tempo se o cookie expirou ou se a conta já foi aprovada.
source "$(dirname "$0")/common.sh"
source "$PROJ/scripts/notify.sh"
CHK="$PROJ/logs/check.log"
STATUS="$PROJ/STATUS.txt"

OUT="$("$PY" "$ENGINE" --check --cookie "$COOKIE" 2>&1 || true)"
LINE="$(printf '%s\n' "$OUT" | grep -E '^\[Status\]' | tail -1)"
echo "[$(date '+%F %T %Z')] ${LINE:-$(printf '%s' "$OUT" | tail -1)}" >> "$CHK"

if printf '%s\n' "$OUT" | grep -qE 'Cookie expired|need login|Cookie file not found|is empty'; then
  echo "STATUS: COOKIE EXPIRADO ($(date '+%F %T')). Troque antes do meio-dia: c.mi.com/global -> new_bbs_serviceToken -> cookie.txt" > "$STATUS"
  notify critical "POCO X7 Pro: cookie expirado" "Troque o cookie antes das 12:00 (c.mi.com/global)."
elif printf '%s\n' "$OUT" | grep -qE '^\[Status\] APPROVED'; then
  echo "STATUS: APROVADO (detectado na checagem de $(date '+%F %T')). Próximo passo: Mi Unlock status no celular." > "$STATUS"
  notify critical "POCO X7 Pro: APROVADO" "Conta com permissao de desbloqueio. Veja STATUS.txt."
elif printf '%s\n' "$OUT" | grep -qE 'Account Error|too_new|less than 30 days'; then
  notify normal "POCO X7 Pro: conta com restrição" "$LINE"
fi
