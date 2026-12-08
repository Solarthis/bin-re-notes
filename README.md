# Binary and runtime notes — Windows games on Apple Silicon

Working notes from getting Windows games to run natively on an M5 Mac: a Wine engine, Apple's D3DMetal translation layer, Rosetta's x86 path, and the small shims and configs each title needs. Published because the numbers and the dead ends are more useful than the launch flags alone.

Not a porting tutorial. It is the notebook: what was measured, what was tried and rejected, and where the hard limits are.

## Titles

| Title | Engine | State | Notes |
|---|---|---|---|
| Demon Slayer: Hinokami Chronicles 2 (UE5) | Unreal 5 | 60 FPS locked, vsync, borderless | [`notes/01-controller-shim.md`](notes/01-controller-shim.md), [`notes/03-frame-time.md`](notes/03-frame-time.md) |
| Microsoft Flight Simulator 2020 | Asobo | Runs; Rosetta exception-path work | [`notes/02-rosetta-and-avx.md`](notes/02-rosetta-and-avx.md) |

Both run in a shared Wine prefix under `~/Games/SteamMac` with Apple D3DMetal. Neither has a native macOS build.

## What is actually interesting here

- **A controller proxy that adds an input macro.** An `xinput1_3.dll` shim, loaded by DLL override, that reorders player slots and synthesises a frame-timed parry input. It reads a config file, logs what it does, and gets out of the way otherwise. [`notes/01-controller-shim.md`](notes/01-controller-shim.md)
- **Rosetta's exception path.** x86 games need `ROSETTA_ADVERTISE_AVX=1` to see AVX/AVX2, and MSFS's antialiasing and physics paths lean on hardware breakpoints that Rosetta emulates badly. A injected dylib raises the exception-delivery thread's priority. [`notes/02-rosetta-and-avx.md`](notes/02-rosetta-and-avx.md)
- **Frame time as the measurement, not FPS.** The only honest way to tune D3DMetal: per-frame GPU times from the Metal HUD, at a fixed resolution, on battery, one variable at a time. Retina at 3600×2338 with TSR measured 26 FPS / 38 ms GPU and was rejected. [`notes/03-frame-time.md`](notes/03-frame-time.md)
- **A prefix you can share with Steam.** Quitting cleanly matters when a shop client lives in the same prefix: kill the game and dismiss its error box, leave the wineserver up. [`notes/04-prefix-hygiene.md`](notes/04-prefix-hygiene.md)

## What is not here

No game files, no shop emulator builds, no D3DMetal or Wine binaries. Only the launchers, the configs and the notes. `launchers/` holds the two launch scripts as run, with their paths intact.

## The gap worth naming

The shim was cross-compiled with MinGW GCC 16.2 and the source was not kept in the folder; it is decompilable and small, but the next iteration should keep the `.c`. Same for the two config files that the launchers rewrite — they are seeded from the scripts rather than versioned here, so the repo describes the settings instead of shipping a state snapshot that goes stale.

Licence: MIT for the scripts and configs, CC BY 4.0 for the notes.
