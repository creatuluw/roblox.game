---
type: Decision
title: "LeonTycoon: plots-first world, ~10% permanent NPC buildings"
description: Plots-first city with 10% NPC buildings
tags: [leon-tycoon, worldgen, visual-fidelity, adr]
status: accepted
timestamp: "2026-12-02T01:28:11.193Z"
resource: games/leon-tycoon/design/DECISIONS.md
---

# LeonTycoon: plots-first world, ~10% permanent NPC buildings

# Plots-first city with 10% NPC buildings

**Context:** LeonTycoon's world originally generated filler buildings on every slab (2 per slab, 4,312 parts). Round-00 aerial evidence + user review: reads as a monotone checkerboard, fails Monopoly Tycoon fidelity (mt_08..mt_12 show varied low-rise city with breathing room), and visually buries player-built businesses.

**Choice:** ~90% of building slabs render as empty plots (paved, kerbed, subtle for-sale hint) until a player builds; ~10% carry permanent seeded NPC-run general-purpose buildings (café/newsstand/florist/barbershop/bookstore/deli) built from BuildingKit archetypes, low height bands, tagged `Ambience`, non-interactive in v1. Park (2x2) stays green.

**Alternatives considered:** (a) keep 100% filler with more variety — rejected: still monotone aerial, player builds don't stand out; (b) zero ambient buildings — rejected: city feels empty pre-players, street walls vanish at intersections.

**Consequences:** WorldGenPlan filler pass becomes plots+ambience pass; FillerClear must clear filler AND ambience parts on build; a seeded ambience-slab map is exposed (WorldGenPlan.isAmbienceSlab); businesses remain the visual protagonists. Recorded in games/leon-tycoon/design/DECISIONS.md revision 2026-12-01b. **Implemented** in `src/shared/WorldGenPlan.luau` (round-01+): every sellable slab is now an EMPTY PLOT (~90%, Plot tag + for-sale plate + district kerb) or an AMBIENCE slab (~11%, seeded, one kit-built or box-fallback NPC shop tagged Ambience, two-band walls + per-slab roof dressing + yawed footprints); all plan parts are named `Filler_<slabId>…` and removed on build by `server/systems/FillerClear.luau`; `plan()` returns plotCount/plotPartCount/ambienceCount/ambienceKitCount/ambienceFallbackCount stats. Deterministic (no RNG — hash-ranked per district).
