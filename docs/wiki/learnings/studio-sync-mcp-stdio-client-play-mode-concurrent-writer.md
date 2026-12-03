---
type: Learning
title: "Studio sync session had no Studio MCP tools: drive StudioMCP.exe via Python MCP stdio client; stop a running Play session; sync under a concurrent repo writer"
description: Round-10 sync (run #49) — MCP tools absent from pi session, Studio found in Play mode, repo being edited live by another agent
tags: [studio-mcp, sync, codemode, leon-tycoon, mcp-stdio, concurrency]
timestamp: "2026-12-03T22:44:00.000Z"
---

# Studio sync without session MCP tools + Play-mode recovery + concurrent-writer races

2026-12-03 run #49 build node. Three new obstacles beyond [[byte-exact-studio-sync-without-rojo-hash-diff]]:

1. **Studio MCP tools absent from the session.** `ALL_TOOLS` had no `execute_luau`/`list_roblox_studios` (project `.pi/mcp.json` configures `roblox-studio` via `tools/studio-mcp.cmd`, but the session never loaded it). Fix: a minimal MCP stdio client `build/leon-tycoon/_mcp_client.py` (gitignored): spawns `tools/studio-mcp.cmd` with `shell=True`, does `initialize`/`notifications/initialized`/`tools/call` JSON-RPC over line-delimited stdin/stdout, prints tool result text to stdout. Modes: `list` (tools/list) and `call <tool> <args-json-file>`. Wrappers `_probe_run.py`, `_push_one.py` keep the byte-exact channel file→python→MCP→Studio; only short `OK|`/`RESULT` lines reach the model. MCP errors print `{"isError":true,...}` and exit 2.

2. **Studio was in Play mode** (Client/Server datamodels only, no Edit). `start_stop_play` with `{"is_start": false}` stops the playtest and returns to Edit (~instant). `get_studio_state` confirms `- Current Studio Mode: Edit`. A stale-looking list_roblox_studios `mode:"Play"` is the tell. Never push to Play datamodels — probe targets `datamodel_type:"Edit"`.

3. **Concurrent writer:** another Chief agent was landing round-10 edits to the same src tree DURING the sync (CitySystem.luau changed between manifest hash and push → `_build_push.py` length-drift assert fired; LifePlan/CityLife followed). Also its first saves were unformatted → gate stylua step RED mid-round. Procedure that worked: poll newest `.luau` mtime every 15–20 s until quiet >150 s → regen sourcemap+manifest+probe → probe Studio → push STALE set → re-probe 59/59 → run `tools\check.cmd leon-tycoon` → one more probe cycle if anything landed after (it did: 4 more files) → final 59/59.

Gotchas:
- `stylua --check games/leon-tycoon` from repo root FAILS on Wally vendor `ServerPackages/_Index/**` — irrelevant: the gate (tools/check.cmd line 41) only stylas `lib\shared`, `games/<g>/src`, `games/<g>/tests`, `tools/test.luau`. Match the gate scope when pre-checking.
- Gate exit codes through git-bash pipes lie (`cmd //c ... | tail` reports tail's status). Redirect to a log file inside the cmd invocation and check the `GATE GREEN/RED` line instead. Round-10 gate: `tests: 676 passed, 0 failed, 26 files`.
- execute_luau probe/push bodies unchanged from round-09; transient "Failed to parse command code" did not occur this round (retry-once kept in `_push_one.py` anyway).
- Final state verified: 59/59 SAME (4 pushed: CityLogic 56,562 B, LifePlan 107,664 B, CityLife 46,955 B, CitySystem 64,447 B — all VERIFY=SAME), markers `UNOWNED_CARPET_ASPHALT_PULL`/`NIGHT_LAMP_MULTIPLIER`/`SIDEWALK_FOLDER_NAME`/`LABEL_MAX_TEXT_PIXELS_CEILING` counts match disk exactly, Studio left in Edit mode.
