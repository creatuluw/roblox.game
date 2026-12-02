---
okf_version: "0.2"
---

# Project Knowledge Wiki

<!-- wiki-nav:start -->
## Navigation map

Auto-generated detailed index of every docs/wiki/ concept — the map the LLM uses to locate information. 99 concept(s). Regenerated on init and on wiki_mark_synced. Generated 2026-12-02T08:07:23.631Z.

Each entry: [title](concept-id.md) — description. Links are clickable in /wiki; pass the concept-id (link target minus .md) to wiki_get.

### Core concepts

- [Glossary](glossary.md) — Key terms for this project.
- [Overview](overview.md) — What this project contains and its structure.

### Architecture

- [File tree](architecture/file-tree.md) — Structural map of the monorepo — top-level layout and per-game anatomy; use wiki concepts for per-area detail.

### Pages

- [CONTEXT.md + ADR 0001–0016 design record](pages/artifacts/context-md-adr-0001-0016-design-record.md) — The city-tycoon design interview produced a frozen record: `CONTEXT.md` (glossary + decision index), `docs/adr/0001–0016`, and a research doc. All 16 decisions 
- [docs/roblox-dev/ best-practices doc set](pages/artifacts/docs-roblox-dev-best-practices-doc-set.md) — Six-file doc set (~880 lines) in `E:\roblox.game\docs\roblox-dev\` extracting professional Roblox practices with per-practice source citations: README (index + 
- [LeonTycoon game (universe/place wiring)](pages/artifacts/leontycoon-game-universe-place-wiring.md) — Live Roblox experience: placeId 130801253090344. Studio session mirrors the repo build (ReplicatedStorage → Shared + Game systems + Packages + Client); M1 core loop playtest-verified in-engine.
- [Live LeonTycoon progress page](pages/artifacts/live-leontycoon-progress-page.md) — A live progress page tracking the 9/10-per-requirement campaign (features.json scoring, round status, fidelity vs mt_01..mt_14 refs) is served to the user's bro
- [Monopoly Tycoon city-tycoon research doc](pages/artifacts/monopoly-tycoon-city-tycoon-research-doc.md) — `docs/research/monopoly-tycoon-city-tycoon-research.md` compiles ground-truth Monopoly Tycoon (2001) mechanics from the manual/GameFAQs guides, IGN/GameVortex r
- [Monopoly Tycoon visual reference set](pages/artifacts/monopoly-tycoon-visual-reference-set.md) — 14 reference screenshots downloaded into `docs/reference/visual-refs/monopoly-tycoon/` (naming scheme `mt_NN_source_description.ext`, e.g. `mt_01_myabandonware_
- [Roblox Agent Stack Research Report](pages/artifacts/roblox-agent-stack-research-report.md) — Deep-research deliverable defining the recommended CLIs, MCP servers, and skills for building Roblox games with GLM-5.3-Flash-class models in the pi harness on
- [Roblox Dev Best-Practices Doc Set](pages/artifacts/roblox-dev-best-practices-doc-set.md) — Artifact: extracted best-practices documentation for professional-level Roblox game building.
- [Second leaderboard: business count per player](pages/artifacts/second-leaderboard-business-count-per-player.md) — Alongside the profit-per-business leaderboard, a second leaderboard ranks players by number of businesses owned (descending). The profit metric itself is still
- [Bootstrap gates A–E for Roblox toolchain](pages/concepts/bootstrap-gates-a-e-for-roblox-toolchain.md) — Human-in-the-loop checkpoints required before the Roblox pipeline is fully wired: (A) Studio sign-in, (B) enable Studio as MCP server via Assistant → ⋯ → Manage
- [Persistent async-friendly economy](pages/concepts/persistent-async-friendly-economy.md) — Real-time 1:1 quietly settles that this is a persistent, async game: retention pacing is native and no artificial speed-up monetization is needed. Businesses ru
- [ADR-013: Cosmetics-only monetization](pages/entities/adr-013-cosmetics-only-monetization.md) — Decision: monetization limited to cosmetics (building skins, decorations, name plates). Nothing paid ever touches the ledger/economy. Convenience tier explicitl
- [LeonTycoon spec revision 1](pages/entities/leontycoon-spec-revision-1.md) — Three committed design files in `games/leon-tycoon/design/`: GAME_SPEC.md (identity, 16 rules, 13 systems, economy curves), features.json (49 features, M0–M4), DECISIONS.md (ADR→spec mapping + overrides). Build under way: M1 core loop playable and playtest-verified.
- [Page Templates](pages/TEMPLATES.md) — Reference templates for Concept, Entity, and Artifact pages. Follow these when using wiki_note_page.

### Decisions

- [ADR-002: Deterministic offline simulation](decisions/adr-002-deterministic-offline-simulation.md) — City simulation is fully deterministic and seed-replayable; offline time is settled server-authoritatively on rejoin via chunked catch-up ticks. Offline yields
- [ADR-002 fairness constraint constrains demand model to NPC-only](decisions/adr-002-fairness-constrains-demand-to-npc-only.md) — ADR-002 (offline yields = in-session yields) rules out players-as-customers revenue (option B). Demand engine must be simulated NPC citizens; player presence is
- [ADR-003: persistent shared city, 100 players max](decisions/adr-003-persistent-shared-city-100-players-max.md) — Locked architecture: one persistent shared city supporting up to 100 players per server, MT-faithful cutthroat direction. World state lives server-side via Data
- [ADR-004: Hybrid land acquisition (instant buy + auctions)](decisions/adr-004-hybrid-land-acquisition.md) — Regular slabs are purchased instantly at list price with prestige-tiered pricing; public auctions are reserved for premium/contested land. Landlord rent applies
- [ADR-006: permit gate is a per-business chain](decisions/adr-006-permit-gate-per-business-chain.md) — Locked: business slot N+1 unlocks only after business N posts 3 consecutive profitable real-time days (net settlement, ADR-005) — each business's own ledger gates the next slot, so empire depth equals the player's worst recent business
- [ADR-007: streak reset + declining state + whole-player insolvency](decisions/adr-007-streak-reset-declining-insolvency.md) — Locked design decisions: hard reset on a loss day (no decay of winning streaks), declining businesses decay instead of being evicted, and forced loss applies on
- [ADR-008: NPC citizens are the sole revenue source](decisions/adr-008-npc-citizens-are-the-sole-revenue-source.md) — NPC citizens are the only source of revenue in the game economy. Players are ambience/spectacle, never part of the ledger. This is a locked architectural direct
- [ADR-009: Pooled demand ledger + cosmetic citizen pool](decisions/adr-009-pooled-demand-ledger-cosmetic-citizen-pool.md) — Major architecture decision locked: a pooled demand ledger engine plus a cosmetic citizen pool for MT-style crowd feel. Budget caps: ≤400 people and ≤120 cars o
- [ADR-011: focused v1 archetype catalog, config-driven](decisions/adr-011-focused-v1-archetype-catalog-config-driven.md) — Locked ~10–14 archetypes for v1 covering day/night and commodity diversity; era progression deferred. Archetype data (commodities, operating hours, utility cost
- [ADR-012: Onboarding starter economics](decisions/adr-012-onboarding-starter-economics.md) — Locked: players start with a free low-prestige district slab, a free first business drawn from a starter set, and a cash cushion. A budget/archetype advisor shi
- [LeonTycoon: plots-first world, ~10% permanent NPC buildings](decisions/leontycoon-plots-first-npc-buildings.md) — Plots-first city with 10% NPC buildings
- [Monetization direction for v1: cosmetics-only](decisions/monetization-direction-for-v1-cosmetics-only.md) — Recommendation on the table: Option A (cosmetics-only) for v1. Gameplay-adjacent boosts (C) conflict with ADR-008's NPC-only deterministic demand and offline-fa
- [Multi-game monorepo managed by moonrepo (moon)](decisions/multi-game-monorepo-managed-by-moonrepo-moon.md) — moonrepo (moon 2.6.8) as the monorepo manager: games as sibling projects with per-project moon.yml tasks, affected-graph CI via `moon ci`, shared Luau in lib/ via Rojo $path, and tools/new-game.ps1 scaffolding — superseding the roblox-agent-kit stack decision for repo organization
- [Per-player persistent city for v1 (pending lock)](decisions/per-player-persistent-city-for-v1-pending-lock.md) — Superseded: the per-player private city was the interim recommendation before the user locked the persistent shared city (ADR-003). Shared-city rivalry is v1, not post-v1
- [Real-time 1:1 time model (ADR-001)](decisions/real-time-1-1-time-model-adr-001.md) — The game clock runs 1:1 with real time: one game day = 24 real hours. Consequences locked into `docs/adr/0001-time-model-real-time.md`: the 3-day profit streak 
- [Roblox agent stack chosen around roblox-agent-kit on Windows](decisions/roblox-agent-stack-chosen-agent-kit-windows.md) — Selected **`roblox-agent-kit` (JashanMaan28)** as the primary pipeline — the only full kit tested on Windows 11 (41 skills, `build-game` pitch→launch with evide

### Rules

- [Agent must drive a real playtest before claiming done](rules/agent-must-drive-a-real-playtest-before.md) — For game build turns, a first version is not "done" until the agent has personally started a playtest (Studio MCP `start_play`), verified boot logs, walked gene
- [Delegate pure-logic modules to parallel workers, write economy-critical failures inline](rules/delegate-pure-logic-modules-to-parallel.md) — Parallel workers landed BusinessLogic (24 tests) and SettlementLogic (20 tests) green, but the MarketLogic worker died silently mid-run (files never materialize
- [Gates must fail loudly on zero tests](rules/gates-must-fail-loudly-on-zero-tests.md) — A silent 0-tests-passed gate run is worse than a red gate — it proves nothing. Evidence: the spec runner initially reported green with 0 tests because of the `l
- [Per-round evidence bundles in design/rounds/](rules/per-round-evidence-bundles-in-design-rounds.md) — Every build/critic round must save before/after screenshots, before/after data (scores, features.json diffs), and before/after logs (gate + Studio console) into
- [Repo game-build workflow: scaffold → game-spec → build-game](rules/repo-game-build-workflow-scaffold-game-spec.md) — When starting a new game in this repo: scaffold via `tools/new-game.ps1 <name>`, then run the `game-spec` skill to convert CONTEXT.md + ADRs into `design/GAME_S
- [Separate API keys for test vs publish](rules/separate-api-keys-for-test-vs-publish.md) — When wiring Roblox Open Cloud for CI/testing, use one key with luau-execution-sessions + assets scopes, and create a **separate** publish-only key (`universe-pl
- [Use native vision directly for visual QA](rules/use-native-vision-directly-for-visual-qa.md) — Always judge screenshots with the agent's own native vision. Never route visual QA through external image-analysis skills or vision agents (one refused the atta
- [Visual fidelity gates must compare against stored refs](rules/visual-fidelity-gates-must-compare-against.md) — When adding graphics/map/life-level features to the city, game and e2e visual tests must check output against the stored reference images in `docs/reference/vis

### Learnings

- [ADR-005: net profit gate at 6am settlement](learnings/adr-005-net-profit-gate-at-6am-settlement.md) — ADR-005 locked: business expansion is gated by **net profit** under full-cost accounting, evaluated at the daily 6am settlement. The per-business settlement led
- [ADR-010: operational middle delegation scope locked](learnings/adr-010-operational-middle-delegation-scope-locked.md) — Decision B locked: delegation scope covers pricing, stock, staff/shifts, quality lever, and tiered delegation with a manager efficiency penalty. Recorded as ADR
- [Building placement registers state before visuals](learnings/building-placement-registers-state-before-visuals.md) — Placement flow historically registered state only; the LTY-23 visual layer was pulled forward from M3 and now builds full archetype models with night windows (resolved)
- [Day/night cycle is a gameplay signal, ruling out static lighting bakes](learnings/day-night-cycle-rules-out-lighting-bakes.md) — Because the game uses a real-time 24h clock with business hours as literal mechanics (9–17 / 18–24), a fixed golden-hour lighting bake would hide an actual game
- [Deep Red post-mortem lessons](learnings/deep-red-post-mortem-lessons.md) — From the RPS 'Making of': ship sandbox mode from day one; deliver sim feedback by letting players watch citizens rather than graphs; the developers' admitted fa
- [Delegate fan-out failure modes: 429 stream caps, silent no-op runs, trusting builder reports](learnings/delegate-fan-out-failure-modes-429-stream-caps.md) — Four failure modes hit while fan-out-building LeonTycoon round 1→2 (E:\roblox.game), each with a working recovery:
- [Delegation must stay strictly worse than active play](learnings/delegation-worse-than-active-play.md) — Question 10 analysis surfaced a design constraint: because the game has a real-time clock, players are often away, so delegation must remain viable — but a sing
- [Distance decay must attenuate reachable demand, not just relative capture weights](learnings/distance-decay-must-attenuate-reachable.md) — First MarketLogic draft applied distance decay only as a relative weight among competing shops, so a lone far shop still captured ~960/1000 demand. Correct mode
- [Experience must be published before Open Cloud restriction lists it](learnings/experience-publish-before-open-cloud-limit.md) — When restricting an API key by Experience on Roblox, an empty experience list means the place hasn't been published yet — run File → Publish to Roblox As... in
- [Fillers and block outlines: WorldGenPlan emits the dense city, FillerClear swaps them on purchase](learnings/fillers-and-block-outlines-worldgenplan.md) — Zoomed-out fidelity lives in `WorldGenPlan.plan()`: plots-first composition (90% empty plots + 10% ambience shops, revision 2026-12-01b), V2 streetscape, round-03 roof dressing and the horizon ring — not new server systems
- [GLM-5.3-Flash agent profile and its Roblox tooling implications](learnings/glm-5-3-flash-agent-profile-roblox-tooling.md) — Research findings (Dec 2026) on what GLM-5.3-Flash (320B MoE, 18B active, 1M ctx, native vision, ~$0.15-0.20/$0.50 per M tokens, ~45 tok/s) demands from Roblox
- [Internal acceleratable clock for testing](learnings/internal-acceleratable-clock-for-testing.md) — Alongside real-time production behavior, the sim carries an internal acceleratable clock so the full daily loop can be tested in Studio (a day in seconds) witho
- [LeonTycoon architecture transfers to Luau/Lune](learnings/leontycoon-architecture-transfers-to-luau-lune.md) — The LeonTycoon inspiration project's architecture — pure-logic sim, seeded determinism, command-log replay — plus its damped pooled-market + RCI demand economy
- [LeonTycoon campaign baseline](learnings/leontycoon-campaign-baseline.md) — Baseline at campaign start: 11/49 features done, gate green with 145 specs / 0 failed, Rojo↔Studio sync connected. Visual baseline (round-00 evidence) is primit
- [LeonTycoon scaffold maps to tycoon recipe with heavy ADR overrides](learnings/leontycoon-scaffold-maps-to-tycoon.md) — `games/leon-tycoon` uses the management-station tycoon recipe (Retail/Restaurant Tycoon 2 style with NPC customers), but 16 pre-existing ADRs override it: share
- [luau-lsp joins Rojo sourcemap paths onto the CWD: per-game gates need rojo sourcemap --absolute](learnings/luau-lsp-joins-rojo-sourcemap-paths.md) — Symptom
- [Lune require + luau.load gotchas](learnings/lune-require-luau-load-gotchas.md) — In Lune, `require` is compiler-injected and cannot be passed into a `luau.load` chunk's environment (empty env by default). `process.cwd` is a string property,
- [Market capture needs reach-normalized demand; Open Cloud uploads conflict with open Studio](learnings/market-capture-needs-reach-normalized.md) — Two verified findings while building LeonTycoon's economy engine:
- [New requirements: marketing and cost-optimization features](learnings/marketing-cost-optimization-levers.md) — Marketing is framed as a demand-side lever: a bounded temporary boost to store-choice score in the pooled demand model, with real cost that can overdraw profit.
- [Min-2-business floor for profit-average leaderboard](learnings/min-2-business-floor-for-profit-average.md) — The profit-per-business board divides trailing 7-settlement net by business count; a minimum of 2 businesses qualifies a player, preventing a single lucky first
- [Monopoly Tycoon core mechanics worth borrowing](learnings/monopoly-tycoon-core-mechanics-worth-borrowing.md) — Key mechanics extracted from the manual: 5 citizen types × 3 salary bands choose stores by price-vs-income, distance, block prestige match, building quality, an
- [Monorepo wiring gotchas: Lune require, moon v2 schema, Rokit walk-up, Rojo parent paths](learnings/monorepo-wiring-gotchas-lune-rokit.md) — Verified-on-machine findings while wiring the multi-game Roblox monorepo (Windows, moon 2.6.8, Rokit 1.2.0, Lune 0.11.0, Rojo 7.7.1):
- [moon v2 schema changes from v1](learnings/moon-v2-schema-changes-from-v1.md) — moonrepo 2.x dropped the `type` field from `moon.yml` project configs, and task `runFrom` paths became the boolean `runFromWorkspaceRoot: true`. Older moon docs
- [MT citizen model provides half-specified NPC demand](learnings/mt-citizen-model-npc-demand.md) — The MT research already specifies 5 citizen types with needs × salary bands and a store-choice model (price/quality/prestige/distance) — the NPC demand engine c
- [MT visual fidelity refs live in docs/reference/visual-refs/monopoly-tycoon](learnings/mt-visual-fidelity-refs-live-in-docs.md) — Monopoly Tycoon fidelity references (14 screenshots) stored at docs/reference/visual-refs/monopoly-tycoon/ (mt_01..mt_14, download sources in README.md). These
- [Offline sim makes delegation a core mechanic](learnings/offline-sim-makes-delegation-a-core-mechanic.md) — With deterministic offline settlement, delegation is not optional flavor — the business must be configurable enough (stock, staff, pricing) to genuinely run una
- [Roblox Open Cloud restrict-by-experience replaced by API Extensions](learnings/open-cloud-restrict-by-experience-gone.md) — The Roblox Creator API key page no longer offers per-experience restriction. It was replaced by per-system "Restrict by Creator" toggles under "API Extensions".
- [Roblox Open Cloud scope dropdown names vs scope strings](learnings/open-cloud-scope-dropdown-names.md) — In the Roblox Creator API key 'Select API System' dropdown, the scope string `universe.place.luau-execution-session:write` is not findable by searching "place" 
- [OrderedDataStore supports negative leaderboard values](learnings/ordereddatastore-supports-negative.md) — Persisting profit-per-business scores to OrderedDataStore works fine with negative values — net-losing players rank below zero, so no clamping or offset scheme
- [ProfileStore yields forever in Studio without API access](learnings/profilestore-yields-forever-in-studio.md) — When Studio Access to API Services is disabled, `ProfileStore:StartSessionAsync` yields indefinitely inside its no-API path — the `SessionCancel` callback is NO
- [QA remotes take table args and return {ok, result}](learnings/qa-remotes-take-table-args-and-return-ok-result.md) — The QA remote API expects table arguments (e.g. `{ value = N }`, bare numbers fail) and returns `{ ok, result }` — extract values from the nested `result` field
- [repos.md is a URL index, not a practices doc](learnings/repos-md-is-a-url-index-not-a-practices-doc.md) — `docs/repos/repos.md` contains only five repo URLs, not extracted practices. Extracting professional Roblox patterns requires cloning and reading the actual sou
- [Roblox API key gotchas: name field and unused-key expiry](learnings/roblox-api-key-gotchas.md) — On the Roblox API key form: the *Name* field is required (empty causes 'A unique name is required' on save), and even a 'No Expiration' key auto-expires after 6
- [Roblox Open Cloud upload workflow: Saved vs published versions](learnings/roblox-open-cloud-upload-workflow-saved.md) — Uploading a build via Open Cloud saves a new version (e.g. version 6) but does NOT make it live to players — the server only runs the new version when it's late
- [Rojo 7.7.1 doesn't support $optional](learnings/rojo-7-7-1-doesn-t-support-optional.md) — The Rojo project schema in 7.7.1 rejects both `$optional` and `optional` fields — plain `$path` entries work. Also fresh clones need `wally install` before buil
- [Rojo mapping must include src/shared; worker modules need it mounted](learnings/rojo-mapping-must-include-src-shared.md) — Initial Rojo config did not map the game's `src/shared` into the build — worker A flagged it. Always verify Rojo mappings cover all source dirs workers write to
- [Rojo plugin install fails before Studio first run](learnings/rojo-plugin-install-fails-before-studio-first-run.md) — `rojo plugin install` needs Studio's Plugins directory, and the write failed until Studio had completed its first launch (sign-in). Rule of thumb: launch Studio
- [Rojo plugin needs one manual connect click per Studio session](learnings/rojo-plugin-needs-one-manual-connect.md) — On Windows, the Rojo Studio plugin does not auto-connect on first sync — it requires one manual click in the Plugins → Rojo widget (set port, press Connect). Af
- [Rojo/Studio sync pitfalls: case sensitivity, stale servers, Stylua](learnings/rojo-studio-sync-pitfalls-case.md) — Three sync gotchas hit during bootstrap fixes: (1) folder names on disk (`systems`) may differ in case from what code expects (`Systems`) — match disk; (2) a pl
- [rokit add has no non-interactive trust prompt](learnings/rokit-add-has-no-non-interactive-trust-prompt.md) — `rokit add` requires an interactive y/N trust confirmation with no flag to skip it, so tools like asphalt must be installed manually (documented in INSTALL.md)
- [Rokit trust prompts cannot be automated](learnings/rokit-trust-prompts-cannot-be-automated.md) — `rokit add` requires an interactive `y` trust answer that cannot be piped or scripted reliably; user must run it in a real terminal (e.g. `cd E:\roblox.game; ro
- [selene exclusion machinery is unreliable for defs files](learnings/selene-exclusion-unreliable-for-defs.md) — Selene's top-level `exclude` array and glob patterns failed to match the `declare`-syntax definitions file, and `[files]` table syntax didn't parse either. Robu
- [slime-tycoon-forge repo is malware bait, not a Roblox engine](learnings/slime-tycoon-forge-malware-bait.md) — While vetting the reference repos in docs/repos/repos.md (cloned 2026-12-01), `pogogt12/slime-tycoon-forge` was confirmed to be fake/malicious, not a Roblox sou
- [Spec artifact doesn't exist yet; ADRs + CONTEXT.md are source of truth](learnings/spec-artifact-doesn-t-exist-yet-adrs.md) — The game spec (`design/GAME_SPEC.md` + `design/features.json`) has not been generated. Until scaffolding happens, `CONTEXT.md` (glossary + decision index) and t
- [Specs are linted not type-checked; selene fails on module-name type annotations](learnings/specs-are-linted-not-type-checked.md) — Headless spec files in this repo are only linted (selene + stylua), not type-checked. Type annotations referencing the module under test by name broke selene —
- [Studio black screenshots = minimized/occluded window](learnings/studio-black-screenshots-minimized-occluded-window.md) — If `screen_capture` in Studio MCP returns all-black 3D frames during Play, first check whether the Studio window is minimized or occluded. Restoring the window
- [Studio edit lock blocks place uploads with 'Server is busy'](learnings/studio-edit-lock-blocks-place-uploads.md) — While Roblox Studio has the LeonTycoon place open in an editing session, Roblox's server holds an edit lock on it, so scripted version uploads (e.g. via Open Cl
- [Studio MCP pipeline verified end-to-end on LeonTycoon](learnings/studio-mcp-pipeline-verified-end-to-end.md) — The full pipeline (disk build → gate → Rojo-style upload → cloud → Studio session) is proven working: placeId 130801253090344, universe matches game.json, `pers
- [Studio MCP playtest recipe for LeonTycoon: camera control, QA surface, geometry, gotchas](learnings/studio-mcp-playtest-recipe-for-leontycoon-camera.md) — Studio MCP facts for E:\\roblox.game (LeonTycoon playtesting), learned by the round-00/01/02 loops:
- [Studio open session blocks Saved-place uploads via Open Cloud](learnings/studio-open-session-blocks-saved-place.md) — Publishing a `.rbxl` (Saved version) to place 130801253090344 while the LeonTycoon place is open in a live Studio session fails with "Server is busy" — Studio h
- [Studio QA surfaces: setTimeOffset and Play-mode camera limits](learnings/studio-qa-surfaces-settimeoffset-and-play-mode.md) — The game exposes a QA interface `setTimeOffset {value: seconds}` that shifts the real clock; day phase is 09–17h. Useful for forcing daylight in screenshots.
- [Studio's MCP mcp.bat breaks on every Studio update](learnings/studio-s-mcp-mcp-bat-breaks-on-every-studio-update.md) — The official Roblox Studio MCP server's `mcp.bat` launcher breaks every time Studio updates. The fix is a stable wrapper script: register it in pi with `pi mcp 
- [Studio screenshot black-viewport gotcha](learnings/studio-screenshot-black-viewport-gotcha.md) — Game state can be fully healthy (camera 5 studs from character, ClockTime 14, health 100, all parts present) yet screenshots show a black 3D world: Studio's vie
- [Modern Roblox Studio ships StudioMCP.exe, not mcp.bat](learnings/studio-ships-studiomcp-exe-not-mcp-bat.md) — Current Roblox Studio builds bundle MCP support as `StudioMCP.exe`; older docs/layouts referencing `mcp.bat` no longer apply. The studio-mcp wrapper was rewritt
- [wally ignores [server] and [dev] sections: only dependencies / server-dependencies / dev-dependencies install](learnings/wally-ignores-server-and-dev-sections.md) — Symptom
- [Zoomed-out view target locked by mt_01](learnings/zoomed-out-view-target-locked-by-mt-01.md) — The mt_01 reference defines the zoomed-out and 2D render targets: tilted dense city with color-coded block outlines, every lot filled with buildings, roads show

### Preferences

- [~10-14 archetypes for v1 (focused scope over faithful)](preferences/archetypes-v1-focused-scope.md) — Recommendation is option B: ~10-14 archetypes covering day/night + commodity diversity. Rationale: LeonTycoon proved 15 archetypes sustains a lively pooled mark
- [Judge screenshots with native vision — no external vision delegation](preferences/judge-screenshots-with-native-vision.md) — PTW's pi agent has NATIVE VISION: screenshots returned from Studio MCP screen_capture (and any image attachment) are visible directly in the agent's own context
<!-- wiki-nav:end -->

An [OKF](https://github.com/earendil-works/okf) bundle documenting this project.

- [Overview](./overview.md) — What this project contains and its structure
- [File tree](./architecture/file-tree.md) — Complete project file listing
- [Glossary](./glossary.md) — Key terms for this project
- [Pages](./pages/) — Concepts, entities, and artifacts of this project
