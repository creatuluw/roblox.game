---
type: Learning
title: "Byte-exact Studio sync without Rojo: hash-diff, then codemode bash → execute_luau Source writes"
description: Byte-exact Studio sync without Rojo (Rojo plugin "connected but not patching")
tags: [rojo, studio-mcp, sync, codemode, leon-tycoon, execute_luau]
timestamp: "2026-12-04T05:15:10.651Z"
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

## 2026-12-04 fourth run (round-11 diff, 18 files)

- Studio located via `list_roblox_studios` matched by placeId 130801253090344 (id `c863953b-…`), already in Edit mode — no playtest to stop.
- **MCP tools were present in the session** (`mcp__roblox_studio__execute_luau` / `list_roblox_studios` / `get_studio_state` / `start_stop_play`), so the direct codemode channel worked: `tools.bash` (python `json.dumps` of file text) → `JSON.parse(rd.output)` → `execute_luau({studio_id, datamodel_type:"Edit", code})`. The Python stdio fallback (`_mcp_client.py`) from the round-10 run was not needed. Always check `ALL_TOOLS` for `execute_luau` first.
- **The script count is now 62, not 59.** Three new shared modules exist on disk and were MISSING in Studio: `src/shared/FtueLatch.luau` (3,252 B), `src/shared/MapKeyLayout.luau` (8,661 B), `src/shared/WallText.luau` (7,239 B) — all under `ReplicatedStorage.Game`, created as ModuleScripts. `_build_manifest.py` asserts manifest == on-disk set in both directions, so it reported 62 == 62 cleanly. Any brief that says "59/59" is stale — always take the count from the regenerated manifest.
- **Before** = 44 SAME / 15 STALE / 3 MISSING (total 62). Stale set was the full round-11 batch (Studio was one round behind): client/init.client 52,510→55,608 B, CameraRig 22,690→23,965, LifeView 23,170→36,906, PerfGuard 34,272→49,401, CityMap 54,428→60,223, LifePlan 107,664→131,587 (largest pushed this run), PerfBudget 14,276→27,982, QACommandSet 59,290→68,444, server/init.server 1,140→5,894, AuctionSystem 17,319→20,239, CityLife 46,955→51,346, FTUESystem 32,799→36,827, LeaderboardSystem 25,589→26,105, PlazaSystem 56,547→57,998, QACommands 81,902→89,001.
- **After** = **62/62 byte-identical** by an independent full re-probe; every one of the 18 pushes returned `VERIFY=SAME` on the first attempt (no transient parse-error retries). Studio left in Edit mode (confirmed by `get_studio_state`). Working tree was clean (git) and `.luau` mtimes quiet >150 s before the push.
- RunContext probe on the 4 run-context scripts confirmed `init.client`/`JuiceClient.client`/`PerfGuardBoot.client` = Client, `init.server` = Server (updates never touch RunContext).
- **Marker-verification pattern that worked:** instead of `string.find(s, m, 1, true) ~= nil`, count occurrences with a `while true … string.find(s, m, from, true) … from = b + 1` loop and compare with Python `content.count(m)` on disk — exact match both sides: LifePlan `CAR_TYPES`=5, CityLife `buildCarModel`=2 / `recipe.parts`=1, LifeView `swingAngle`=2. (Note `grep -c` counts LINES — it reported CAR_TYPES on 4 lines vs 5 occurrences — so use Python `.count` for occurrence comparisons.)
- Minor gotcha: a Python helper using `path.split("/games/leon-tycoon/")[1]` on a path that is ALREADY relative (`games/leon-tycoon/...`, no leading slash) raises IndexError — strip with `removeprefix("games/leon-tycoon/")` or split on `"games/leon-tycoon/"` without the leading slash.

## 2026-12-04 fifth run (round-13 diff, 13 files)

- Studio located via `list_roblox_studios` matched by placeId 130801253090344 (id `c863953b-2d36-42d9-af43-673021ad0825`). It was in **Play** mode → `start_stop_play {is_start:false}` returned "Game Stopped" → `get_studio_state` confirmed `Current Studio Mode: Edit / Available DataModels: Edit`. Never pushed to Play datamodels.
- **codemode `ALL_TOOLS` is an array of OBJECTS, not strings.** The Studio MCP tools were present in the session (direct codemode channel: `tools.bash` python `json.dumps` → `JSON.parse` → `mcp__roblox_studio__execute_luau({studio_id, datamodel_type:"Edit", code})`); filtering `ALL_TOOLS` as strings returns `[]` and falsely looks like "MCP tools absent" — filter on `.name` (or use `searchTools("execute_luau")`). The `_mcp_client.py` stdio fallback was not needed.
- **Script count is now 64** (was 62 in the fourth run). `_build_manifest.py` asserted manifest == on-disk `.luau` set both directions (64 == 64). Any brief saying "59/59" or "62/62" is stale — always take the count from the regenerated manifest.
- **Before** = 51 SAME / 13 STALE / 0 MISSING (total 64); **after** = 64/64 byte-identical by an independent full re-probe. All 13 pushes returned `VERIFY=SAME` on the first attempt (zero transient parse-error retries).
- The 13 stale files (old→new bytes): client/init.client.luau 69,503→70,554 (Script, RunContext Client preserved); client/input/InputMap.luau 19,813→21,531; client/life/LifeView.luau 36,906→41,370; client/perf/PerfGuard.luau 49,401→59,267; client/ui/CityMap.luau 60,223→61,017; shared/CityLogic.luau 69,559→77,404; shared/ClockLogic.luau 9,062→12,656; shared/NightSkyGrade.luau 6,362→6,878; shared/QACommandSet.luau 72,081→72,259; server/systems/CitySystem.luau 65,769→67,057; server/systems/LightingSystem.luau 41,877→42,848; server/systems/PlazaSystem.luau 64,078→68,595; server/systems/QACommands.luau 92,620→93,505 (largest pushed this run).
- **The hash-diff is authoritative over any brief's file list.** The dispatch brief ALSO listed `server/systems/WorldGen.luau`, `shared/WorldGenPlan.luau` and `shared/WorldGenPlanData.luau` as "changed", but the hash-diff showed them already identical in Studio, so they were NOT pushed — push exactly what differs.
- Run order unchanged: `rojo sourcemap games/leon-tycoon/default.project.json -o build/leon-tycoon/sourcemap.json --include-non-scripts --absolute` → `_build_manifest.py` → `_build_probe.py` → `lune run _probe_lune.luau` (parse check, expect all `MISSING|nil` under the stub) → probe → `_plan.json` → `_build_push.py <idx>` per entry → re-probe. Adaptive long bracket: `[` + `=`*(longest `]`+`=` run + 1) + `[`, a newline after the opener (Luau skips it), and the closer IMMEDIATELY after the content with NO trailing newline — byte-exact.
- Marker verification (occurrence-count loop `while true … string.find(s,m,from,true)` vs Python `.count()` on disk — all equal): ClockLogic `DUSK_HALF_DARKNESS = 0.5`=1, `<=0.5 until 17:30`=1, `darknessAt`=4; init.client `(573, 190, 393)`=1; LifeView `maxNpcs = 48`=1, `48`=6; PerfGuard `declared`=9, `(declared)`=9, `streamingDeclaredLine`=2.
- Studio left in Edit mode (get_studio_state), git working tree clean, `.luau` mtimes quiet >230 s before the push (no concurrent writer), no desktop/GUI interaction.

## 2026-12-04 sixth run (round-14 diff, 8 files)

- Studio located via `list_roblox_studios` matched by placeId 130801253090344 (id `c863953b-2d36-42d9-af43-673021ad0825`). It was in **Play** mode (Focused DataModel: Client) → `start_stop_play {is_start:false}` → "Game Stopped" → `get_studio_state` confirmed Edit. Every write below went to the Edit datamodel only.
- Script count stays **64** (`_build_manifest.py` asserted manifest == disk set in both directions, 64 == 64). Lune parse check of the probe under the stub: 64 × `MISSING|nil`, as expected.
- **Before** = 56 SAME / 8 STALE / 0 MISSING; **after** = **64/64 byte-identical** by an independent full re-probe. All 8 pushes returned `VERIFY=SAME` on the first attempt (zero transient parse-error retries). Largest pushed this run: WorldGenPlanData 162,760 B.
- Stale set (old→new B): `client/init.client.luau` 70,554→70,341 (Script, RunContext Client); `client/perf/PerfGuardBoot.client.luau` 1,883→4,827 (Script, Client); `shared/NightSkyGrade.luau` 6,878→14,496; `shared/WorldGenPlanData.luau` 135,531→162,760; `server/init.server.luau` 6,151→6,451 (Script, Server); `server/systems/LightingSystem.luau` 42,848→46,648; `server/systems/PlazaSystem.luau` 68,595→79,162; `server/systems/WorldGen.luau` 34,552→37,211.
- **The dispatch brief listed 6 files; the hash-diff found 8** — `client/init.client.luau` and `server/systems/WorldGen.luau` were stale as well (round-13→14 drift outside the brief). Push exactly what differs, never a brief's list. Spec files (`tests/*.spec.luau`) are not part of the Rojo project, so the manifest excludes them automatically — nothing to skip by hand.
- **200k-cap headroom is shrinking again**: `WorldGenPlan.luau` is 164,183 B and `WorldGenPlanData.luau` 162,760 B — both sync fine, but each has only ~35 KB left before [[script-source-200k-cap-blocks-big-files]] bites. The next data growth in WorldGenPlan should go into a third module, not into either of these.
- Marker verification (occurrence-count loop vs Python `.count` on disk — all equal): PlazaSystem `TextScaled`=14, NightSkyGrade `spaceskybox`=1, WorldGenPlanData `568`=6, PerfGuardBoot `capture-contract`=5, init.server `round-14-2026-12-04`=1. RunContext probe: Client/JuiceClient/PerfGuardBoot = Client, Server = Server (updates never touch RunContext).
- Each phase (probe → plan → 8 pushes → re-probe → markers) ran as one codemode script; no `task.wait()` was needed — a Source write is a single small edit and Studio never froze. Wall time for the 8 pushes: ~4.5 s.
- Studio left in Edit mode (`get_studio_state`), git tree clean, `.luau` mtimes ~300 s quiet before the push (no concurrent writer), no desktop/GUI interaction, no playtest started.

## 2026-12-04 seventh run (round-14 final diff, 2 files)

- Studio located via `list_roblox_studios` matched by placeId 130801253090344 (id `c863953b-2d36-42d9-af43-673021ad0825`). It was in **Play** mode (Focused DataModel: Client) → `start_stop_play {is_start:false}` → "Game Stopped" → `get_studio_state` confirmed Edit. Every write went to the Edit datamodel only.
- Script count stays **64** (`_build_manifest.py` asserted manifest == disk set in both directions, 64 == 64). Lune parse check of the probe under the stub: 64 × `MISSING|nil`.
- **Before** = 62 SAME / 2 STALE / 0 MISSING; **after** = **64/64 byte-identical** by an independent full re-probe. Both pushes returned `VERIFY=SAME` on the first attempt (zero transient parse-error retries).
- Stale set (old→new B) was exactly the brief's two files: `shared/CityLogic.luau` 77,404→77,566 (`OWNER_WORLD_MAX_SATURATION` 0.50→0.42, the round-14 pastel wash) and `server/systems/CitySystem.luau` 67,057→67,185 (`OWNED_TRANSPARENCY` 0.55→0.72 — an owned outline no longer reads as a 56×56 neon slab at night). `tests/city_logic.spec.luau` changed in the same commit (`fb99cd6`) but is not part of the Rojo project, so the manifest excludes it automatically — nothing to skip by hand.
- Marker verification (occurrence-count loop vs Python `.count()` on disk — equal): CityLogic `0.42`×3, CitySystem `0.72`×1. RunContext probe: 3 Client + 1 Server (updates never touch RunContext).
- Run order unchanged: `rojo sourcemap … --absolute` → `_build_manifest.py` → `_build_probe.py` → `lune run _probe_lune.luau` → probe → `_plan.json` → `_build_push.py <idx>` → re-probe → markers. Each phase ran as one codemode script (`tools.bash` → `JSON.parse` → `mcp__roblox_studio__execute_luau`); the Studio MCP tools were present in the session, so the `_mcp_client.py` stdio fallback was not needed.
- Minor codemode gotcha: when labelling per-entry results, index by the loop variable — NOT `man.segs[man.segs[i].length-1]`, which prints the wrong script names beside correct values.
- Studio left in Edit mode (`get_studio_state`), git tree clean (the batch was already committed in `fb99cd6`), `.luau` mtimes ~324 s quiet before the push, no desktop/GUI interaction, no playtest started.
