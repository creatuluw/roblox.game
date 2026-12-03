---
type: Learning
title: "Luau long-bracket trap: a JSON array literal `[[...]]` is a STRING, not a table — and other execute_luau probe gotchas"
description: Luau long-bracket trap in generated execute_luau code, plus two probe-API gotchas
tags: [studio-mcp, execute_luau, sync, leon-tycoon, luau, gotcha]
timestamp: "2026-12-03T17:04:01.963Z"
---

# Luau long-bracket trap: a JSON array literal `[[...]]` is a STRING, not a table — and other execute_luau probe gotchas

# Luau long-bracket trap in generated execute_luau code, plus two probe-API gotchas

**When:** generating Luau for `execute_luau` that embeds a path manifest (the hash-diff step of [[byte-exact-studio-sync-without-rojo-hash-diff]]), and probing script instances.

## 1. A JSON array literal pasted into Luau is a long-bracket STRING

`local MAN = [["ReplicatedStorage","Client"],["ReplicatedStorage","Game","PerfBudget"]]` does NOT build a
nested table in Luau. `[[` opens a **long-bracket string** that runs until the first `]]`, so `MAN` is a
string and `ipairs(MAN)` fails with `invalid argument #1 to 'ipairs' (table expected, got string)`.

Studio reports this as **"Failed to parse command code"** (ExecuteLuauTool:101 / CommandExecution:54) even
though it is a RUNTIME error — and it is NOT the transient retry-quirk recorded in the main learning: it fails
identically on every retry. Lune (`lune run` on the same code with a stubbed `game`) reproduces it in
seconds and gives the true line number, so always Lune-check generated probe code before blaming the channel.

**Fix:** emit a real Luau constructor — each row in braces:
`MAN = {{"a","b"},{"c","d"}}` (Python: `"{" + ",".join("{" + ",".join(json.dumps(x) for x in row) + "}" for row in rows) + "}"`).
Stripping only the outer JSON brackets (`{["a","b"],["c","d"]}`) is a syntax error too.

The Source-write push step is unaffected: file CONTENT goes inside a deliberately chosen long bracket
(`[=[...]=]`, level = longest `=]` run + 1), which is exactly the mechanism that bites the manifest.

## 2. `RunContext` is not a member of ModuleScript

`tostring(inst.RunContext)` on a ModuleScript throws `RunContext is not a valid member of ModuleScript`.
Guard it: `if inst:IsA("Script") then tostring(inst.RunContext) else "-"`. LeonTycoon has 55 ModuleScripts
and only 4 RunContext Scripts, so an unguarded probe dies on the first module it meets.

## 3. Sandbox API gaps

- `gsub` is NOT a global in the Assistant sandbox — use `string.gsub`.
- `RunService:IsEditing()` is not exposed (throws) — use `IsRunning() == false` plus `get_studio_state`
  to prove Edit mode.

## Reusable builders (build/leon-tycoon/, gitignored)

- `_build_probe.py` → `_probe.luau` (59-entry rolling-hash probe over `sync-manifest.json`)
- `_build_push.py <idx>` → one verified Source-write (update or create) for a plan entry, long-bracket level
  computed from content, length+hash re-verified inside the same call (`VERIFY=SAME`).

## Result of the 2026-12-03 run that found this

Before: 56 SAME / 2 STALE (PerfGuard 23070→28127 B, PerfGuardBoot 826→1883 B) / 1 MISSING (PerfBudget).
After: **59/59 byte-identical**; `ReplicatedStorage.Game.PerfBudget` is a ModuleScript whose Source contains
`auditLine`. WorldGenPlan (145,015) and WorldGenPlanData (95,088) were already identical from the round-09
run. Studio stayed in Edit mode throughout.

## 4. codemode ↔ bash JSON gotchas (2026-12-03, round-09 third run)

- **`json.dumps(file.read())` double-wraps.** Reading the PROBE needs the file TEXT, so `JSON.parse(output)` once is right. Reading the MANIFEST the same way yields a *string* (`typeof man === "string"`, `man.segs === undefined`) — the first parse only undoes the `json.dumps` of the file text. For structured files emit the object directly: `json.dumps(json.load(open(...)))`, then one `JSON.parse` gives the object. Symptom: `TypeError: cannot read property 'length' of undefined` on `man.segs.length`.
- **Never embed JSON in `python -c "..."`.** The JSON's double quotes terminate the bash string and Python sees `[{'file'...` → `JSONDecodeError: Expecting property name enclosed in double quotes`. Write the payload with a QUOTED heredoc instead (`python - <<'PYEOF' ... plan = json.loads(r'''...''') ... PYEOF`) — bash does no interpolation and Python gets the bytes verbatim. Guard that the payload contains neither `'''` nor the delimiter.
- **`JSON.stringify(array)` is not a Luau constructor.** `['a','b']` must become `{'a','b'}` before it goes into generated Luau (same trap as §1).
- `build/leon-tycoon/_build_manifest.py` → `sync-manifest.json` joined the builder set (see [[byte-exact-studio-sync-without-rojo-hash-diff]]).
