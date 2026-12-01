---
okf_version: "0.2"
---

<!-- wiki-memory:start -->
# Memory — the live contract

Auto-generated digest of the most recent conventions, decisions, rules and
development patterns, plus architecture and global patterns — newest first.
The actual files live in the wiki subfolders; follow the links (clickable in /wiki).
Regenerated on every wiki write and on wiki_mark_synced. Generated 2026-12-01T22:27:51.794Z.

## Recent Decisions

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
- [Roblox agent stack chosen around roblox-agent-kit on Windows](decisions/roblox-agent-stack-chosen-agent-kit-windows.md) — Selected **`roblox-agent-kit` (JashanMaan28)** as the primary pipeline — the only full kit tested on Windows 11 (41 skills, `build-game` pit… (2026-12-01)

## Active Rules

- [Use native vision directly for visual QA](rules/use-native-vision-directly-for-visual-qa.md) — Always judge screenshots with the agent's own native vision. Never route visual QA through external image-analysis skills or vision agents (… (2026-12-01)
- [Agent must drive a real playtest before claiming done](rules/agent-must-drive-a-real-playtest-before-claiming-done.md) — For game build turns, a first version is not "done" until the agent has personally started a playtest (Studio MCP `start_play`), verified bo… (2026-12-01)
- [Delegate pure-logic modules to parallel workers, write economy-critical failures inline](rules/delegate-pure-logic-modules-to-parallel-workers-write-econom.md) — Parallel workers landed BusinessLogic (24 tests) and SettlementLogic (20 tests) green, but the MarketLogic worker died silently mid-run (fil… (2026-12-01)
- [Repo game-build workflow: scaffold → game-spec → build-game](rules/repo-game-build-workflow-scaffold-game-spec-build-game.md) — When starting a new game in this repo: scaffold via `tools/new-game.ps1 <name>`, then run the `game-spec` skill to convert CONTEXT.md + ADRs… (2026-12-01)
- [Separate API keys for test vs publish](rules/separate-api-keys-for-test-vs-publish.md) — When wiring Roblox Open Cloud for CI/testing, use one key with luau-execution-sessions + assets scopes, and create a **separate** publish-on… (2026-12-01)
- [Gates must fail loudly on zero tests](rules/gates-must-fail-loudly-on-zero-tests.md) — A silent 0-tests-passed gate run is worse than a red gate — it proves nothing. Evidence: the spec runner initially reported green with 0 tes… (2026-12-01)

## Preferences & Conventions

- [Judge screenshots with native vision — no external vision delegation](preferences/judge-screenshots-with-native-vision-no-external-vision-dele.md) — PTW's pi agent has NATIVE VISION: screenshots returned from Studio MCP screen_capture (and any image attachment) are visible directly in the… (2026-12-01)
- [~10-14 archetypes for v1 (focused scope over faithful)](preferences/archetypes-v1-focused-scope.md) — Recommendation is option B: ~10-14 archetypes covering day/night + commodity diversity. Rationale: LeonTycoon proved 15 archetypes sustains … (2026-12-01)

## Recent Learnings — development patterns

- [Fillers and block outlines: WorldGenPlan emits the dense city, FillerClear swaps them on purchase](learnings/fillers-and-block-outlines-worldgenplan-emits-the-dense-city.md) — Zoomed-out fidelity (MT reference look) is produced by **two pure-plan additions** in `WorldGenPlan.plan()`, not by new server systems: (2026-12-01)
- [MT visual fidelity refs live in docs/reference/visual-refs/monopoly-tycoon](learnings/mt-visual-fidelity-refs-live-in-docs-reference-visual-refs-m.md) — Monopoly Tycoon fidelity references (14 screenshots) stored at docs/reference/visual-refs/monopoly-tycoon/ (mt_01..mt_14, download sources i… (2026-12-01)
- [Building placement registers state before visuals](learnings/building-placement-registers-state-before-visuals.md) — Placement flow historically registered state only; the building kit visual/interaction layer (LTY-23) was queued for M3, leaving placed buil… (2026-12-01)
- [QA remotes take table args and return {ok, result}](learnings/qa-remotes-take-table-args-and-return-ok-result.md) — The QA remote API expects table arguments (e.g. `{ value = N }`, bare numbers fail) and returns `{ ok, result }` — extract values from the n… (2026-12-01)
- [Rojo/Studio sync pitfalls: case sensitivity, stale servers, Stylua](learnings/rojo-studio-sync-pitfalls-case-sensitivity-stale-servers-sty.md) — Three sync gotchas hit during bootstrap fixes: (1) folder names on disk (`systems`) may differ in case from what code expects (`Systems`) — … (2026-12-01)
- [Studio screenshot black-viewport gotcha](learnings/studio-screenshot-black-viewport-gotcha.md) — Game state can be fully healthy (camera 5 studs from character, ClockTime 14, health 100, all parts present) yet screenshots show a black 3D… (2026-12-01)
- [ProfileStore yields forever in Studio without API access](learnings/profilestore-yields-forever-in-studio-without-api-access.md) — When Studio Access to API Services is disabled, `ProfileStore:StartSessionAsync` yields indefinitely inside its no-API path — the `SessionCa… (2026-12-01)
- [Rojo plugin needs one manual connect click per Studio session](learnings/rojo-plugin-needs-one-manual-connect-click-per-studio-sessio.md) — On Windows, the Rojo Studio plugin does not auto-connect on first sync — it requires one manual click in the Plugins → Rojo widget (set port… (2026-12-01)
- [luau-lsp joins Rojo sourcemap paths onto the CWD: per-game gates need rojo sourcemap --absolute](learnings/luau-lsp-joins-rojo-sourcemap-paths-onto-the-cwd-per-game-ga.md) — Symptom (2026-12-01)
- [wally ignores [server] and [dev] sections: only dependencies / server-dependencies / dev-dependencies install](learnings/wally-ignores-server-and-dev-sections-only-dependencies-serv.md) — Symptom (2026-12-01)
- [Studio MCP pipeline verified end-to-end on LeonTycoon](learnings/studio-mcp-pipeline-verified-end-to-end-on-leontycoon.md) — The full pipeline (disk build → gate → Rojo-style upload → cloud → Studio session) is proven working: placeId 130801253090344, universe matc… (2026-12-01)
- [Roblox Open Cloud upload workflow: Saved vs published versions](learnings/roblox-open-cloud-upload-workflow-saved-vs-published-version.md) — Uploading a build via Open Cloud saves a new version (e.g. version 6) but does NOT make it live to players — the server only runs the new ve… (2026-12-01)
- [Studio edit lock blocks place uploads with 'Server is busy'](learnings/studio-edit-lock-blocks-place-uploads-with-server-is-busy.md) — While Roblox Studio has the LeonTycoon place open in an editing session, Roblox's server holds an edit lock on it, so scripted version uploa… (2026-12-01)
- [Rojo mapping must include src/shared; worker modules need it mounted](learnings/rojo-mapping-must-include-src-shared-worker-modules-need-it-.md) — Initial Rojo config did not map the game's `src/shared` into the build — worker A flagged it. Always verify Rojo mappings cover all source d… (2026-12-01)
- [Specs are linted not type-checked; selene fails on module-name type annotations](learnings/specs-are-linted-not-type-checked-selene-fails-on-module-nam.md) — Headless spec files in this repo are only linted (selene + stylua), not type-checked. Type annotations referencing the module under test by … (2026-12-01)
- [Distance decay must attenuate reachable demand, not just relative capture weights](learnings/distance-decay-must-attenuate-reachable-demand-not-just-rela.md) — First MarketLogic draft applied distance decay only as a relative weight among competing shops, so a lone far shop still captured ~960/1000 … (2026-12-01)
- [Studio open session blocks Saved-place uploads via Open Cloud](learnings/studio-open-session-blocks-saved-place-uploads-via-open-clou.md) — Publishing a `.rbxl` (Saved version) to place 130801253090344 while the LeonTycoon place is open in a live Studio session fails with "Server… (2026-12-01)
- [Market capture needs reach-normalized demand; Open Cloud uploads conflict with open Studio](learnings/market-capture-needs-reach-normalized-demand-open-cloud-uplo.md) — Two verified findings while building LeonTycoon's economy engine: (2026-12-01)
- [LeonTycoon scaffold maps to tycoon recipe with heavy ADR overrides](learnings/leontycoon-scaffold-maps-to-tycoon-recipe-with-heavy-adr-ove.md) — `games/leon-tycoon` uses the management-station tycoon recipe (Retail/Restaurant Tycoon 2 style with NPC customers), but 16 pre-existing ADR… (2026-12-01)
- [Spec artifact doesn't exist yet; ADRs + CONTEXT.md are source of truth](learnings/spec-artifact-doesn-t-exist-yet-adrs-context-md-are-source-o.md) — The game spec (`design/GAME_SPEC.md` + `design/features.json`) has not been generated. Until scaffolding happens, `CONTEXT.md` (glossary + d… (2026-12-01)

## Architecture

- [File tree](architecture/file-tree.md) — Structural map of the monorepo — top-level layout and per-game anatomy; use wiki concepts for per-area detail. (2026-12-01)

## Global Patterns

- [Persistent async-friendly economy](pages/concepts/persistent-async-friendly-economy.md) — Real-time 1:1 quietly settles that this is a persistent, async game: retention pacing is native and no artificial speed-up monetization is n… (2026-12-01)
- [Bootstrap gates A–E for Roblox toolchain](pages/concepts/bootstrap-gates-a-e-for-roblox-toolchain.md) — Human-in-the-loop checkpoints required before the Roblox pipeline is fully wired: (A) Studio sign-in, (B) enable Studio as MCP server via As… (2026-12-01)

<!-- wiki-memory:end -->
