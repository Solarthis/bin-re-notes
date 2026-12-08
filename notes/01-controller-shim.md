# 01 — Controller proxy: `xinput1_3.dll`

Demon Slayer's combat has a parry window measured in a handful of frames. Guarding and then snapping the left stick to a direction inside that window is a two-thumb operation; on a controller with back paddles it should be one button.

## What the shim is

A small `xinput1_3.dll` dropped next to the game executable, built with MinGW GCC 16.2 as a proxy. The game is pointed at it with a DLL override rather than a replacement file:

```
WINEDLLOVERRIDES="xinput1_3=n,b"
```

`n,b` means "try native, fall back to builtin". The shim loads the real `xinput1_4.dll` at start and forwards to it — the log records the resolved `GetState`/`SetState` addresses at load, so a missing or mismatched backend is visible immediately instead of presenting as dead input:

```
loaded backend xinput1_4.dll (GetState=00006FFFFC2820E0 SetState=00006FFFFC282340)
```

## What it does

Three things, all optional and all config-driven (`parry_config.ini`):

1. **Slot preference.** With `prefer_dualsense_p1=1` the DualSense is reported as player 1 and the GameSir as player 2 when both are present. Wine's enumeration order is otherwise whatever the kernel hands it. It works by rewriting the XInput user index between the game and the backend, and the log prints the mapping plus a presence mask on every change.
2. **Live swap hotkey.** LB+RB+Back swaps the two players during play with a rumble confirmation — useful when the pad in hand is not the one the game thinks it is.
3. **The parry macro.** On the target controller, a stick tilt with the modifier button held fires a synthesised sequence: simultaneous RB plus a left-stick snap, held `parry_hold_ms` (110 ms default, roughly 6–7 frames at 60), then released. If the player is already holding guard or already tilting the stick, a `neutral_reset_ms` (25 ms) clean neutral is inserted first, otherwise the snap is swallowed by the hold that is already in progress.

Parry fires only on a transition into `ACTIVE`, never while the stick is merely held at an angle, so it cannot retrigger in the middle of a guard.

## Why the log matters

Timing bugs here are invisible without a record. Each firing logs the phase transition, the raw tilt, and the prior guard/move state:

```
PARRY fired on real[0]: start_phase=NEUTRAL->ACTIVE tilt=(13801,-29718) was_guard=0 was_move=1
```

That line is how the "was already guarding" case was found and the neutral-reset inserted. It is also how a mis-set deadzone shows up as a run of identical tilts.

## Limits

- The macro is a fixed-duration input, not a read of the game's state. It cannot know whether the parry landed; it only guarantees the input arrives inside the window.
- It is tuned for one title. The button mask, hold and neutral values live in the config; the XInput plumbing is title-agnostic but the timing is not.
- The source was not kept (see the README's gap note). The strings in the binary are intact and the behaviour is fully described by the config, so a rebuild is a small afternoon, not an unknown.
