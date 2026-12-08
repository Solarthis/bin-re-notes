#!/bin/zsh
# quit-wine.sh — robust Wine quit helper for the SteamMac launchers (2026-11-20).
#
# Why this exists: the old `wineserver -k` quit paths were unreliable.
#  - A bare `wineserver -k` aborts with "Library not loaded: @rpath/libinotify.0.dylib"
#    (exit 134, silent no-op) unless the engine's DYLD_FALLBACK_* env is set.
#  - msfs-mac.sh skipped `wineserver -k` whenever Steam ran — but Steam lives in a
#    DIFFERENT prefix, so the whole MSFS prefix (wineserver + winedevice.exe) lingered.
#  - Modal boxes (the R6025 "Wine/Visual C++ Runtime Library" error) block graceful
#    exits (window close, steam -shutdown) — they must be dismissed before killing.
#
# usage: quit-wine.sh ENGINE_DIR PREFIX APP_REGEX [OTHER_REGEX [WINQUIT_TITLE]]
#   ENGINE_DIR    engine root (its bin/wineserver is killed at teardown)
#   PREFIX        WINEPREFIX this quit is for
#   APP_REGEX     egrep pattern matching THIS app's processes (use [.] to avoid
#                 matching our own command line)
#   OTHER_REGEX   optional: processes of OTHER apps sharing this prefix. If they
#                 run, we kill only the app processes and leave the wineserver up.
#   WINQUIT_TITLE optional: substring of the app's main window; used to send a
#                 clean WM_CLOSE (same as the window close button) first.
# Env: caller must have exported WINEPREFIX/DYLD_* as for a normal launch
#      (scripts do; the helper also adds ENGINE_DIR/lib64 to DYLD_FALLBACK_LIBRARY_PATH).
# Exit 0 = verified clean, 1 = something survived (reported).

emulate -L zsh
E="${1:a}"
P="${2:a}"
APPRE="$3"
OTHERRE="$4"
WINTITLE="$5"
R="${quit_R:-$HOME/Games/SteamMac}"
WINE="$E/bin/wine"
WS="$E/bin/wineserver"

# Make sure the wineserver binary can start (libinotify etc.) even if the
# caller's env was partial.
case ":${DYLD_FALLBACK_LIBRARY_PATH:-}:" in
  *":$E/lib64:"*) ;;
  *) export DYLD_FALLBACK_LIBRARY_PATH="${DYLD_FALLBACK_LIBRARY_PATH:+$DYLD_FALLBACK_LIBRARY_PATH:}$E/lib64" ;;
esac
case ":${DYLD_FALLBACK_FRAMEWORK_PATH:-}:" in
  *":$R/d3dmetal/external:"*) ;;
  *) export DYLD_FALLBACK_FRAMEWORK_PATH="${DYLD_FALLBACK_FRAMEWORK_PATH:+$DYLD_FALLBACK_FRAMEWORK_PATH:}$R/d3dmetal/external" ;;
esac
export WINEPREFIX="$P" WINEDEBUG="${WINEDEBUG:--all}"

# ---- helpers ---------------------------------------------------------------
pids_for() {  # pids_for <grep-args...> — pids whose full command line matches
  ps -Ao pid=,command= 2>/dev/null | grep "$@" | grep -vE 'quit-wine\.sh|/grep |grep -E' | awk '{print $1}'
}
pids_for_fixed() {  # fixed-string match (engine paths contain no metachars)
  ps -Ao pid=,command= 2>/dev/null | grep -F "$1" | grep -vE 'quit-wine\.sh|/grep |grep -F' | awk '{print $1}'
}
in_prefix() {  # does this pid hold files open inside $P? (catches winedevice etc.)
  lsof -p "$1" 2>/dev/null | grep -qF "$P"
}
wait_gone() {  # wait_gone <pids...> <seconds>
  local pids="$1" secs="$2" i=0
  for ((i = 0; i < secs; i++)); do
    local alive=0 p=""
    for p in ${(f)pids}; do kill -0 "$p" 2>/dev/null && alive=1; done
    (( alive )) || return 0
    sleep 1
  done
  return 1
}
dismiss_dialogs() {  # run winquit.exe dismiss inside the prefix, with watchdog
  [[ -f "$R/tools/winquit.exe" ]] || return 0
  ( "$WINE" "$R/tools/winquit.exe" dismiss >/dev/null 2>&1 & C=$!; (
      sleep 8; kill -9 $C 2>/dev/null ) & W=$!; wait $C 2>/dev/null; kill $W 2>/dev/null ) &
  local D=$!
  sleep 4
  kill -9 $D 2>/dev/null
  wait $D 2>/dev/null
  pkill -9 -f 'winquit[.]exe' 2>/dev/null   # never leave our own helper behind
  return 0
}

# ---- 1. census -------------------------------------------------------------
APP_PIDS="$(pids_for -E "$APPRE")"
OTH_PIDS=""
[[ -n "$OTHERRE" ]] && OTH_PIDS="$(pids_for -E "$OTHERRE")"
WS_PIDS="$(pids_for_fixed "$E/bin/wineserver")"
SVC_PIDS=""
for p in $(pids_for -E 'winedevice[.]exe|services[.]exe|rpcss[.]exe|plugplay[.]exe|svchost[.]exe|explorer[.]exe'); do
  in_prefix "$p" && SVC_PIDS="$SVC_PIDS $p"
done

if [[ -z "$APP_PIDS" && -z "$WS_PIDS" && -z "$SVC_PIDS" ]]; then
  echo "quit: nothing running for this prefix — clean."
  exit 0
fi
echo "quit: app pids: ${APP_PIDS:-none} | wineserver: ${WS_PIDS:-none} | prefix services: ${SVC_PIDS:-none} | other-prefix users: ${OTH_PIDS:-none}"

# ---- 2. dismiss any modal error box (R6025 etc.) ---------------------------
if [[ -n "$APP_PIDS" ]]; then
  dismiss_dialogs
  APP_PIDS="$(pids_for -E "$APPRE")"   # dismiss may have let a clean exit finish
  [[ -z "$APP_PIDS" && -z "$(pids_for_fixed "$E/bin/wineserver")" ]] && { echo "quit: clean after dialog dismissal."; exit 0; }
fi

# ---- 3. graceful phase ------------------------------------------------------
if [[ -n "$APP_PIDS" ]]; then
  if [[ -z "$OTH_PIDS" ]]; then
    # We own the whole prefix: wineserver -k terminates every client cleanly.
    ( "$WS" -k >/dev/null 2>&1 & K=$!; ( sleep 15; kill -9 $K 2>/dev/null ) & W=$!;
      wait $K 2>/dev/null; RC=$?; kill $W 2>/dev/null; exit $RC ) &
    KW=$!
    sleep 2; kill -0 $KW 2>/dev/null || true   # let it spin up
    wait_gone "$APP_PIDS" 12 || true
    kill -9 $KW 2>/dev/null; wait $KW 2>/dev/null
  elif [[ -n "$WINTITLE" && -f "$R/tools/winquit.exe" ]]; then
    # Shared prefix: don't nuke everyone — close only our window (close-button path).
    ( "$WINE" "$R/tools/winquit.exe" close "$WINTITLE" >/dev/null 2>&1 & C=$!;
      ( sleep 8; kill -9 $C 2>/dev/null ) & W=$!; wait $C 2>/dev/null; kill $W 2>/dev/null ) &
    CW=$!
    sleep 3; wait_gone "$APP_PIDS" 10 || true
    kill -9 $CW 2>/dev/null; wait $CW 2>/dev/null
    pkill -9 -f 'winquit[.]exe' 2>/dev/null
  fi
  APP_PIDS="$(pids_for -E "$APPRE")"
fi

# ---- 4. SIGTERM, then SIGKILL escalation ------------------------------------
if [[ -n "$APP_PIDS" ]]; then
  for p in ${(f)APP_PIDS}; do kill -TERM "$p" 2>/dev/null; done
  wait_gone "$APP_PIDS" 5 || true
fi
APP_PIDS="$(pids_for -E "$APPRE")"
if [[ -n "$APP_PIDS" ]]; then
  for p in ${(f)APP_PIDS}; do kill -9 "$p" 2>/dev/null; done
  wait_gone "$APP_PIDS" 8 || true
fi

# ---- 5. prefix teardown (only if no other app shares this prefix) -----------
LEFT_OTHER="$(pids_for -E "${OTHERRE:-__nomatch__}")"
if [[ -z "$LEFT_OTHER" ]]; then
  WS_PIDS="$(pids_for_fixed "$E/bin/wineserver")"
  if [[ -n "$WS_PIDS" ]]; then
    for p in ${(f)WS_PIDS}; do kill -9 "$p" 2>/dev/null; done   # clients self-abort on server death
    wait_gone "$WS_PIDS" 5 || true
    for p in ${(f)WS_PIDS}; do kill -9 "$p" 2>/dev/null; done
  fi
  # Sweep leftover services of THIS prefix (winedevice, services, rpcss, ...).
  for p in $(pids_for -E 'winedevice[.]exe|services[.]exe|rpcss[.]exe|plugplay[.]exe|svchost[.]exe|explorer[.]exe'); do
    if in_prefix "$p"; then kill -9 "$p" 2>/dev/null; fi
  done
  sleep 2
fi

# ---- 6. verify & report -----------------------------------------------------
BAD="$(pids_for -E "$APPRE")"
WS_LEFT="$(pids_for_fixed "$E/bin/wineserver")"
SVC_LEFT=""
for p in $(pids_for -E 'winedevice[.]exe|services[.]exe|rpcss[.]exe|plugplay[.]exe|svchost[.]exe|explorer[.]exe'); do
  in_prefix "$p" && SVC_LEFT="$SVC_LEFT $p"
done
# A living wineserver is CORRECT when another app still shares this prefix.
[[ -n "$LEFT_OTHER" ]] && WS_LEFT="" && SVC_LEFT=""
if [[ -z "$BAD" && -z "$WS_LEFT" && -z "$SVC_LEFT" ]]; then
  echo "quit: verified clean — no lingering processes."
  exit 0
fi
echo "quit: WARNING, still lingering after escalation:"
[[ -n "$BAD" ]]     && echo "  app:          $BAD"
[[ -n "$WS_LEFT" ]] && echo "  wineserver:   $WS_LEFT"
[[ -n "$SVC_LEFT" ]] && echo "  services:     $SVC_LEFT"
exit 1
