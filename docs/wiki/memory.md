---
okf_version: "0.2"
---

<!-- wiki-memory:start -->
# Memory — the live contract

Auto-generated digest of the most recent conventions, decisions, rules and
development patterns, plus architecture and global patterns — newest first.
The actual files live in the wiki subfolders; follow the links (clickable in /wiki).
Regenerated on every wiki write and on wiki_mark_synced. Generated 2026-12-01T19:15:27.723Z.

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

- [Repo game-build workflow: scaffold → game-spec → build-game](rules/repo-game-build-workflow-scaffold-game-spec-build-game.md) — When starting a new game in this repo: scaffold via `tools/new-game.ps1 <name>`, then run the `game-spec` skill to convert CONTEXT.md + ADRs… (2026-12-01)
- [Separate API keys for test vs publish](rules/separate-api-keys-for-test-vs-publish.md) — When wiring Roblox Open Cloud for CI/testing, use one key with luau-execution-sessions + assets scopes, and create a **separate** publish-on… (2026-12-01)
- [Gates must fail loudly on zero tests](rules/gates-must-fail-loudly-on-zero-tests.md) — A silent 0-tests-passed gate run is worse than a red gate — it proves nothing. Evidence: the spec runner initially reported green with 0 tes… (2026-12-01)

## Preferences & Conventions

- [~10-14 archetypes for v1 (focused scope over faithful)](preferences/archetypes-v1-focused-scope.md) — Recommendation is option B: ~10-14 archetypes covering day/night + commodity diversity. Rationale: LeonTycoon proved 15 archetypes sustains … (2026-12-01)

## Recent Learnings — development patterns

- [LeonTycoon scaffold maps to tycoon recipe with heavy ADR overrides](learnings/leontycoon-scaffold-maps-to-tycoon-recipe-with-heavy-adr-ove.md) — `games/leon-tycoon` uses the management-station tycoon recipe (Retail/Restaurant Tycoon 2 style with NPC customers), but 16 pre-existing ADR… (2026-12-01)
- [Spec artifact doesn't exist yet; ADRs + CONTEXT.md are source of truth](learnings/spec-artifact-doesn-t-exist-yet-adrs-context-md-are-source-o.md) — The game spec (`design/GAME_SPEC.md` + `design/features.json`) has not been generated. Until scaffolding happens, `CONTEXT.md` (glossary + d… (2026-12-01)
- [Min-2-business floor for profit-average leaderboard](learnings/min-2-business-floor-for-profit-average-leaderboard.md) — The profit-per-business board divides trailing 7-settlement net by business count; a minimum of 2 businesses qualifies a player, preventing … (2026-12-01)
- [OrderedDataStore supports negative leaderboard values](learnings/ordereddatastore-supports-negative-leaderboard-values.md) — Persisting profit-per-business scores to OrderedDataStore works fine with negative values — net-losing players rank below zero, so no clampi… (2026-12-01)
- [Day/night cycle is a gameplay signal, ruling out static lighting bakes](learnings/day-night-cycle-rules-out-lighting-bakes.md) — Because the game uses a real-time 24h clock with business hours as literal mechanics (9–17 / 18–24), a fixed golden-hour lighting bake would… (2026-12-01)
- [New requirements: marketing and cost-optimization features](learnings/marketing-cost-optimization-levers.md) — Marketing is framed as a demand-side lever: a bounded temporary boost to store-choice score in the pooled demand model, with real cost that … (2026-12-01)
- [ADR-010: operational middle delegation scope locked](learnings/adr-010-operational-middle-delegation-scope-locked.md) — Decision B locked: delegation scope covers pricing, stock, staff/shifts, quality lever, and tiered delegation with a manager efficiency pena… (2026-12-01)
- [Delegation must stay strictly worse than active play](learnings/delegation-worse-than-active-play.md) — Question 10 analysis surfaced a design constraint: because the game has a real-time clock, players are often away, so delegation must remain… (2026-12-01)
- [MT citizen model provides half-specified NPC demand](learnings/mt-citizen-model-npc-demand.md) — The MT research already specifies 5 citizen types with needs × salary bands and a store-choice model (price/quality/prestige/distance) — the… (2026-12-01)
- [ADR-005: net profit gate at 6am settlement](learnings/adr-005-net-profit-gate-at-6am-settlement.md) — ADR-005 locked: business expansion is gated by **net profit** under full-cost accounting, evaluated at the daily 6am settlement. The per-bus… (2026-12-01)
- [Roblox Open Cloud restrict-by-experience replaced by API Extensions](learnings/open-cloud-restrict-by-experience-gone.md) — The Roblox Creator API key page no longer offers per-experience restriction. It was replaced by per-system "Restrict by Creator" toggles und… (2026-12-01)
- [Offline sim makes delegation a core mechanic](learnings/offline-sim-makes-delegation-a-core-mechanic.md) — With deterministic offline settlement, delegation is not optional flavor — the business must be configurable enough (stock, staff, pricing) … (2026-12-01)
- [Experience must be published before Open Cloud restriction lists it](learnings/experience-publish-before-open-cloud-limit.md) — When restricting an API key by Experience on Roblox, an empty experience list means the place hasn't been published yet — run File → Publish… (2026-12-01)
- [Roblox API key gotchas: name field and unused-key expiry](learnings/roblox-api-key-gotchas.md) — On the Roblox API key form: the *Name* field is required (empty causes 'A unique name is required' on save), and even a 'No Expiration' key … (2026-12-01)
- [Roblox Open Cloud scope dropdown names vs scope strings](learnings/open-cloud-scope-dropdown-names.md) — In the Roblox Creator API key 'Select API System' dropdown, the scope string `universe.place.luau-execution-session:write` is not findable b… (2026-12-01)
- [Internal acceleratable clock for testing](learnings/internal-acceleratable-clock-for-testing.md) — Alongside real-time production behavior, the sim carries an internal acceleratable clock so the full daily loop can be tested in Studio (a d… (2026-12-01)
- [LeonTycoon architecture transfers to Luau/Lune](learnings/leontycoon-architecture-transfers-to-luau-lune.md) — The LeonTycoon inspiration project's architecture — pure-logic sim, seeded determinism, command-log replay — plus its damped pooled-market +… (2026-12-01)
- [Deep Red post-mortem lessons](learnings/deep-red-post-mortem-lessons.md) — From the RPS 'Making of': ship sandbox mode from day one; deliver sim feedback by letting players watch citizens rather than graphs; the dev… (2026-12-01)
- [Monopoly Tycoon core mechanics worth borrowing](learnings/monopoly-tycoon-core-mechanics-worth-borrowing.md) — Key mechanics extracted from the manual: 5 citizen types × 3 salary bands choose stores by price-vs-income, distance, block prestige match, … (2026-12-01)
- [Rokit trust prompts cannot be automated](learnings/rokit-trust-prompts-cannot-be-automated.md) — `rokit add` requires an interactive `y` trust answer that cannot be piped or scripted reliably; user must run it in a real terminal (e.g. `c… (2026-12-01)

## Architecture

- [File tree](architecture/file-tree.md) — Structural map of the monorepo — top-level layout and per-game anatomy; use wiki concepts for per-area detail. (2026-12-01)

## Global Patterns

- [Persistent async-friendly economy](pages/concepts/persistent-async-friendly-economy.md) — Real-time 1:1 quietly settles that this is a persistent, async game: retention pacing is native and no artificial speed-up monetization is n… (2026-12-01)
- [Bootstrap gates A–E for Roblox toolchain](pages/concepts/bootstrap-gates-a-e-for-roblox-toolchain.md) — Human-in-the-loop checkpoints required before the Roblox pipeline is fully wired: (A) Studio sign-in, (B) enable Studio as MCP server via As… (2026-12-01)

<!-- wiki-memory:end -->
