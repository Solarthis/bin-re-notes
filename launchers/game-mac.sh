#!/bin/zsh
# Launches Demon Slayer: The Hinokami Chronicles 2 (Goldberg-steam copy) on macOS
# via the Sikarugir Wine 10 engine + Apple D3DMetal from the SteamMac prefix.
#   game-mac.sh        launch the game
#   game-mac.sh eco    launch in ECO mode (low power/heat; see ECO block below)
#   game-mac.sh quit   force-stop the game and Wine
R="$HOME/Games/SteamMac"
E="$R/engine"
D3D="$R/d3dmetal"
GAME="$HOME/Games/Demon Slayer The Hinokami Chronicles 2"
EXE="Z:${GAME}/APK2/Binaries/Win64/APK2-Win64-Shipping.exe"
LOG="$R/game.log"

export WINEPREFIX="$R/prefix"
export WINEDEBUG="${WINEDEBUG:--all}"
export WINEMSYNC=1 WINEESYNC=1
export ROSETTA_ADVERTISE_AVX=1                 # UE5 needs AVX/AVX2 under Rosetta
export WINEDLLPATH_D3DMETAL="$D3D/wine"
export CX_APPLEGPTK_LIBD3DSHARED_PATH="$D3D/external/libd3dshared.dylib"
export D3DMETAL_FRAMEWORK_PATH="$D3D/external/D3DMetal.framework/D3DMetal"
export DYLD_FALLBACK_LIBRARY_PATH="$D3D/external:$R/Frameworks:/usr/lib"
export DYLD_FALLBACK_FRAMEWORK_PATH="$D3D/external:$R/Frameworks"
export GST_PLUGIN_PATH="$R/Frameworks/GStreamer.framework/Libraries/gstreamer-1.0"
export SDL_JOYSTICK_MFI=1
export WINEDLLOVERRIDES="${WINEDLLOVERRIDES:+$WINEDLLOVERRIDES;}xinput1_3=n,b"
export MTL_HUD_ENABLED="${MTL_HUD_ENABLED:-0}"
ulimit -n 65536 2>/dev/null

case "$1" in
  quit)
    # Robust quit (2026-11-20): shared prefix with Steam — only kill the game and
    # dismiss any modal error box; leave Steam's wineserver alone. See quit-wine.sh.
    exec "$R/quit-wine.sh" "$E" "$WINEPREFIX" 'APK2-Win64-Shipping[.]exe' 'steam[.]exe|steamwebhelper|steamservice' 'Hinokami' ;;
esac

# Leading launch flags: eco.
ECO=0
LAUNCH_PREFIX=()
[ "$1" = eco ] && { ECO=1; shift; }

# -----------------------------------------------------------------------------
# ECO mode (added 2026-11-20, energy-efficiency lane). Overridable:
#   ECO_FPS (default 30)  ECO_NCPU (default 6)  ECO_QOS (default utility)
#   ECO_RESQ (default 70) = UE5 sg.ResolutionQuality (internal render scale %)
# Unlike MSFS, Demon Slayer is UE5 and has a REAL, reliable frame cap + render
# scale in its config, so eco pre-seeds them (only while the game is closed):
#   GameUserSettings.ini  FrameRateLimit  (was 0.000000 = UNCAPPED -> big drain)
#                         sg.ResolutionQuality (was 100 -> ECO_RESQ)
# Plus the same env levers as MSFS: QoS clamp to E-cores, WINENCPU, WINEDEBUG=-all.
# -----------------------------------------------------------------------------
if [ "$ECO" = 1 ]; then
  export WINEDEBUG=-all
  export MTL_HUD_ENABLED=0
  export WINENCPU="${ECO_NCPU:-6}"
  export D3DM_MAX_FPS="${ECO_FPS:-30}"             # D3DMetal knob (best-effort; UE5 cap below is the real one)
  _qos="${ECO_QOS:-utility}"
  if [ "$_qos" != default ] && command -v taskpolicy >/dev/null 2>&1; then
    LAUNCH_PREFIX=(taskpolicy -c "$_qos")
  fi
  # Pre-seed the UE5 frame cap + render scale, but ONLY if the game isn't running
  # (UE5 rewrites this file on exit and would clobber a live edit).
  CFG="$WINEPREFIX/drive_c/users/michaelthom/AppData/Local/APK2/Saved/Config/Windows/GameUserSettings.ini"
  if pgrep -f 'APK2-Win64-Shipping\.exe' >/dev/null; then
    echo "[eco] game is running; skipping config seed (quit first to re-seed)" >&2
  elif [ -f "$CFG" ]; then
    cp -p "$CFG" "$CFG.bak-eco-last"
    /usr/bin/sed -i '' \
      -e "s/^FrameRateLimit=.*/FrameRateLimit=${ECO_FPS:-30}.000000/" \
      -e "s/^sg\.ResolutionQuality=.*/sg.ResolutionQuality=${ECO_RESQ:-70}/" \
      "$CFG"
    echo "[eco] seeded UE5: FrameRateLimit=${ECO_FPS:-30} sg.ResolutionQuality=${ECO_RESQ:-70} (backup: $CFG.bak-eco-last)" >&2
  fi
  echo "[eco] WINENCPU=$WINENCPU QoS=${_qos}" >&2
fi

cd "$GAME" || { echo "game folder not found"; exit 1 }
exec "${LAUNCH_PREFIX[@]}" "$E/bin/wine" "$EXE" "$@" >"$LOG" 2>&1
