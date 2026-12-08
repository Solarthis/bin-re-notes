#!/bin/zsh
# Launches Microsoft Flight Simulator 2020 (HOODLUM Steam-emu copy) on macOS
# via the Sikarugir Wine 10 engine + Apple D3DMetal from the SteamMac prefix.
#   msfs-mac.sh          launch the sim
#   msfs-mac.sh eco      launch in ECO mode (low power/heat; see ECO block below)
#   msfs-mac.sh hud      launch with Apple's Metal FPS overlay (combinable: eco hud)
#   msfs-mac.sh quit     stop the sim (and Wine, if nothing else is running in the prefix)
#   msfs-mac.sh wine ... run any wine command with this environment (winecfg, regedit...)
R="$HOME/Games/SteamMac"
# Engine: a personal copy of CrossOver 26.3.0.39832's Wine 11.0 (build tag cxoffice-26.3.0rc2)
# with MacGameFix's Rosetta ntdll.so (real Dr0-Dr3 breakpoint emulation + Rosetta CPUID table).
# The older Sikarugir engines are still on disk (engine-10.0_8-bak, engine) for reference.
E="$R/engine-cx263"
WINE="$E/bin/wineloader"
D3D="$R/d3dmetal"
GAME="$HOME/Downloads/Microsoft Flight Simulator 2020"
EXE="C:/Users/michaelthom/Downloads/Microsoft Flight Simulator 2020/FlightSimulator.exe"
LOG="$R/msfs.log"

# Dedicated prefix so engine/prefix upgrades never disturb other games (Demon Slayer).
# Override with MSFS_PREFIX=... to use another prefix.
export WINEPREFIX="${MSFS_PREFIX:-$R/prefix-msfs}"
export WINEDEBUG="${WINEDEBUG:--all}"
export CX_ROOT="$E" CX_GRAPHICS_BACKEND=d3dmetal
export WINEMSYNC=1 WINEESYNC=1
export ROSETTA_ADVERTISE_AVX=1                 # MSFS needs AVX under Rosetta
export WINEDLLPATH_D3DMETAL="$D3D/wine"        # DirectX 11 -> Metal (D3DMetal)
export CX_APPLEGPTK_LIBD3DSHARED_PATH="$D3D/external/libd3dshared.dylib"
export D3DMETAL_FRAMEWORK_PATH="$D3D/external/D3DMetal.framework/D3DMetal"
if [ -n "$MSFS_CX_D3DM" ]; then                 # use CrossOver's own bundled D3DMetal instead
  unset WINEDLLPATH_D3DMETAL CX_APPLEGPTK_LIBD3DSHARED_PATH D3DMETAL_FRAMEWORK_PATH
fi
export DYLD_FALLBACK_LIBRARY_PATH="$E/lib64:$D3D/external:$R/Frameworks:/usr/lib"
export DYLD_FALLBACK_FRAMEWORK_PATH="$D3D/external:$R/Frameworks"
# Rosetta exception-delivery priority boost (MacGameFix plugin, deployed by the 2026-11-19
# perf lane): raises com.apple.rosetta.exceptionserver to QoS tier 0 + precedence 5, cutting
# the per-trap latency of every SIGSEGV/SIGTRAP/#UD from 42-88 us under load toward the
# ~19-30 us floor. Disables itself in non-translated child processes. Set MSFS_TRAP_BOOST=0
# for an unboosted launch (A/B), MGF_RBOOST=log for census-only telemetry.
# NOTE (thermal audit 2026-11-19): currently INERT on engine-cx263. bin/wineloader and
# lib/wine/x86_64-unix/wine are hardened-runtime binaries without the
# com.apple.security.cs.allow-dyld-environment-variables entitlement, so dyld drops every DYLD_*
# variable (this insert and the DYLD_FALLBACK_* paths above) before Wine starts; the dylib is never
# mapped into the sim (verified with lsof on live instances). Measured on this M5 the boost also
# gains nothing while cores are free (~23-25 us/trap with or without it). Evidence and the
# lab-tested re-sign recipe: ~/Projects/msfs-wine-build/thermal-audit.md
if [ "${MSFS_TRAP_BOOST:-1}" != 0 ] && [ -f "$R/fixes/notproton-rosetta-trap-boost.dylib" ]; then
  export DYLD_INSERT_LIBRARIES="$R/fixes/notproton-rosetta-trap-boost.dylib${DYLD_INSERT_LIBRARIES:+:$DYLD_INSERT_LIBRARIES}"
fi
export GST_PLUGIN_PATH="$R/Frameworks/GStreamer.framework/Libraries/gstreamer-1.0"
export SDL_JOYSTICK_MFI=1
export MTL_HUD_ENABLED=0
ulimit -n 65536 2>/dev/null

# Subcommands that take over entirely.
case "$1" in
  quit)
    # Robust quit (2026-11-20): see quit-wine.sh. Prefix is dedicated to MSFS, so
    # always tear the whole prefix down — even while Steam runs in ITS OWN prefix
    # (the old code skipped `wineserver -k` whenever Steam was up, leaving this
    # prefix's wineserver + winedevice.exe lingering forever).
    exec "$R/quit-wine.sh" "$E" "$WINEPREFIX" 'FlightSimulator[.]exe' '' 'Flight Simulator' ;;
  wine)
    shift; exec "$WINE" "$@" ;;
esac

# Leading launch flags (any order): eco, hud.
ECO=0
LAUNCH_PREFIX=()
while [ $# -gt 0 ]; do
  case "$1" in
    hud) export MTL_HUD_ENABLED=1; shift ;;
    eco) ECO=1; shift ;;
    *)   break ;;
  esac
done

# -----------------------------------------------------------------------------
# ECO mode (added 2026-11-20, energy-efficiency lane). Cuts power/heat on battery
# at a measured fps cost. Every value overridable so you can A/B:
#   ECO_FPS (default 30)  ECO_NCPU (default 6)  ECO_QOS (default utility)
# Levers, strongest first:
#   * QoS clamp (taskpolicy -c utility): schedules the whole Wine tree on the M5's
#     efficiency cores at lower clocks. This is the single biggest battery win and
#     also the biggest fps hit in flight -- best for menu/idle/AFK. ECO_QOS=default
#     to disable, or =background for an even harder clamp.
#   * WINENCPU: caps the logical CPU count the sim sees (engine ntdll honours it,
#     verified in this build). Trims worker/render-thread spread; the saturated
#     MAIN thread is unaffected, so this helps heat more than it hurts fps.
#   * D3DM_MAX_FPS: frame cap read by D3DMetal.framework. NOTE: the symbol lives in
#     $D3D/external/D3DMetal.framework/D3DMetal (which D3DMETAL_FRAMEWORK_PATH already
#     points at), but the Present loop is in libd3dshared.dylib and does not call it
#     in this D3DMetal drop -- so this is set hopefully, not reliably. The dependable
#     frame cap is IN-SIM: Options > Graphics > "V-Sync" = On (caps to the display)
#     or set a Target FPS. Do that once; it persists in the prefix.
#   * Render scale: MSFS has no pre-seeded UserCfg here (prefix-msfs absent), so set
#     it IN-SIM: Options > Graphics > Render Scaling = 70. Biggest GPU-side saving.
#   * WINEDEBUG=-all, MTL_HUD off, trap-boost insert skipped (it is inert here).
# -----------------------------------------------------------------------------
if [ "$ECO" = 1 ]; then
  export WINEDEBUG=-all
  export MTL_HUD_ENABLED="${MTL_HUD_ENABLED:-0}"   # stays off unless 'hud' also passed
  export MSFS_TRAP_BOOST=0                          # dyld insert is inert on cx263; don't bother
  unset DYLD_INSERT_LIBRARIES
  export WINENCPU="${ECO_NCPU:-6}"
  export D3DM_MAX_FPS="${ECO_FPS:-30}"
  _qos="${ECO_QOS:-utility}"
  if [ "$_qos" != default ] && command -v taskpolicy >/dev/null 2>&1; then
    LAUNCH_PREFIX=(taskpolicy -c "$_qos")
  fi
  echo "[eco] WINENCPU=$WINENCPU D3DM_MAX_FPS=$D3DM_MAX_FPS QoS=${_qos} (set in-sim: Render Scaling 70, V-Sync On)" >&2
fi

# Single-instance guard (added 2026-11-19): a second copy started while one is running wipes
# msfs.log and crashes at startup (null read @ 0x14198B5A6). The patterns match the sim process
# itself (Wine shows "C:/...FlightSimulator.exe", Highball shows the unix path), not shells that
# merely mention the exe name. Set MSFS_ALLOW_SECOND=1 to bypass.
if [ -z "$MSFS_ALLOW_SECOND" ] && pgrep -f '^[A-Za-z]:[/\\].*FlightSimulator\.exe|^/[^|;&]*FlightSimulator\.exe( -|$)' >/dev/null; then
  msg="Flight Simulator is already running - not starting a second copy. Quit it first (msfs-mac.sh quit)."
  echo "$msg" >&2
  osascript -e "display notification \"$msg\" with title \"Flight Simulator 2020\"" >/dev/null 2>&1
  exit 1
fi

cd "$GAME" || { echo "game folder not found"; exit 1 }
exec "${LAUNCH_PREFIX[@]}" "$WINE" "$EXE" -FastLaunch "$@" >"$LOG" 2>&1   # -FastLaunch skips intro videos
