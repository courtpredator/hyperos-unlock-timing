#!/usr/bin/env bash
# notify <urgency> <title> <body>
# Funciona também a partir do cron: injeta DISPLAY e o bus D-Bus da sessão do usuário.
notify(){
  local urg="$1" title="$2" body="$3"
  command -v notify-send >/dev/null 2>&1 || return 0
  DISPLAY="${DISPLAY:-:0}" \
  DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$(id -u)/bus}" \
    notify-send -u "$urg" "$title" "$body" 2>/dev/null || true
}
