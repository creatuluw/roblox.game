---
type: Learning
title: "luau-lsp joins Rojo sourcemap paths onto the CWD: per-game gates need rojo sourcemap --absolute"
description: Symptom
tags: [tooling, luau-lsp, rojo, gate, sourcemap]
resource: tools/check.cmd
timestamp: "2026-12-01T20:27:02.170Z"
---

# luau-lsp joins Rojo sourcemap paths onto the CWD: per-game gates need rojo sourcemap --absolute

## Symptom

`tools/check.cmd <game>` step 4 (`luau-lsp analyze`) fails with, for *any* cross-module require in a game:

```
games/leon-tycoon/src/server/systems/QACommands.luau(25,13): TypeError: Unknown require: e:\roblox.game\src\shared\Net.luau [game/ReplicatedStorage/Game/Net]
games/leon-tycoon/src/server/systems/QACommands.luau(26,20): TypeError: Unknown require: unsupported path
games/leon-tycoon/src/server/systems/QACommands.luau(28,20): TypeError: Unknown type 'DataSystem.ProfileData'
```

The first path is the giveaway: the game file `games/leon-tycoon/src/shared/Net.luau` was looked for at
`e:\roblox.game\src\shared\Net.luau` — the repo root plus the *project-relative* path Rojo wrote.

## Root cause

`rojo sourcemap` writes node `filePaths` relative to the **project file's directory** (`src/shared/Net.luau`),
but `luau-lsp analyze` resolves those paths against the **process CWD**. `check.cmd` runs from the repo root,
so every game-local require — including a sibling `require(script.Parent.DataSystem)` ("unsupported path") —
is unresolvable. `lib/shared` only "works" by luck: its mount is `../../lib/shared`, which from a game dir
climbs to the repo root and then misses instead. Nothing in this repo required a module across the sourcemap
until the server systems landed, which is why the gate looked healthy.

## Fix (verified 2026-12-01)

Add `--absolute` to the sourcemap step in `tools/check.cmd` (rojo 7.7.1 supports it):

```
call rojo sourcemap "%G%\default.project.json" -o "build\%G%\sourcemap.json" --include-non-scripts --absolute
```

With that single token, all six steps are green from the repo root: selene 0/0, stylua clean, sourcemap ok,
`luau-lsp analyze` exit 0, rojo build ok, `tests: 100 passed, 0 failed`.

Equivalent alternative (also green): run the analyzer with the game directory as CWD
(`cd games/<game>` + `rojo sourcemap default.project.json ...` + `luau-lsp analyze ../../lib/shared src`).

## Rule

A per-game gate that type-checks game modules MUST either generate the sourcemap with `--absolute` or run
luau-lsp from inside the game directory. Never debug "Unknown require" as a code problem before checking the
CWD the analyzer runs in — and remember step 4's failure blocks steps 5 and 6 from ever running.
