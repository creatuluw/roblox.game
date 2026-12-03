---
type: System Overview
title: Overview
description: What this project contains and its structure.
timestamp: "2026-12-03T14:52:21.225Z"
---

# Overview

**roblox.game** is a multi-game Roblox monorepo managed by [moon](https://moonrepo.dev) (moon 2.6.8). It currently holds three games — `games/starter`, `games/example-arena`, and `games/leon-tycoon` — sharing one strict-Luau library (`lib/shared/`), one pinned toolchain (`rokit.toml`: rojo, selene, stylua, luau-lsp, lune, wally), and one per-game quality gate (`tools/check.cmd <game>` / `moon run <game>:check`). Code lives on disk and syncs into Roblox Studio via Rojo.

The current build effort is **LeonTycoon** (`games/leon-tycoon`), a Monopoly-Tycoon-style persistent shared-city tycoon: 16 locked decisions in `docs/adr/0001–0016` (grill-docs interview in `CONTEXT.md`), ground-truth research in `docs/research/`, visual fidelity refs in `docs/reference/visual-refs/monopoly-tycoon/`. Its M1 core loop (place → staff → settle → ledger) is playable and playtest-verified, with a city life layer (LTY-24: sidewalks, 120 NPC citizens, cars, buses), day/night lighting (LTY-25), V2 streetscape worldgen (LTY-26: lane paint, crosswalks, park trees, street names, docks), the plots-first world + round-03/05 aerial passes (plots-first composition per DECISIONS revision 2026-12-01b — implemented in WorldGenPlan, per-slab roof dressing, landmark skyline, horizon ring), and wave M3 (FTUE seven-step machine, Juice feedback, Cosmetics per ADR-013, PerfGuard fps ladder, StreamingEnabled) landed on top; round-04/06 fidelity passes covered typography, two-band walls/signage, market price elasticity (loss days reachable) and streak-chip truth, with the custom golden-hour tint disabled per user decision; round-07/08 added the aerial capture pack (capture-ready QA markers, Theme.cardFits capture aids, Camera.spec pose contract), a moving RailSystem consist, 44 WorldGen street lamps + a lifted night-lighting floor, LifePlan pose beats/reservations with night citizen clustering, and the BillboardGui signage switch (WorldGenPlan is now ~216 KB — over Roblox's 200k-char `Script.Source` cap, so it must be split on disk before it can sync into Studio). Build state is tracked in `games/leon-tycoon/design/PROGRESS.md` and `features.json` (49 features, 14 done), with visual-fidelity rounds and evidence bundles under `design/rounds/`.

Layout:

- `games/<name>/` — one game each: `default.project.json` (Rojo), `moon.yml` (tasks), `game.json` (universe/place ids for the one-account Open Cloud setup), `src/` (client/server Luau), `tests/` (Lune specs), `design/`, `art/refs/`, `wally.toml`.
- `lib/shared/` — Luau modules shared by every game, mounted as ReplicatedStorage.Shared via Rojo `$path`.
- `tools/` — the gate and cloud tooling: `check.cmd`, `build.cmd`, `cloud.ps1`, `new-game.ps1`, `test.luau`, `rbx_check.py` / `rbx_cloud.py`, vendored `kit-scripts/`, luau-lsp `defs/`.
- `docs/adr/` — the locked ADR-001…016 set for the city-tycoon design; `docs/research/` holds the Monopoly-Tycoon ground-truth research and the agent-stack report; `docs/reference/visual-refs/` holds the Monopoly Tycoon fidelity screenshot set; `CONTEXT.md` is the grill-docs interview (glossary + open questions).
- `docs/wiki/` — this OKF knowledge bundle, the authoritative map of the codebase.

Agent working state lives in `.pi/todos/` (ephemeral). `.env` holds API keys (never committed or wiki-tracked; excluded via `.wiki_ignore`). The wiki is updated on every sync: when structure changes, `overview.md` and the `architecture/file-tree` concept are regenerated; design decisions land as ADR decision concepts with `resource:` links into `docs/adr/`.
