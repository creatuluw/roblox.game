---
okf_version: "0.2"
---

<!-- wiki-memory:start -->
# Memory — the live contract

Auto-generated digest of the most recent conventions, decisions, rules and
development patterns, plus architecture and global patterns — newest first.
The actual files live in the wiki subfolders; follow the links (clickable in /wiki).
Regenerated on every wiki write and on wiki_mark_synced. Generated 2026-12-03T12:37:39.716Z.

## Recent Decisions

- [LeonTycoon: plots-first world, ~10% permanent NPC buildings](decisions/leontycoon-plots-first-npc-buildings.md) — Plots-first city with 10% NPC buildings (2026-12-02)
- [ADR-006: permit gate is a per-business chain](decisions/adr-006-permit-gate-per-business-chain.md) — Locked: business slot N+1 unlocks only after business N posts 3 consecutive profitable real-time days (net settlement, ADR-005) — each busin… (2026-12-01)
- [Monetization direction for v1: cosmetics-only](decisions/monetization-direction-for-v1-cosmetics-only.md) — Recommendation on the table: Option A (cosmetics-only) for v1. Gameplay-adjacent boosts (C) conflict with ADR-008's NPC-only deterministic d… (2026-12-01)
- [ADR-012: Onboarding starter economics](decisions/adr-012-onboarding-starter-economics.md) — Locked: players start with a free low-prestige district slab, a free first business drawn from a starter set, and a cash cushion. A budget/a… (2026-12-01)
- [ADR-011: focused v1 archetype catalog, config-driven](decisions/adr-011-focused-v1-archetype-catalog-config-driven.md) — Locked ~10–14 archetypes for v1 covering day/night and commodity diversity; era progression deferred. Archetype data (commodities, operating… (2026-12-01)
- [ADR-009: Pooled demand ledger + cosmetic citizen pool](decisions/adr-009-pooled-demand-ledger-cosmetic-citizen-pool.md) — Major architecture decision locked: a pooled demand ledger engine plus a cosmetic citizen pool for MT-style crowd feel. Budget caps: ≤400 pe… (2026-12-01)
- [ADR-008: NPC citizens are the sole revenue source](decisions/adr-008-npc-citizens-are-the-sole-revenue-source.md) — NPC citizens are the only source of revenue in the game economy. Players are ambience/spectacle, never part of the ledger. This is a locked … (2026-12-01)
- [ADR-002 fairness constraint constrains demand model to NPC-only](decisions/adr-002-fairness-constrains-demand-to-npc-only.md) — ADR-002 (offline yields = in-session yields) rules out players-as-customers revenue (option B). Demand engine must be simulated NPC citizens… (2026-12-01)
- [ADR-007: streak reset + declining state + whole-player insolvency](decisions/adr-007-streak-reset-declining-insolvency.md) — Locked design decisions: hard reset on a loss day (no decay of winning streaks), declining businesses decay instead of being evicted, and fo… (2026-12-01)
- [ADR-004: Hybrid land acquisition (instant buy + auctions)](decisions/adr-004-hybrid-land-acquisition.md) — Regular slabs are purchased instantly at list price with prestige-tiered pricing; public auctions are reserved for premium/contested land. L… (2026-12-01)
- [ADR-003: persistent shared city, 100 players max](decisions/adr-003-persistent-shared-city-100-players-max.md) — Locked architecture: one persistent shared city supporting up to 100 players per server, MT-faithful cutthroat direction. World state lives … (2026-12-01)
- [Per-player persistent city for v1 (pending lock)](decisions/per-player-persistent-city-for-v1-pending-lock.md) — Superseded: the per-player private city was the interim recommendation before the user locked the persistent shared city (ADR-003). Shared-c… (2026-12-01)
- [ADR-002: Deterministic offline simulation](decisions/adr-002-deterministic-offline-simulation.md) — City simulation is fully deterministic and seed-replayable; offline time is settled server-authoritatively on rejoin via chunked catch-up ti… (2026-12-01)
- [Real-time 1:1 time model (ADR-001)](decisions/real-time-1-1-time-model-adr-001.md) — The game clock runs 1:1 with real time: one game day = 24 real hours. Consequences locked into `docs/adr/0001-time-model-real-time.md`: the … (2026-12-01)
- [Multi-game monorepo managed by moonrepo (moon)](decisions/multi-game-monorepo-managed-by-moonrepo-moon.md) — moonrepo (moon 2.6.8) as the monorepo manager: games as sibling projects with per-project moon.yml tasks, affected-graph CI via `moon ci`, s… (2026-12-01)

## Active Rules

- [Parallel streams only on disjoint file sets, capped at 2](rules/parallel-streams-on-disjoint-file-sets-capped-2.md) — M2 builders and round-4 visual fixes can fire simultaneously post-verdict because their file sets are disjoint; parallelism is capped at 2 s… (2026-12-02)
- [No game-tree edits while a rojo live-sync playtest is running](rules/no-game-tree-edits-while-rojo-sync-playtest.md) — rojo live-syncs edits into a running playtest session, which would poison the critic's evidence mid-run. Rule: when a critic playtest (e.g. … (2026-12-02)
- [Per-round evidence bundles in design/rounds/](rules/per-round-evidence-bundles-in-design-rounds.md) — Every build/critic round must save before/after screenshots, before/after data (scores, features.json diffs), and before/after logs (gate + … (2026-12-02)
- [Visual fidelity gates must compare against stored refs](rules/visual-fidelity-gates-must-compare-against.md) — When adding graphics/map/life-level features to the city, game and e2e visual tests must check output against the stored reference images in… (2026-12-01)
- [Use native vision directly for visual QA](rules/use-native-vision-directly-for-visual-qa.md) — Always judge screenshots with the agent's own native vision. Never route visual QA through external image-analysis skills or vision agents (… (2026-12-01)
- [Agent must drive a real playtest before claiming done](rules/agent-must-drive-a-real-playtest-before.md) — For game build turns, a first version is not "done" until the agent has personally started a playtest (Studio MCP `start_play`), verified bo… (2026-12-01)
- [Delegate pure-logic modules to parallel workers, write economy-critical failures inline](rules/delegate-pure-logic-modules-to-parallel.md) — Parallel workers landed BusinessLogic (24 tests) and SettlementLogic (20 tests) green, but the MarketLogic worker died silently mid-run (fil… (2026-12-01)
- [Repo game-build workflow: scaffold → game-spec → build-game](rules/repo-game-build-workflow-scaffold-game-spec.md) — When starting a new game in this repo: scaffold via `tools/new-game.ps1 <name>`, then run the `game-spec` skill to convert CONTEXT.md + ADRs… (2026-12-01)
- [Separate API keys for test vs publish](rules/separate-api-keys-for-test-vs-publish.md) — When wiring Roblox Open Cloud for CI/testing, use one key with luau-execution-sessions + assets scopes, and create a **separate** publish-on… (2026-12-01)
- [Gates must fail loudly on zero tests](rules/gates-must-fail-loudly-on-zero-tests.md) — A silent 0-tests-passed gate run is worse than a red gate — it proves nothing. Evidence: the spec runner initially reported green with 0 tes… (2026-12-01)

## Preferences & Conventions

- [Signage technology switch to BillboardGui](preferences/signage-technology-switch-to-billboardgui.md) — Name signs should use BillboardGui rather than surface/legacy signage — they render crisp at any distance, matching MT's always-readable nam… (2026-12-03)
- [Judge screenshots with native vision — no external vision delegation](preferences/judge-screenshots-with-native-vision.md) — PTW's pi agent has NATIVE VISION: screenshots returned from Studio MCP screen_capture (and any image attachment) are visible directly in the… (2026-12-01)
- [~10-14 archetypes for v1 (focused scope over faithful)](preferences/archetypes-v1-focused-scope.md) — Recommendation is option B: ~10-14 archetypes covering day/night + commodity diversity. Rationale: LeonTycoon proved 15 archetypes sustains … (2026-12-01)

## Recent Learnings — development patterns

- [Vision fallback chain for critic captures](learnings/vision-fallback-chain-for-critic-captures.md) — When the vision-agent attachment channel goes down, `pi -p` works as a vision fallback. Separately, OS-level clicks can steal window focus f… (2026-12-03)
- [Studio CLI relaunch command for place sync](learnings/studio-cli-relaunch-command-for-place-sync.md) — The worker channel documented a reliable way to restart/relaunch Studio for place edits: `--task EditPlace --placeId ...`. This solves the r… (2026-12-03)
- [Connect server-sync listener after the handler exists](learnings/connect-server-sync-listener-after-handler-exists.md) — Client UI modules must connect their server-sync OnClientEvent listener last — the server fires the first sync during boot, before the modul… (2026-12-03)
- [Byte-exact Studio sync without Rojo: hash-diff, then codemode bash → execute_luau Source writes](learnings/byte-exact-studio-sync-without-rojo-hash-diff.md) — Byte-exact Studio sync without Rojo (Rojo plugin "connected but not patching") (2026-12-03)
- [execute_luau has PluginSecurity: direct Script.Source writes bypass the Rojo widget](learnings/execute-luau-pluginsecurity-blocks-script-writes.md) — The Assistant's execute_luau can write `Script.Source` directly with PluginSecurity, enabling a fully programmatic sync path that bypasses t… (2026-12-02)
- [Two rojo.exe serve PIDs can be one logical server (rokit shim + child)](learnings/two-rojo-serve-pids-can-be-one-logical-server.md) — Two racing rojo.exe processes on port 34872 turned out to be the rokit shim and its child — one logical server. Also: git-bash eats `/PID` f… (2026-12-02)
- [Rojo stale-sync failure mode: plugin reconnect persists stale place](learnings/rojo-stale-sync-plugin-reconnect-persists-stale.md) — When Studio is reopened mid-round (here at 11:46) its Rojo plugin can show as connected while the place is actually frozen at an old checkpo… (2026-12-02)
- [Rojo plugin 'Edit tree is stale' disconnect](learnings/rojo-plugin-edit-tree-is-stale-disconnect.md) — During long sessions the Rojo plugin can disconnect with an 'Edit tree is stale' error mid-task. When this happens, do NOT chase computer-us… (2026-12-02)
- [M2 wave order fixed: permits → auctions → offline → campaigns → leaderboards → advisor/hardening](learnings/m2-wave-order-fixed-permits-auctions-offline.md) — Wave M2 was frozen into a 6-piece sequential battle plan mapped to files and ADRs (001/002/004/005/006/007/009/015/016), with acceptance cri… (2026-12-02)
- [Stray Windows-reserved nul file blocks git](learnings/stray-windows-reserved-nul-file-blocks-git.md) — A builder can emit a file literally named `nul`, a Windows reserved name that git cannot stage/commit normally, blocking commits. Remove it … (2026-12-02)
- [supervise() rate limiter starved night restage](learnings/supervise-rate-limiter-starved-night-restage.md) — The CityLife `supervise()` rate limiter throttled even phase changes, so the night restage never fired. Phase changes now restage instantly … (2026-12-02)
- [Business.place ignored blockId entirely](learnings/business-place-ignored-blockid-entirely.md) — Passing `blockId=B44` to `Business.place` silently fell through to auto-pick because the function never read `blockId`. Now resolves the nam… (2026-12-02)
- [Fillers and block outlines: WorldGenPlan emits the dense city, FillerClear swaps them on purchase](learnings/fillers-and-block-outlines-worldgenplan.md) — Zoomed-out fidelity lives in `WorldGenPlan.plan()`: plots-first composition (90% empty plots + 10% ambience shops, revision 2026-12-01b), V2… (2026-12-02)
- [LeonTycoon campaign baseline](learnings/leontycoon-campaign-baseline.md) — Baseline at campaign start: 11/49 features done, gate green with 145 specs / 0 failed, Rojo↔Studio sync connected. Visual baseline (round-00… (2026-12-02)
- [Studio QA surfaces: setTimeOffset and Play-mode camera limits](learnings/studio-qa-surfaces-settimeoffset-and-play-mode.md) — The game exposes a QA interface `setTimeOffset {value: seconds}` that shifts the real clock; day phase is 09–17h. Useful for forcing dayligh… (2026-12-02)
- [Studio black screenshots = minimized/occluded window](learnings/studio-black-screenshots-minimized-occluded-window.md) — If `screen_capture` in Studio MCP returns all-black 3D frames during Play, first check whether the Studio window is minimized or occluded. R… (2026-12-02)
- [Delegate fan-out failure modes: 429 stream caps, silent no-op runs, trusting builder reports](learnings/delegate-fan-out-failure-modes-429-stream-caps.md) — Four failure modes hit while fan-out-building LeonTycoon round 1→2 (E:\roblox.game), each with a working recovery: (2026-12-02)
- [Studio MCP playtest recipe for LeonTycoon: camera control, QA surface, geometry, gotchas](learnings/studio-mcp-playtest-recipe-for-leontycoon-camera.md) — Studio MCP facts for E:\\roblox.game (LeonTycoon playtesting), learned by the round-00/01/02 loops: (2026-12-02)
- [Building placement registers state before visuals](learnings/building-placement-registers-state-before-visuals.md) — Placement flow historically registered state only; the LTY-23 visual layer was pulled forward from M3 and now builds full archetype models w… (2026-12-02)
- [Internal acceleratable clock for testing](learnings/internal-acceleratable-clock-for-testing.md) — Alongside real-time production behavior, the sim carries an internal acceleratable clock so the full daily loop can be tested in Studio (a d… (2026-12-02)

## Architecture

- [File tree](architecture/file-tree.md) — Structural map of the monorepo — top-level layout and per-game anatomy; use wiki concepts for per-area detail. (2026-12-02)

## Global Patterns

- [Persistent async-friendly economy](pages/concepts/persistent-async-friendly-economy.md) — Real-time 1:1 quietly settles that this is a persistent, async game: retention pacing is native and no artificial speed-up monetization is n… (2026-12-01)
- [Bootstrap gates A–E for Roblox toolchain](pages/concepts/bootstrap-gates-a-e-for-roblox-toolchain.md) — Human-in-the-loop checkpoints required before the Roblox pipeline is fully wired: (A) Studio sign-in, (B) enable Studio as MCP server via As… (2026-12-01)

<!-- wiki-memory:end -->
