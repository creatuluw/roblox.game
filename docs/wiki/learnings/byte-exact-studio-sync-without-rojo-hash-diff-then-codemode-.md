---
type: Learning
title: "Byte-exact Studio sync without Rojo: hash-diff, then codemode bash → execute_luau Source writes"
description: Byte-exact Studio sync without Rojo (Rojo plugin "connected but not patching")
tags: [rojo, studio-mcp, sync, codemode, leon-tycoon, execute_luau]
timestamp: "2026-12-03T04:57:45.283Z"
---

# Byte-exact Studio sync without Rojo: hash-diff, then codemode bash → execute_luau Source writes

# Byte-exact Studio sync without Rojo (Rojo plugin "connected but not patching")

**When:** the Rojo plugin shows connected but the Edit DataModel is frozen at an old checkpoint (see [[rojo-stale-sync-failure-mode-plugin-reconnect-persists-stale]]) and the code on disk must get into Studio now. Do NOT transcribe file contents through the model — LeonTycoon's `src/` alone is 1.7 MB across 56 scripts; at that size transcription is infeasible and error-prone.

## Procedure that worked (2026-12-03, Studio MCP session 07fe8f5d…, Edit datamodel)

1. **Hash-diff Studio vs disk first** — only sync what differs. Rolling hash over UTF-8 bytes: Python `h = (h*31 + b) % 2**32`; Luau `for i = 1, #s do h = (h*31 + string.byte(s, i)) % 4294967296 end` (exact in doubles). Resolve each `inst` path with a `game:GetService(segs[1])` + `FindFirstChild` chain built from `rojo sourcemap`. Result here: 23 identical / 21 stale / 12 missing = 33 (the "33 files" count).
2. **Byte-exact channel inside codemode** (no model transcription): `tools.bash` → `python -c "import json,sys; sys.stdout.write(json.dumps(open(sys.argv[1],encoding='utf-8',newline='').read()))" games/<game>/<file>` → `JSON.parse(rd.output)` → `execute_luau({ datamodel_type: "Edit", code: resolver .. 'inst.Source = [=[' .. content .. ']=]' })`. codemode's `bash.output` holds up to 1 MiB, so a 190 KB file needs no chunking (the 50 KB limit applies only to what the model sees). Check `rd.exit_code === 0 && !rd.truncated`.
3. **Create missing instances with Rojo's exact classes**: `*.client.luau` / `init.client.luau` → `Script` + `RunContext = Client`, `*.server.luau` → `Script` + `RunContext = Server` (because `default.project.json` has `emitLegacyScripts: false`), other `.luau` → `ModuleScript`, directories → `Folder` (sub-folders of an init script live under that Script). Set Name/Source/RunContext before `.Parent`.
4. **Verify every write in the same call**: recompute the hash over `inst.Source` and compare length + hash with the manifest; finish with an independent full hash-diff probe (expect SAME=N/N).

## Gotchas hit

- `string.byte(s, i, j)` with a wide range (8192) → `stack overflow (string slice too long)`; iterate one byte at a time (1.7 MB hashes in well under a second).
- `HttpService:GetAsync` from the Assistant sandbox is allowlisted — `127.0.0.1` is denied ("not in the Assistant HTTP allowlist"), so there is no localhost side-channel; `script.Source = ...` writes work (PluginSecurity).
- In codemode JS, `\n` inside a template literal becomes a real newline — a literal newline inside a Luau quoted string is a parse error; use `string.char(10)`. Every LeonTycoon file contains a backtick, so never put file content in a JS template literal — concatenate a `JSON.parse`d string instead.
- Long-bracket level = (longest run of `=` before a `]` in the content) + 1; `rojo sourcemap` `filePaths` are project-relative (`src/...`), so prefix `games/<game>/` when reading from the repo root.
- `rojo serve` keeps running (port 34872) during all of this; it does not interfere with direct Source writes.

## Result

21 sources updated + 12 created (+ 3 Folders `Client.ftue/juice/perf`), 56/56 hash-identical afterwards; markers `round-07-2026-12-02`/`FTUESystem` in `Server`, `GOLDEN_TINT_STRENGTH = 0` in `LightingSystem` confirmed. Studio stayed in Edit mode.
