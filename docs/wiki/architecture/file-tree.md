---
type: Artifact
title: File tree
description: Structural map of the monorepo — top-level layout and per-game anatomy; use wiki concepts for per-area detail.
resource: .moon/workspace.yml
timestamp: "2026-12-03T14:52:21.225Z"
---

# File tree — structural map (2026-12-02)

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
│   ├── adr/                    # ADR-0001…0016 — locked city-tycoon design decisions
│   ├── reference/visual-refs/  # Monopoly Tycoon fidelity screenshots (mt_01…mt_14) + manifest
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
│   ├── example-arena/          # Second game — same anatomy as starter
│   └── leon-tycoon/            # Current build — MT-style shared-city tycoon (M1 playable +
│       │                       #   city life LTY-24, day/night lighting LTY-25, V2 streetscape LTY-26)
│       ├── … starter anatomy (default.project.json, moon.yml, game.json, src/, tests/)
│       │                       #   src/server/systems: WorldGen, CitySystem, CityLife, Buildings,
│       │                       #   Business, Staff, Settlement, Data, FillerClear, Plaza,
│       │                       #   Lighting, Audio, Analytics, QACommands, CityStore,
│       │                       #   Auction, Cosmetics, FTUE, Leaderboard, Rail (moving
│       │                       #   rail consist, round-08)
│       │                       #   src/shared: WorldGenPlan + WorldGenPlanData (split for the 200k Source cap),
        #   PerfBudget (§13 budget numbers), CityLogic, ClockLogic, BuildingKit,
│       │                       #   LifePlan, MarketLogic, SettlementLogic, BusinessLogic,
│       │                       #   Catalog, CityStoreLogic, Net, QACommandSet, AdvisorLogic,
│       │                       #   LeaderboardLogic, ManageViewModel, MapViewModel,
│       │                       #   CosmeticsLogic, FtueModel, JuicePlan, Products
│       │                       #   src/client: init.client, input/{CameraRig,InputMap},
│       │                       #   life/LifeView, ui/{CityMap,Hud,LeaderboardPanel,
│       │                       #   ManagePanel,SettingsPanel,Theme,CosmeticsPanel},
│       │                       #   ftue/FtueController, juice/{Juice,JuiceClient},
│       │                       #   perf/{PerfGuard,PerfGuardBoot}
│       ├── design/             # GAME_SPEC.md, features.json (49 features, 14 done),
│       │                       #   DECISIONS.md (ADR→spec overrides + revision 2026-12-01b),
│       │                       #   PROGRESS.md (build log); design/rounds/ = critic's
│       │                       #   session-local review rounds (wiki-ignored, do not document)
│       └── Packages/           # Vendored wally deps (Janitor, Promise, Signal; _Index/) — wiki-ignored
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
