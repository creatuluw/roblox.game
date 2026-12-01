---
type: System Overview
title: Overview
description: What this project contains and its structure.
timestamp: "2026-12-01T18:58:34.234Z"
---

# Overview

**roblox.game** is a multi-game Roblox monorepo managed by [moon](https://moonrepo.dev) (moon 2.6.8). It currently holds two games — `games/starter` and `games/example-arena` — sharing one strict-Luau library (`lib/shared/`), one pinned toolchain (`rokit.toml`: rojo, selene, stylua, luau-lsp, lune, wally), and one per-game quality gate (`tools/check.cmd <game>` / `moon run <game>:check`). Code lives on disk and syncs into Roblox Studio via Rojo. The current design effort is a **Monopoly-Tycoon-style persistent shared-city tycoon**, with the design interview (`CONTEXT.md`) and its locked decisions in `docs/adr/0001–0012`.

Layout:

- `games/<name>/` — one game each: `default.project.json` (Rojo), `moon.yml` (tasks), `game.json` (universe/place ids for the one-account Open Cloud setup), `src/` (client/server Luau), `tests/` (Lune specs), `design/`, `art/refs/`, `wally.toml`.
- `lib/shared/` — Luau modules shared by every game, mounted as ReplicatedStorage.Shared via Rojo `$path`.
- `tools/` — the gate and cloud tooling: `check.cmd`, `build.cmd`, `cloud.ps1`, `new-game.ps1`, `test.luau`, `rbx_check.py` / `rbx_cloud.py`, vendored `kit-scripts/`, luau-lsp `defs/`.
- `docs/adr/` — the locked ADR-001…012 set for the city-tycoon design; `docs/research/` holds the Monopoly-Tycoon ground-truth research and the agent-stack report; `CONTEXT.md` is the grill-docs interview (glossary + open questions).
- `docs/wiki/` — this OKF knowledge bundle, the authoritative map of the codebase.

Agent working state lives in `.pi/todos/` (ephemeral). `.env` holds API keys (never committed or wiki-tracked; excluded via `.wiki_ignore`). The wiki is updated on every sync: when structure changes, `overview.md` and the `architecture/file-tree` concept are regenerated; design decisions land as ADR decision concepts with `resource:` links into `docs/adr/`.
