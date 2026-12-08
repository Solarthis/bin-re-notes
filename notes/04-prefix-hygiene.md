# 04 — Prefix hygiene and a quit that actually quits

The interesting bugs on this machine were not in the games. They were in the shutdown path.

## Three ways the old quit failed

1. **A bare `wineserver -k` aborted silently.** It exits 134 with `Library not loaded: @rpath/libinotify.0.dylib` unless the engine's `DYLD_FALLBACK_LIBRARY_PATH` is set. A quit that prints nothing and exits non-zero is worse than no quit: the game is still running and the caller believes otherwise.
2. **A shared prefix was torn down while something else lived in it** — or worse, was left up. The old check skipped `wineserver -k` whenever Steam was running, but Steam lives in a *different* prefix, so the game's own prefix (wineserver and `winedevice.exe`) lingered for hours.
3. **A modal error box blocked every graceful exit.** The `R6025` "Visual C++ Runtime Library" dialog sits in front of the window, so a window close and `steam -shutdown` both do nothing until it is dismissed.

## The helper

`quit-wine.sh` takes the engine directory, the prefix, a regex for *this* app's processes, an optional regex for other apps sharing the prefix, and optionally a window-title substring. In order:

1. ensures the engine's `lib64` is on the fallback path so `wineserver` can start at all;
2. sends a clean `WM_CLOSE` to the app's main window if a title was given — same as clicking the close button;
3. dismisses the modal box if it is up;
4. kills only the app's own processes when other apps share the prefix, and leaves the wineserver standing in that case;
5. otherwise tears the whole prefix down;

with an exit code that reports what survived. Regexes use `[.]` so they cannot match the helper's own command line.

## Why it is in this repo

Because it is the same discipline as the rest of the notes: state what you changed, order the steps so the safe one runs first, and verify at the end rather than trusting the exit of a tool that fails silently. A launcher that cannot be trusted to stop is a launcher you stop using.

## Also in the launchers, and why

- Nothing is written to the game folder at launch except the two config seeds, and those are backed up first.
- Both launchers set `ulimit -n 65536`, because D3DMetal opens a lot of handles and the default limit shows up as an unrelated crash.
- MSFS keeps a dedicated prefix (`prefix-msfs`) so an engine or prefix change for one title cannot disturb the other.

## The general rule

One prefix per title unless you have measured that sharing is safe, one quit path that verifies, and never let a modal dialog own the shutdown sequence.
