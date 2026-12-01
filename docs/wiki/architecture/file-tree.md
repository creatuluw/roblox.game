---
type: Artifact
title: File tree
description: Structural map of the monorepo — top-level layout and per-game anatomy; use wiki concepts for per-area detail.
timestamp: "2026-12-01T18:58:34.234Z"
---

# File tree — structural map (2026-12-01)

Represents the multi-game monorepo. Full per-file listings change too fast to track here — this captures the stable structure; use `wiki_search` for area detail.

```
.
├── .moon/                      # moon workspace config (workspace.yml, cache/)
├── .wiki_ignore                # Wiki staleness exclusions (wiki itself, build/, .env, ...)
├── .env                        # API keys (ROBLOX_API_KEY...) — never committed or wiki-tracked
├── AGENTS.md                   # Canonical agent rules: the gate, Luau rules, security rules
├── CONTEXT.md                  # grill-docs interview: city-tycoon glossary + open questions
├── roblox.yml                  # Agent-kit project manifest
├── rokit.toml                  # Pinned toolchain (rojo, selene, stylua, luau-lsp, lune, wally)
├── selene.toml / stylua.toml   # Lint + format config (shared by all games)
├── docs/
│   ├── adr/                    # ADR-0001…0012 — locked city-tycoon design decisions
│   ├── research/               # monopoly-tycoon-city-tycoon-research.md, roblox-agent-stack.md
│   └── wiki/                   # This OKF knowledge bundle (authoritative project map)
├── games/
│   ├── starter/                # First game — starter scaffold + shared-lib integration tests
│   │   ├── default.project.json  # Rojo mapping (src → game, lib/shared → ReplicatedStorage.Shared)
│   │   ├── moon.yml            # check/build/test/serve/cloud tasks → tools/ scripts
│   │   ├── game.json           # universeId/placeId/testPlaceId (one Roblox account)
│   │   ├── src/                # client/ + server/ Luau
│   │   ├── tests/              # Lune spec runner tests (*.spec.luau, receive (t, m))
│   │   ├── design/GAME_SPEC.md # Game pitch/spec
│   │   ├── art/refs/           # Reference images for vision judging
│   │   └── wally.toml          # Per-game package deps
│   └── example-arena/          # Second game — same anatomy as starter
├── lib/
│   └── shared/                 # Strict-Luau modules shared by every game (format.luau, ...)
├── build/                      # Throwaway dev builds (dev.rbxlx) — gitignored artifact
└── tools/
    ├── check.cmd               # THE per-game gate: selene → stylua → luau-lsp → rojo build → Lune tests
    ├── build.cmd               # Per-game dev build (rojo build)
    ├── cloud.ps1               # Open Cloud publish/run per game (reads game.json, keys from env)
    ├── new-game.ps1            # Scaffold a new game (copies starter, rewrites identity)
    ├── test.luau               # Lune spec runner
    ├── engine_smoke.luau       # Engine smoke test
    ├── rbx_check.py / rbx_cloud.py  # m4bwav check-report + Open Cloud CLIs
    ├── studio-mcp.cmd          # Studio MCP launcher wrapper (resolves StudioMCP.exe)
    ├── link-skills.ps1         # Kit skill linker
    ├── kit-scripts/            # Vendored roblox-agent-kit scripts
    └── defs/                   # luau-lsp Roblox type definitions (never lint/format)
```
