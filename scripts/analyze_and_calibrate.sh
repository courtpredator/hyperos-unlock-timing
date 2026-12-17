#!/usr/bin/env bash
# Lê o resultado da ÚLTIMA tentativa em attempts.log, calibra o offset
# automaticamente e trata estados terminais (aprovado / bloqueado / cookie
# expirado). Roda logo após run_unlock_attempt.sh, pelo cron, sem intervenção.
#
# Decisões:
#   APPROVED            -> grava STATUS, notifica, REMOVE o cron (para de tentar)
#   quota + EARLY       -> sobe a mira (+2 ms) e marca a fronteira (logs/boundary.txt)
#   quota + after reset -> desce a mira (-3 ms enquanto a fronteira é desconhecida; -1 ms depois)
#   calibração fraca (só RTT/2) -> mantém (o resultado não diz nada sobre a mira)
# A base é a mira REAL do dia (linha "[Aim] first=..." do engine), não só o offsets.conf.
# Mira negativa é permitida: serve para achar a fronteira (até hoje nunca chegamos cedo).
#   cookie expirado     -> grava STATUS, notifica (precisa de ação sua)
#   account error/block -> grava STATUS, notifica
# Offset do 1o disparo é mantido em [MIN,MAX]; a lista é regenerada a partir dele.
set -euo pipefail

PROJ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG="$PROJ/logs/attempts.log"
CAL="$PROJ/logs/calibration.log"
OFFSETS_FILE="$PROJ/scripts/offsets.conf"
STATUS="$PROJ/STATUS.txt"
MIN=-40; MAX=60; STEP=3; FINE=1   # chegada REAL no relógio do servidor; negativo = antes de 00:00
BOUND="$PROJ/logs/boundary.txt"   # existe depois do 1o "ARRIVED EARLY": guarda a mira que chegou cedo
TAIL="20 50 90 150"   # deltas (ms) somados ao 1o offset p/ gerar os disparos extras

ts(){ date '+%F %T %Z'; }
logcal(){ echo "[$(ts)] $*" | tee -a "$CAL"; }
source "$PROJ/scripts/notify.sh"

[[ -s "$LOG" ]] || { logcal "sem attempts.log ainda; nada a analisar."; exit 0; }

# Bloco da última tentativa (a partir do último marcador 'iniciando tentativa').
start=$(grep -n 'iniciando tentativa' "$LOG" | tail -1 | cut -d: -f1 || true)
[[ -n "${start:-}" ]] || start=1
BLOCK="$(sed -n "${start},\$p" "$LOG")"

# SINAL: apenas linhas de disparo/status do engine. Exclui o texto de ajuda
# final (que contém literalmente "ARRIVED EARLY"/"after the reset" e causava
# leitura invertida). Essas linhas começam com '['; a ajuda não.
SIG="$(printf '%s\n' "$BLOCK" | grep -E '^\[Shot |^\[Final status\]|^\[Status\]|^\[Aim\]' || true)"

first_offset(){ grep -vE '^\s*#' "$OFFSETS_FILE" | tr -d '[:space:]' | head -1 | cut -d, -f1; }
set_offset(){ # $1 = novo 1o offset
  local f="$1" list="$1"
  for d in $TAIL; do list="$list,$((f+d))"; done
  # reescreve mantendo os comentários do topo e uma única linha ativa
  { grep -E '^\s*#' "$OFFSETS_FILE"; echo "$list"; } > "$OFFSETS_FILE.tmp"
  mv "$OFFSETS_FILE.tmp" "$OFFSETS_FILE"
  logcal "offset do 1o disparo -> ${f} ms (lista: $list)"
}
clamp(){ local v="$1"; (( v<MIN )) && v=$MIN; (( v>MAX )) && v=$MAX; echo "$v"; }

cur="$(first_offset)"; [[ "$cur" =~ ^-?[0-9]+$ ]] || cur=30
AIM="$(printf '%s\n' "$SIG" | grep -E '^\[Aim\]' | tail -1 || true)"
eff="$(printf '%s' "$AIM" | sed -nE 's/.*first=(-?[0-9]+) ms.*/\1/p')"
qual="$(printf '%s' "$AIM" | sed -nE 's/.*quality=([A-Za-z]+).*/\1/p')"
[[ "$eff" =~ ^-?[0-9]+$ ]] || eff="$cur"   # engine antigo / sem linha [Aim]
# Quem foi AVALIADO é o disparo que trouxe a dica cedo/tarde (nem sempre o 1o: em 14/12 foi o 2o, +21 ms).
hint_off="$(printf '%s\n' "$SIG" | grep -E 'ARRIVED EARLY|arrived after the reset' | head -1 | sed -nE 's/^\[Shot [0-9]+ ([+-]?[0-9]+)ms\].*/\1/p' || true)"
hint_off="${hint_off#+}"
if [[ "$hint_off" =~ ^-?[0-9]+$ && "$hint_off" != "$eff" ]]; then
  logcal "aviso: o disparo avaliado foi o de ${hint_off} ms, não o 1o (${eff} ms)."
fi
[[ -n "$qual" ]] || qual="server"

# ---------- estados terminais ----------
# Inclui '[Status] APPROVED:' — a pré-checagem do engine sai sem disparar se a
# conta já estiver aprovada; sem isso o cron ficaria rodando para sempre.
if echo "$SIG" | grep -qE 'APPROVED!|^\[(Final status|Status)\] APPROVED|apply_result=1 '; then
  logcal "RESULTADO: APROVADO 🎉"
  {
    echo "STATUS: APROVADO — permissão de desbloqueio concedida à sua conta Xiaomi."
    echo "Data: $(ts)"
    echo
    echo "PRÓXIMO PASSO (feito por você / sob autorização — NÃO automatizado pois apaga o aparelho):"
    echo "  1. No celular: Opções do desenvolvedor -> Estado do Mi Unlock -> Adicionar conta e dispositivo."
    echo "  2. Avise o assistente para conduzir o desbloqueio efetivo (MiUnlockTool + fastboot)."
    echo "     Costuma haver espera server-side (~72h no HyperOS)."
  } > "$STATUS"
  notify critical "POCO X7 Pro: DESBLOQUEIO APROVADO" "Permissao concedida. Veja STATUS.txt. Proximo passo e manual."
  bash "$PROJ/scripts/setup_cron.sh" remove >>"$CAL" 2>&1 || true
  logcal "cron removido (não há mais o que solicitar)."
  exit 0
fi

if echo "$SIG" | grep -qiE 'Cookie expired|code=100004|need login|Cookie rejected'; then
  logcal "RESULTADO: COOKIE EXPIRADO — precisa de novo new_bbs_serviceToken."
  echo "STATUS: COOKIE EXPIRADO ($(ts)). Gere um novo em c.mi.com/global e cole em cookie.txt." > "$STATUS"
  notify critical "POCO X7 Pro: cookie expirado" "Gere um novo new_bbs_serviceToken e cole em cookie.txt."
  exit 0
fi

if echo "$SIG" | grep -qE 'code=100003|Possibly approved'; then
  logcal "RESULTADO: servidor respondeu 'possivelmente aprovado'. Cron mantido; a pré-checagem de amanhã confirma."
  echo "STATUS: POSSIVELMENTE APROVADO ($(ts)). Confirmação automática na próxima checagem." > "$STATUS"
  notify critical "POCO X7 Pro: possivelmente aprovado" "Rode scripts/check_status.sh para confirmar."
  exit 0
fi

if echo "$SIG" | grep -qiE 'Account Error|apply_result=2 |apply_result=4 |blocked'; then
  logcal "RESULTADO: CONTA BLOQUEADA temporariamente p/ solicitações (ver attempts.log). Mantendo offset."
  echo "STATUS: CONTA BLOQUEADA temporariamente ($(ts)). O cron continua; voltará a tentar quando liberar." > "$STATUS"
  notify normal "POCO X7 Pro: conta bloqueada" "Solicitacoes bloqueadas temporariamente. O cron segue tentando."
  exit 0
fi

# ---------- calibração por cota ----------
# Mira fraca (calibração rejeitada e sem viés salvo): o dia não diz onde está a fronteira.
if [[ "$qual" == "rtt" ]] && echo "$SIG" | grep -qiE 'ARRIVED EARLY|arrived after the reset'; then
  logcal "RESULTADO: cota cheia, mas a mira de hoje foi só RTT/2 (sem calibração). Offset mantido (${cur})."
  echo "STATUS: tentando ($(ts)). Cota cheia; calibração fraca hoje, mira mantida em ${cur} ms." > "$STATUS"
elif echo "$SIG" | grep -qiE 'ARRIVED EARLY'; then
  [[ "$hint_off" =~ ^-?[0-9]+$ ]] && eff="$hint_off"   # cedo com ESTA mira
  new="$(clamp $((eff+2)))"
  echo "early_at=${eff} $(ts)" >> "$BOUND"
  logcal "RESULTADO: cota cheia, chegou ANTES do reset com mira ${eff} ms (fronteira encontrada). Subindo ${eff}->${new}."
  set_offset "$new"
  echo "STATUS: tentando ($(ts)). Chegou cedo com mira ${eff} ms; próxima mira ${new} ms (passo fino de 1 ms daqui em diante)." > "$STATUS"
elif echo "$SIG" | grep -qiE 'arrived after the reset'; then
  if [[ -s "$BOUND" ]]; then step=$FINE; else step=$STEP; fi
  new="$(clamp $((eff-step)))"
  logcal "RESULTADO: cota cheia, chegou DEPOIS do reset com mira real ${eff} ms. Baixando ${eff}->${new} (passo ${step})."
  set_offset "$new"
  echo "STATUS: tentando ($(ts)). Cota cheia com mira real ${eff} ms; próxima mira ${new} ms." > "$STATUS"
elif echo "$SIG" | grep -qiE 'Quota limit reached'; then
  # Data de retry fora do padrão: o engine avisa que isso não diz se foi cedo ou tarde.
  logcal "RESULTADO: cota cheia sem indicação de cedo/tarde. Offset mantido (${cur})."
  echo "STATUS: tentando ($(ts)). Cota cheia (sem dica de timing); offset mantido." > "$STATUS"
elif echo "$SIG" | grep -qiE 'try again in a minute|apply_result=6'; then
  logcal "RESULTADO: 'try again in a minute' — outra requisição foi avaliada 1o. Offset mantido (${cur})."
  echo "STATUS: tentando ($(ts)). Resposta 'try again in a minute'; offset mantido." > "$STATUS"
else
  logcal "RESULTADO: indeterminado. Offset mantido (${cur}). Ver attempts.log."
  echo "STATUS: tentando ($(ts)). Resultado indeterminado; offset mantido." > "$STATUS"
fi
