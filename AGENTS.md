# AGENTS.md — canonical agent rules for this Roblox monorepo

This file is the master prompt for any coding agent working here (pi, Claude Code, Codex, ...).
Read it fully before touching code. Stable by design — it anchors prompt caching.

## What this repo is

A **multi-game Roblox monorepo** managed by [moon](https://moonrepo.dev): several games live in
`games/<name>/`, sharing one strict-Luau library (`lib/shared/`), one pinned toolchain
(`rokit.toml`), one gate (`tools/check.cmd <game>`), and one Roblox account (each game is its
own experience; per-game ids in `games/<name>/game.json`). Code lives on disk and syncs into
Roblox Studio via Rojo. Full stack rationale: `docs/research/roblox-agent-stack.md`.

## THE GATE — definition of done (per game)

After EVERY `.luau` edit in a game or in `lib/shared`, run that game's gate:

```
tools\check.cmd starter
moon run starter:check        # same thing, with moon caching + affected tracking
```

Steps: wally → selene lint (lib + game) → stylua → rojo sourcemap → luau-lsp strict analyze
→ rojo build → Lune headless tests. **Non-zero exit = not done.** Never claim a feature is
complete while the gate is red, and never relax a check to make it pass.

`lib/shared` changes affect EVERY game — when in doubt, gate every game
(`moon run :check` runs all).

## New game workflow

```
powershell -File tools\new-game.ps1 candy-tycoon
tools\check.cmd candy-tycoon      # gate the fresh scaffold
```

Then give it a real pitch in `games/candy-tycoon/design/GAME_SPEC.md` (use the `game-spec`
skill / `/grill-docs`). moon auto-discovers the new project — no config edits needed.

## Evidence rule

"Done" requires evidence attached in your report or commit message: gate output, test counts,
and — for anything visual or gameplay-visible — a Studio playtest screenshot judged against
the game's `art/refs/` reference images by a fresh vision pass (never by the author alone).
No evidence, no done.

## Luau rules

- `--!strict` at the top of every new file; fix type errors, never add `any` to silence them.
- Check the real docs before using any API you are not certain about: Studio MCP `http_get`
  (Roblox docs only) or https://create.roblox.com/docs/llms.txt. Models write deprecated
  Roblox calls confidently — verify.
- Formatting is StyLua's job (tabs): run `stylua <paths>` only after a failed `--check`,
  and let the gate confirm.
- Code shared by two or more games belongs in `lib/shared/` (mounted as
  ReplicatedStorage.Shared in every game). Game-only code stays in `games/<name>/src/shared/`.
- Specs (`games/<game>/tests/*.spec.luau`) receive `(t, m)`: `t:test(name, fn)` plus module
  maps `m["shared/<name>"]` (lib) and `m["game/<name>"]` (game-local). NEVER call `require`
  in a spec — Lune cannot inject it into loaded chunks. Module filenames must not contain dots.
  Engine-dependent logic (game:GetService, Players, ...) is not Lune-testable: test it in
  Studio playtests or cloud tests instead.

## Studio / Rojo rules

- One writer per script: never edit the same synced script from MCP `multi_edit` and disk at
  once. Disk is the source of truth for code.
- One Studio window per game's place. `list_roblox_studios` names windows — pick the right
  game before playtesting. Playtests serialize; keep the window visible (minimized = black
  screenshots).
- `build/<game>/dev.rbxlx` is a throwaway build artifact. The real place lives in Studio
  (saved as `games/<game>/place.rbxlx` once created — gitignored). NEVER `rojo build -o`
  over the real place: it erases Studio-made content.
- Studio's MCP has known bugs (execute_luau sandbox, stale reads before multi_edit,
  disconnects): see the `roblox-agent-studio` skill before debugging weirdness.

## Security rules (non-negotiable)

- Never trust the client. All state mutations, currency, purchases and damage are
  server-authoritative. Validate every RemoteEvent/RemoteFunction argument (type, range,
  rate-limit) on the server.
- Player data goes through ProfileStore (session locking) — never raw DataStore calls.
- Free models from the Creator Store MUST be scanned for backdoor scripts before insertion
  (Studio MCP `script_grep` for loadstring/require-by-id/getfenv/purchase prompts) and
  stripped of scripts they don't need. Note the license in the game's `assets/CREDITS.md`.
- Open Cloud keys come from env vars (`ROBLOX_API_KEY`), never printed, never committed.
  Live publishing (`-Type Published -Yes`) requires the human's explicit go-ahead in that
  conversation.

## Repo map

| Path | What |
|---|---|
| `.moon/` | moon workspace config (the monorepo manager) |
| `games/<name>/` | One game: `default.project.json` (Rojo), `moon.yml` (tasks), `game.json` (universe/place ids), `src/`, `tests/`, `design/`, `art/refs/`, `assets/`, `wally.toml` |
| `lib/shared/` | Luau modules shared by every game (mounted as ReplicatedStorage.Shared) |
| `tools/check.cmd` | THE per-game gate: `tools\check.cmd <game>` |
| `tools/build.cmd` | Per-game dev build |
| `tools/test.luau` | Per-game Lune spec runner |
| `tools/cloud.ps1` | Per-game Open Cloud publish/run (reads `game.json`; keys from env) |
| `tools/new-game.ps1` | Scaffold a new game (copies starter, rewrites identity) |
| `tools/studio-mcp.cmd` | Newest-version Studio MCP launcher (used by .pi/mcp.json) |
| `tools/rbx_check.py` / `rbx_cloud.py` | m4bwav check-report + Open Cloud CLIs |
| `tools/kit-scripts/` | Vendored roblox-agent-kit scripts (game-plan, rbx-new, refimage, MCP launchers) |
| `tools/defs/` | luau-lsp Roblox type definitions (never lint/format) |
| `docs/research/` | Why this stack exists |
| `docs/reference/procedures.md` | Deep CI/publish playbook (ShipCheck, merge_place, key scopes) |
| `rokit.toml` | Toolchain pins (Rokit resolves it from any subdir — walk-up works) |

## Skills available

Agent skills are installed user-level: `roblox-kit` (index of 41 kit skills: game-spec,
build-game, studio-mcp, open-cloud, Luau patterns, networking, security, data, GUI, ...),
`roblox-agent-*` (Studio safety, project layout, checks, cloud, workflow). Load them when the
task matches — start from `roblox-kit`.

## Workflow conventions

- New game or big system: run the `game-spec` skill first (interview → design/ files), then
  build feature-by-feature per `design/features.json` (the `build-game` skill) with the
  evidence rule.
- Every feature: implement → gate green → playtest → screenshot judged → commit with evidence.
- Revisions to finished features go through a spec note in the game's `design/DECISIONS.md`
  and get re-verified.
- Record every non-obvious gotcha in the project wiki (docs/wiki/) so later sessions are faster.
