---
okf_version: "0.2"
---

<!-- wiki-memory:start -->
# Memory — the live contract

Auto-generated digest of the most recent conventions, decisions, rules and
development patterns, plus architecture and global patterns — newest first.
The actual files live in the wiki subfolders; follow the links (clickable in /wiki).
Regenerated on every wiki write and on wiki_mark_synced. Generated 2026-12-02T08:07:23.652Z.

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

- [Per-round evidence bundles in design/rounds/](rules/per-round-evidence-bundles-in-design-rounds.md) — Every build/critic round must save before/after screenshots, before/after data (scores, features.json diffs), and before/after logs (gate + … (2026-12-02)
- [Visual fidelity gates must compare against stored refs](rules/visual-fidelity-gates-must-compare-against.md) — When adding graphics/map/life-level features to the city, game and e2e visual tests must check output against the stored reference images in… (2026-12-01)
- [Use native vision directly for visual QA](rules/use-native-vision-directly-for-visual-qa.md) — Always judge screenshots with the agent's own native vision. Never route visual QA through external image-analysis skills or vision agents (… (2026-12-01)
- [Agent must drive a real playtest before claiming done](rules/agent-must-drive-a-real-playtest-before.md) — For game build turns, a first version is not "done" until the agent has personally started a playtest (Studio MCP `start_play`), verified bo… (2026-12-01)
- [Delegate pure-logic modules to parallel workers, write economy-critical failures inline](rules/delegate-pure-logic-modules-to-parallel.md) — Parallel workers landed BusinessLogic (24 tests) and SettlementLogic (20 tests) green, but the MarketLogic worker died silently mid-run (fil… (2026-12-01)
- [Repo game-build workflow: scaffold → game-spec → build-game](rules/repo-game-build-workflow-scaffold-game-spec.md) — When starting a new game in this repo: scaffold via `tools/new-game.ps1 <name>`, then run the `game-spec` skill to convert CONTEXT.md + ADRs… (2026-12-01)
- [Separate API keys for test vs publish](rules/separate-api-keys-for-test-vs-publish.md) — When wiring Roblox Open Cloud for CI/testing, use one key with luau-execution-sessions + assets scopes, and create a **separate** publish-on… (2026-12-01)
- [Gates must fail loudly on zero tests](rules/gates-must-fail-loudly-on-zero-tests.md) — A silent 0-tests-passed gate run is worse than a red gate — it proves nothing. Evidence: the spec runner initially reported green with 0 tes… (2026-12-01)

## Preferences & Conventions

- [Judge screenshots with native vision — no external vision delegation](preferences/judge-screenshots-with-native-vision.md) — PTW's pi agent has NATIVE VISION: screenshots returned from Studio MCP screen_capture (and any image attachment) are visible directly in the… (2026-12-01)
- [~10-14 archetypes for v1 (focused scope over faithful)](preferences/archetypes-v1-focused-scope.md) — Recommendation is option B: ~10-14 archetypes covering day/night + commodity diversity. Rationale: LeonTycoon proved 15 archetypes sustains … (2026-12-01)

## Recent Learnings — development patterns

- [Fillers and block outlines: WorldGenPlan emits the dense city, FillerClear swaps them on purchase](learnings/fillers-and-block-outlines-worldgenplan.md) — Zoomed-out fidelity lives in `WorldGenPlan.plan()`: plots-first composition (90% empty plots + 10% ambience shops, revision 2026-12-01b), V2… (2026-12-02)
- [LeonTycoon campaign baseline](learnings/leontycoon-campaign-baseline.md) — Baseline at campaign start: 11/49 features done, gate green with 145 specs / 0 failed, Rojo↔Studio sync connected. Visual baseline (round-00… (2026-12-02)
- [Studio QA surfaces: setTimeOffset and Play-mode camera limits](learnings/studio-qa-surfaces-settimeoffset-and-play-mode.md) — The game exposes a QA interface `setTimeOffset {value: seconds}` that shifts the real clock; day phase is 09–17h. Useful for forcing dayligh… (2026-12-02)
- [Studio black screenshots = minimized/occluded window](learnings/studio-black-screenshots-minimized-occluded-window.md) — If `screen_capture` in Studio MCP returns all-black 3D frames during Play, first check whether the Studio window is minimized or occluded. R… (2026-12-02)
- [Delegate fan-out failure modes: 429 stream caps, silent no-op runs, trusting builder reports](learnings/delegate-fan-out-failure-modes-429-stream-caps.md) — Four failure modes hit while fan-out-building LeonTycoon round 1→2 (E:\roblox.game), each with a working recovery: (2026-12-02)
- [Studio MCP playtest recipe for LeonTycoon: camera control, QA surface, geometry, gotchas](learnings/studio-mcp-playtest-recipe-for-leontycoon-camera.md) — Studio MCP facts for E:\\roblox.game (LeonTycoon playtesting), learned by the round-00/01/02 loops: (2026-12-02)
- [Building placement registers state before visuals](learnings/building-placement-registers-state-before-visuals.md) — Placement flow historically registered state only; the LTY-23 visual layer was pulled forward from M3 and now builds full archetype models w… (2026-12-02)
- [Internal acceleratable clock for testing](learnings/internal-acceleratable-clock-for-testing.md) — Alongside real-time production behavior, the sim carries an internal acceleratable clock so the full daily loop can be tested in Studio (a d… (2026-12-02)
- [LeonTycoon scaffold maps to tycoon recipe with heavy ADR overrides](learnings/leontycoon-scaffold-maps-to-tycoon.md) — `games/leon-tycoon` uses the management-station tycoon recipe (Retail/Restaurant Tycoon 2 style with NPC customers), but 16 pre-existing ADR… (2026-12-02)
- [Zoomed-out view target locked by mt_01](learnings/zoomed-out-view-target-locked-by-mt-01.md) — The mt_01 reference defines the zoomed-out and 2D render targets: tilted dense city with color-coded block outlines, every lot filled with b… (2026-12-01)
- [MT visual fidelity refs live in docs/reference/visual-refs/monopoly-tycoon](learnings/mt-visual-fidelity-refs-live-in-docs.md) — Monopoly Tycoon fidelity references (14 screenshots) stored at docs/reference/visual-refs/monopoly-tycoon/ (mt_01..mt_14, download sources i… (2026-12-01)
- [QA remotes take table args and return {ok, result}](learnings/qa-remotes-take-table-args-and-return-ok-result.md) — The QA remote API expects table arguments (e.g. `{ value = N }`, bare numbers fail) and returns `{ ok, result }` — extract values from the n… (2026-12-01)
- [Rojo/Studio sync pitfalls: case sensitivity, stale servers, Stylua](learnings/rojo-studio-sync-pitfalls-case.md) — Three sync gotchas hit during bootstrap fixes: (1) folder names on disk (`systems`) may differ in case from what code expects (`Systems`) — … (2026-12-01)
- [Studio screenshot black-viewport gotcha](learnings/studio-screenshot-black-viewport-gotcha.md) — Game state can be fully healthy (camera 5 studs from character, ClockTime 14, health 100, all parts present) yet screenshots show a black 3D… (2026-12-01)
- [ProfileStore yields forever in Studio without API access](learnings/profilestore-yields-forever-in-studio.md) — When Studio Access to API Services is disabled, `ProfileStore:StartSessionAsync` yields indefinitely inside its no-API path — the `SessionCa… (2026-12-01)
- [Rojo plugin needs one manual connect click per Studio session](learnings/rojo-plugin-needs-one-manual-connect.md) — On Windows, the Rojo Studio plugin does not auto-connect on first sync — it requires one manual click in the Plugins → Rojo widget (set port… (2026-12-01)
- [luau-lsp joins Rojo sourcemap paths onto the CWD: per-game gates need rojo sourcemap --absolute](learnings/luau-lsp-joins-rojo-sourcemap-paths.md) — Symptom (2026-12-01)
- [wally ignores [server] and [dev] sections: only dependencies / server-dependencies / dev-dependencies install](learnings/wally-ignores-server-and-dev-sections.md) — Symptom (2026-12-01)
- [Studio MCP pipeline verified end-to-end on LeonTycoon](learnings/studio-mcp-pipeline-verified-end-to-end.md) — The full pipeline (disk build → gate → Rojo-style upload → cloud → Studio session) is proven working: placeId 130801253090344, universe matc… (2026-12-01)
- [Roblox Open Cloud upload workflow: Saved vs published versions](learnings/roblox-open-cloud-upload-workflow-saved.md) — Uploading a build via Open Cloud saves a new version (e.g. version 6) but does NOT make it live to players — the server only runs the new ve… (2026-12-01)

## Architecture

- [File tree](architecture/file-tree.md) — Structural map of the monorepo — top-level layout and per-game anatomy; use wiki concepts for per-area detail. (2026-12-02)

## Global Patterns

- [Persistent async-friendly economy](pages/concepts/persistent-async-friendly-economy.md) — Real-time 1:1 quietly settles that this is a persistent, async game: retention pacing is native and no artificial speed-up monetization is n… (2026-12-01)
- [Bootstrap gates A–E for Roblox toolchain](pages/concepts/bootstrap-gates-a-e-for-roblox-toolchain.md) — Human-in-the-loop checkpoints required before the Roblox pipeline is fully wired: (A) Studio sign-in, (B) enable Studio as MCP server via As… (2026-12-01)

<!-- wiki-memory:end -->
