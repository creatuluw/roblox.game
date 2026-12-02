---
type: Rule
title: "Repo game-build workflow: scaffold → game-spec → build-game"
description: "When starting a new game in this repo: scaffold via `tools/new-game.ps1 <name>`, then run the `game-spec` skill to convert CONTEXT.md + ADRs into `design/GAME_S"
tags: [workflow, build-game]
timestamp: "2026-12-01T19:08:05.709Z"
---

# Repo game-build workflow: scaffold → game-spec → build-game

When starting a new game in this repo: scaffold via `tools/new-game.ps1 <name>`, then run the `game-spec` skill to convert CONTEXT.md + ADRs into `design/GAME_SPEC.md` + `design/features.json`, then implement feature-by-feature with `build-game`.

Evidence: this workflow was cited as the canonical next steps after design freeze; build-game requires gate-green + screenshot evidence per feature.
