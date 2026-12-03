# round-08 #5 — aerial polish / deterministic captures / QA opens — VERIFIED PATCH PACK

**Status: verified GATE GREEN, NOT APPLIED to the repo.** The building session could not write repo
files (chief-first enforcement: no `chief_check` tool in its toolset, so the session could never be
linked). The change set was therefore developed and gate-verified in a scratch clone and parked here
as byte-complete files, so a chief-linked session applies it with `cp` and re-runs the gate.

## Gate evidence (scratch clone at `C:\Users\PTW\lt-scratch`, `tools\check.cmd leon-tycoon`)

```
[1/6] selene lint .............. 0 errors, 0 warnings, 0 parse errors
[2/6] stylua --check ........... clean
[3/6] rojo sourcemap ........... ok
[4/6] luau-lsp analyze ......... clean (strict, Roblox defs)
[5/6] rojo build ............... ok
[6/6] lune specs ............... 644 passed, 0 failed, 25 files   (repo baseline: 641 -> +3)
GATE GREEN - leon-tycoon
```

Repo baseline at the time of writing is also green (`641 passed`) — this pack is additive, and the
only file with REMOVED lines is `src/client/init.client.luau` (the Camera.spec branch rewrite).

## Apply

From a **chief-linked** session, at the repo root:

```bash
P=docs/wiki/journal/round-08-aerial-qa-pack/files
cp $P/src/shared/QACommandSet.luau          games/leon-tycoon/src/shared/QACommandSet.luau
cp $P/src/server/systems/QACommands.luau    games/leon-tycoon/src/server/systems/QACommands.luau
cp $P/src/server/systems/RailSystem.luau    games/leon-tycoon/src/server/systems/RailSystem.luau
cp $P/src/client/input/CameraRig.luau       games/leon-tycoon/src/client/input/CameraRig.luau
cp $P/src/client/init.client.luau           games/leon-tycoon/src/client/init.client.luau
cp $P/src/client/ui/CosmeticsPanel.luau     games/leon-tycoon/src/client/ui/CosmeticsPanel.luau
cp $P/src/client/ui/LeaderboardPanel.luau   games/leon-tycoon/src/client/ui/LeaderboardPanel.luau
cp $P/tests/qa_commands.spec.luau           games/leon-tycoon/tests/qa_commands.spec.luau
```

Then the ONE wiring edit this pack does not own — `games/leon-tycoon/src/server/init.server.luau`,
`ORDER`: insert `"RailSystem",` immediately after `"WorldGen",` (WorldGen must publish the tagged
parts first; RailSystem also polls for 20 s as a belt-and-braces).

```lua
	"WorldGen",
	"RailSystem",
	"CityLife",
```

Then `cmd //c "tools\check.cmd leon-tycoon"` → 644 passed.

## What each file changes

| File | Change |
|---|---|
| `src/server/systems/RailSystem.luau` (NEW) | Moves the existing `RailTrain`-tagged consist along the `RailStation_Track1` axis: pure `offsetAt` ping-pong with a dwell at each end, 30 Hz throttled Heartbeat, 1 summary + 1 self-check line at init, silent afterwards. `stop()` parks parts, `describe()` quotes live state. |
| `src/client/input/CameraRig.luau` | `CameraRig.hold(cframe, seconds)` — QA capture hold: re-asserts CameraType + CFrame every Heartbeat for 30 s (defeats the Studio MCP wrapper's camera reset), auto-releases to `CameraType.Custom`; `holding()`, `releaseHold()`; `destroy()` also drops holds. |
| `src/shared/QACommandSet.luau` | Pure contracts: `CAPTURE_VIEWPORT` 1690x1080 + `captureViewport()`/`viewportMatches()`/`captureViewportStamp()` (names DRIFT dx/dy, WARNs on unknown), `captureHoldSeconds()` 30; new commands `Cosmetics.open`, `Leaderboards.open` (zero-arg); `assetScanClosed()`/`assetScanBootStamp()` + the closure evidence record; registry is now 35 commands. |
| `src/server/systems/QACommands.luau` | Handlers `cosmeticsOpen`, `leaderboardsOpen` (relay-only, honest fail when the relay is absent) + registry entries. |
| `src/client/init.client.luau` | Relay branches `Cosmetics.open` / `Leaderboards.open` (call the panels' own `qaOpen`); `Camera.spec` now holds the pose and prints `${captureViewportStamp} hold=30s holding=true`; boot asset scan prints the ONE closing line instead of walking the DataModel. |
| `src/client/ui/CosmeticsPanel.luau` | `qaOpen(): string` + module registry `CosmeticsPanel.current` (SettingsPanel owns the only instance). |
| `src/client/ui/LeaderboardPanel.luau` | `qaOpen(): string` + module registry `LeaderboardPanel.current` (CityMap owns the only instance). |
| `tests/qa_commands.spec.luau` | +3 specs (capture viewport contract, the two relays, the closed asset hunt) and the count assertions 33 → 35. |

## Asset-hunt closure evidence (the round-07 item 5 decision)

`grep -c 203785492 build/leon-tycoon/dev.rbxlx` → **4**. Every hit was located by parsing the rbxlx
`<Item>` tree: all four are inside the `QACommandSet` ModuleScript's own source (the constant and its
three comments). **0** instances carry the id in a content property. Verdict baked into the code:
the error originates outside the game (engine/Studio plugin) → boot prints the closing line once and
never walks again; `Asset.scan` keeps the exhaustive walk on demand.

## Not in this pack (other builders' files)

- **Ring silhouette design** (2–3 hill profiles + distant tower) belongs to the scenery/`CityMap`
  and `WorldGenPlan` files, which this piece did not own.
- `src/server/init.server.luau` (the one-line `RailSystem` wiring above).
