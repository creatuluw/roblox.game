---
type: Learning
title: "Byte-exact Studio sync without Rojo: hash-diff, then codemode bash → execute_luau Source writes"
description: Byte-exact Studio sync without Rojo (Rojo plugin "connected but not patching")
tags: [rojo, studio-mcp, sync, codemode, leon-tycoon, execute_luau]
timestamp: "2026-12-03T04:57:45.283Z"
---

# Byte-exact Studio sync without Rojo: hash-diff, then codemode bash → execute_luau Source writes

# Byte-exact Studio sync without Rojo (Rojo plugin "connected but not patching")

**When:** the Rojo plugin shows connected but the Edit DataModel is frozen at an old checkpoint (see [[rojo-stale-sync-plugin-reconnect-persists-stale]]) and the code on disk must get into Studio now. Do NOT transcribe file contents through the model — LeonTycoon's `src/` alone is 1.7 MB across 56 scripts; at that size transcription is infeasible and error-prone.

## Procedure that worked (2026-12-03, Studio MCP session 07fe8f5d…, Edit datamodel)

1. **Hash-diff Studio vs disk first** — only sync what differs. Rolling hash over UTF-8 bytes: Python `h = (h*31 + b) % 2**32`; Luau `for i = 1, #s do h = (h*31 + string.byte(s, i)) % 4294967296 end` (exact in doubles). Resolve each `inst` path with a `game:GetService(segs[1])` + `FindFirstChild` chain built from `rojo sourcemap`. Result here: 23 identical / 21 stale / 12 missing = 33 (the "33 files" count).
2. **Byte-exact channel inside codemode** (no model transcription): `tools.bash` → `python -c "import json,sys; sys.stdout.write(json.dumps(open(sys.argv[1],encoding='utf-8',newline='').read()))" games/<game>/<file>` → `JSON.parse(rd.output)` → `execute_luau({ datamodel_type: "Edit", code: resolver .. 'inst.Source = [=[' .. content .. ']=]' })`. codemode's `bash.output` holds up to 1 MiB, so a 190 KB file needs no chunking (the 50 KB limit applies only to what the model sees). Check `rd.exit_code === 0 && !rd.truncated`.
3. **Create missing instances with Rojo's exact classes**: `*.client.luau` / `init.client.luau` → `Script` + `RunContext = Client`, `*.server.luau` → `Script` + `RunContext = Server` (because `default.project.json` has `emitLegacyScripts: false`), other `.luau` → `ModuleScript`, directories → `Folder` (sub-folders of an init script live under that Script). Set Name/Source/RunContext before `.Parent`.
4. **Verify every write in the same call**: recompute the hash over `inst.Source` and compare length + hash with the manifest; finish with an independent full hash-diff probe (expect SAME=N/N).

## Gotchas hit

- `string.byte(s, i, j)` with a wide range (8192) → `stack overflow (string slice too long)`; iterate one byte at a time (1.7 MB hashes in well under a second).
- `HttpService:GetAsync` from the Assistant sandbox is allowlisted — `127.0.0.1` is denied ("not in the Assistant HTTP allowlist"), so there is no localhost side-channel; `script.Source = ...` writes work (PluginSecurity).
- In codemode JS, `\n` inside a template literal becomes a real newline — a literal newline inside a Luau quoted string is a parse error; use `string.char(10)`. Every LeonTycoon file contains a backtick, so never put file content in a JS template literal — concatenate a `JSON.parse`d string instead.
- Long-bracket level = (longest run of `=` before a `]` in the content) + 1. `rojo sourcemap` `filePaths`: CORRECTED 2026-12-03 second run — the gate generates the sourcemap with `--absolute` (`tools/check.cmd`: `rojo sourcemap ... --include-non-scripts --absolute`), so `filePaths` are ABSOLUTE forward-slash paths like `E:/roblox.game/games/leon-tycoon/src/...`, not project-relative `src/...`. Filter to the game's own `src/` with a `/src/` substring match — that also catches Wally `Packages/_Index/*/src/`.
- `rojo serve` keeps running (port 34872) during all of this; it does not interfere with direct Source writes.

## Result (first run, early 2026-12-03)

21 sources updated + 12 created (+ 3 Folders `Client.ftue/juice/perf`), 56/56 hash-identical afterwards; markers `round-07-2026-12-02`/`FTUESystem` in `Server`, `GOLDEN_TINT_STRENGTH = 0` in `LightingSystem` confirmed. Studio stayed in Edit mode.

## 2026-12-03 second run (round-08 diff)

- **Transient `execute_luau` parse errors**: it can return "Failed to parse command code" (ExecuteLuauTool:101 / CommandExecution:54) for code that is VALID Luau — the identical body succeeded on an immediate retry. Retry once before debugging syntax. Quick local parse check: `lune run <file>`; write scratch files with ONE explicit Windows path for both writer and runner (Git Bash `/tmp` is not Python's `/tmp`).
- **codemode sandbox has no `setTimeout` / `TextEncoder`** — no sleeping between tool calls; none was needed anyway.
- **Stale `studio_id`**: an id copied from an earlier session can answer "not connected" — call `list_roblox_studios` and match by name/placeId (LeonTycoon = game.json placeId 130801253090344).
- **Marker truth**: the `capture-ready` QA log marker lives in CityMap.luau, ManagePanel.luau and SettingsPanel.luau (string interpolation like `[map] capture-ready - card ...`), NOT in Hud.luau (unchanged since round-06).
- **RunContext probe that worked**: `tostring(inst.RunContext)` returns `"Enum.RunContext.Client"` / `"Enum.RunContext.Server"`. LeonTycoon has 4 run-context scripts (init.client, juice/JuiceClient.client, perf/PerfGuardBoot.client, init.server) because `default.project.json` has `emitLegacyScripts: false`.
- **Hard cap hit**: WorldGenPlan.luau was 215,885 bytes — over the engine's 200,000-char `Script.Source` cap, so it CANNOT be pushed by direct Source write (nor by Rojo, which sets the same property). See [[script-source-200k-cap-blocks-big-files]].
- **Result**: before = 36 SAME / 20 STALE / 1 MISSING (RailSystem — a new ModuleScript under `ServerScriptService.Server.systems`); after = 56/57 byte-identical; only WorldGenPlan remained stale due to the cap. Studio stayed in Edit mode.
- **Resolved in round-08/09**: WorldGenPlan was split on disk into `WorldGenPlan.luau` (145 KB) + `WorldGenPlanData.luau` (95 KB), both under the cap and both syncable by the normal procedure (each is its own instance Source write; `rojo sourcemap` lists them as separate `filePaths`). New shared modules (`PerfBudget`) and new specs sync the same way.

## 2026-12-03 third run (round-09 fixes, six files)

- **Before** = 53 SAME / 6 STALE / 0 MISSING (total 59); the stale set was exactly the round-09 batch: `client/init.client.luau` (Script, RunContext Client, 47,931→52,510 B), `client/perf/PerfGuard.luau` (28,127→34,272), `client/ui/CosmeticsPanel.luau`, `client/ui/SettingsPanel.luau`, `shared/QACommandSet.luau`, `server/systems/QACommands.luau` (81,902 B — the largest file pushed so far, well under both the 1 MiB bash-output cap and the 200k Source cap).
- **After** = 59/59 byte-identical by an independent full re-probe; marker probes `streamingUnknownLine` (PerfGuard), `single instance` (init.client), `businessRecords` (QACommandSet) all present, with grep counts on disk matching. Studio stayed in Edit mode; no playtest was started.
- **Manifest is now built by `build/leon-tycoon/_build_manifest.py`** (gitignored) from the regenerated `sourcemap.json`: it keeps only nodes whose `filePaths` contain `/games/leon-tycoon/src/` (which excludes Wally `Packages/_Index/*/src/`), records `len` + `h32` per entry, and asserts manifest == on-disk `.luau` set in both directions (59 == 59) before writing `sync-manifest.json`. Run order: `rojo sourcemap ... --absolute` → `_build_manifest.py` → `_build_probe.py` → Lune-check → probe Studio → write `_plan.json` → `_build_push.py <idx>` per entry.
- `_plan.json` entries use `segs` WITHOUT the place root (the push builder resolves from `game`), `action` `update|create`, `className`, `len`, `hash`.
