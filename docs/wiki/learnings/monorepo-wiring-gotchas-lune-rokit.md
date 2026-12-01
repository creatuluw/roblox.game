---
type: Learning
title: "Monorepo wiring gotchas: Lune require, moon v2 schema, Rokit walk-up, Rojo parent paths"
description: "Verified-on-machine findings while wiring the multi-game Roblox monorepo (Windows, moon 2.6.8, Rokit 1.2.0, Lune 0.11.0, Rojo 7.7.1):"
tags: [lune, moonrepo, rokit, rojo, selene, windows, gotchas]
timestamp: "2026-12-01T17:43:12.158Z"
---

# Monorepo wiring gotchas: Lune require, moon v2 schema, Rokit walk-up, Rojo parent paths

Verified-on-machine findings while wiring the multi-game Roblox monorepo (Windows, moon 2.6.8, Rokit 1.2.0, Lune 0.11.0, Rojo 7.7.1):

1. Lune require is compile-time injected: luau.load'ed chunks CANNOT use require (even with environment=getfenv()). Pattern: the runner pre-resolves modules into a map and passes it to specs — specs never call require. Also: luau.load returns a chunk WRAPPER — calling it evaluates the module and returns the module's return value. Dotted module filenames (format.spec.luau) cannot be require'd at all — Lune splits paths on dots, so load them via fs.readFile + luau.load. Dynamic require paths resolve relative to the REQUIRING FILE (not CWD), and require args like process.cwd are string properties, not functions.
2. moon v2 schema: moon.yml has NO `type` field (fields: id, language, layer, stack, tasks, ...); task option is `runFromWorkspaceRoot: true` (not runFrom); `language: unknown` is valid for Luau/system projects; YAML double-quoted strings need \\\\ for backslashes — cmd-script args must use backslashes or cmd parses "/c tools/x.cmd" as running "tools".
3. Rokit shims DO walk up to the nearest rokit.toml — one root rokit.toml covers all games/ subdirs (verified: rojo --version resolves 7.7.1 from games/starter).
4. Rojo 7.7.1 accepts parent-relative $path ("../../lib/shared") — the clean monorepo shared-code mount, no symlinks needed. But `optional`/`$optional` are NOT valid project node fields (silently deserialization-fails as "Failed to deserialize JSON").
5. selene 0.32 config: top-level `exclude` exists but matching is unreliable for subdirs on Windows; the robust pattern is passing explicit paths (the gate lints `lib\shared games\<g>\src games\<g>\tests tools\test.luau`).
6. cmd gotcha: unescaped parentheses in `echo` inside a parenthesized `if` block = "... was unexpected at this time".
7. GitHub ubuntu runners include pwsh, so PowerShell tool scripts work in CI.
8. moon needs VCS: `git init` before `moon query`/`moon ci`.
