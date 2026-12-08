# 03 — Frame time, not FPS

FPS is a rate averaged over a second. Frame *time* is what the player feels, and on a translation layer it is also the only number that tells you which change helped: a stutter is a long frame, and a long frame disappears inside an average.

## How it was measured

Apple's Metal HUD, on battery, fixed resolution, one variable per run:

```
open --env MTL_HUD_ENABLED=1 "/Applications/Demon Slayer.app"
```

The reading taken is GPU ms per frame at a locked cap, on the title screen, three runs, before any setting that is then kept. Settings that move the number up (worse) get reverted the same evening.

## The two data points that set the whole configuration

| Attempt | Result | Verdict |
|---|---|---|
| 1800×1169 borderless, FXAA, 60 FPS cap, vsync | 60 FPS, **7.7 ms GPU** | kept |
| Native Retina 3600×2338 + TSR | **26 FPS, 38 ms GPU** | rejected |

Retina nearly doubles each axis; D3DMetal pays for it in the translation and TSR does not recover enough. 1800×1169 matches the screen's point size, so it is sharp without the pixel bill. FXAA at that resolution is cheap and hides the aliasing the resolution does not.

Other things this measurement discipline caught: reticle and text scaling are the only reasons to want Retina at all, and FPS counters that read "60" while GPU time climbed toward 16 ms were already at the edge of missing the cap.

## Capping matters more than it looks

The engine shipped with `FrameRateLimit=0.000000` — uncapped. Uncapped on a translation layer means the GPU is asked for frames it cannot finish in time, which produces both heat and visible judder. Two changes:

- `FrameRateLimit=60` with vsync on, for even 16.67 ms pacing;
- `t.IdleWhenNotForeground=1`, so the renderer stops when the window loses focus instead of baking the lap while you read documentation.

## The eco profile

`game-mac.sh eco` exists for battery and heat, and it is deliberately blunt:

- pre-seeds the engine's own frame cap (30) and internal render scale (70 %) **only while the game is closed**, because UE5 rewrites `GameUserSettings.ini` on exit and would clobber a live edit;
- clamps the process to six cores at `taskpolicy -c utility`;
- `WINEDEBUG=-all`, HUD off, and `D3DM_MAX_FPS` as a best-effort second lever under the engine's own cap.

The honest note: on the engine in use, `D3DM_MAX_FPS` is best-effort and the UE5 cap is the one that actually holds 30. The eco path preserves the pre-eco config in `GameUserSettings.ini.bak-eco-last` so the two profiles can be swapped without a rebuild.

## Caveats

- Title-screen numbers, not in-combat numbers. Combat has different GPU pressure and would need its own pass.
- One machine (M5, 26.x), one engine build. The absolute milliseconds do not transfer; the ordering of the attempts does.
- Vsync on means a missed frame costs a whole refresh interval. That is the correct trade at a 60 cap and the wrong one for competitive latency work.
