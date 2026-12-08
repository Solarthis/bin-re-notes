# 02 — Rosetta, AVX, and the exception path

x86-64 Windows games on Apple Silicon run through Rosetta, and Rosetta is not transparent in the two places that matter most to a flight simulator: CPU feature reporting and the exception path.

## Feature reporting

Modern engines branch on CPUID. MSFS and UE5 both take AVX/AVX2 code paths when they believe the CPU has them, and fall back to slower paths or refuse when they believe it does not. Rosetta already translates AVX, so the fix is to make the process advertise it:

```
export ROSETTA_ADVERTISE_AVX=1
```

That single variable was the difference between launching and not. It is set in both launchers, unconditionally.

## The exception path

MSFS's antialiasing and some physics paths rely on hardware breakpoints (Dr0–Dr3) and deliberate faults — `SIGSEGV`/`SIGTRAP`/`#UD` — which Rosetta emulates by trapping out of the translated process and back in. Each trap is a cross-boundary round trip.

Two things were done about it:

1. **A patched ntdll.** The engine in use is a personal CrossOver Wine build carrying MacGameFix's Rosetta `ntdll.so`, which implements real Dr0–Dr3 breakpoint emulation plus the CPUID table, instead of Rosetta's approximations.
2. **An injected boost dylib.** `notproton-rosetta-trap-boost.dylib` raises `com.apple.rosetta.exceptionserver` to QoS tier 0 and precedence 5, which shortens per-trap latency. Under load it moved traps from 42–88 µs toward the ~19–30 µs floor. It disables itself in non-translated child processes.

```
export DYLD_INSERT_LIBRARIES="$R/fixes/notproton-rosetta-trap-boost.dylib"
```

## The part that is worth publishing: it is currently inert

On the CrossOver 26.3 engine the boost does nothing, and the reason is not the dylib.

`bin/wineloader` and `lib/wine/x86_64-unix/wine` are hardened-runtime binaries **without** the `com.apple.security.cs.allow-dyld-environment-variables` entitlement. dyld therefore drops *every* `DYLD_*` variable before Wine starts — the insert and the `DYLD_FALLBACK_*` path variables with it. Verified with `lsof` on a live instance: the dylib is never mapped into the sim.

The measurement that settled it: with six cores free, traps ran ~23–25 µs with or without the boost. There was nothing to win. The insertion is left in place because it costs nothing and starts working again the moment the engine is re-signed with the entitlement — the re-sign recipe was lab-tested and is written down for that day.

Two lessons that generalise:

- **`DYLD_INSERT_LIBRARIES` silently doing nothing is a class of bug**, not an accident. If a process is hardened and not entitled, the environment is discarded with no error. Check with `lsof` before believing a hook is loaded.
- **Measure the thing the hook targets.** The trap-rate number, not the frame time, is what says whether an exception-path change helped.

## A/B switches

`MSFS_TRAP_BOOST=0` launches unboosted, `MGF_RBOOST=log` gives census-only telemetry. Both remain so the claim above can be re-tested rather than taken on trust.
