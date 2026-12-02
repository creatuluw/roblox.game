# Decisions — LeonTycoon

## Interview of record (2026-12-01)

The design interview was run as a grill-docs session before scaffolding. The full record lives in:

- `E:\roblox.game\CONTEXT.md` — glossary + decision index
- `E:\roblox.game\docs\adr\0001..0016` — one ADR per decision
- `E:\roblox.game\docs\research\monopoly-tycoon-city-tycoon-research.md` — Monopoly Tycoon (2001) mechanics research + LeonTycoon (browser prototype) analysis

ADR → spec mapping:

| ADR | Decision | Spec anchor |
|---|---|---|
| 001 | Real-time 1:1 clock (1 day = 24 h) | §2 R2, §4 ClockSystem |
| 002 | Deterministic offline simulation, yields = in-session | §2 R16, §4 SettlementSystem, LTY-16 |
| 003 | Persistent shared city, 100 players | §0 Identity, §4 CitySystem, §13 |
| 004 | Hybrid land: list-price slabs + auctions for premium/contested | §2 R3/R9, LTY-05, LTY-15 |
| 005 | Profit = net at daily settlement | §2 R5, LTY-08 |
| 006 | Permit gate is a per-business chain (3 profitable days) | §2 R4, LTY-11 |
| 007 | Hard streak reset + declining decay; insolvency only forced loss | §2 R6/R7, LTY-12, LTY-13 |
| 008 | NPC citizens are the sole revenue source | §2 R11, §4 MarketSystem |
| 009 | Pooled demand ledger + cosmetic citizen pool (≤400/≤120) | §4 MarketSystem, LTY-24 |
| 010 | Operational middle: price/stock/staff/quality levers; manager delegation ±10% | §2 R14, LTY-07, LTY-09 |
| 011 | Focused v1 catalog ~10–14 archetypes, day/night split, era progression deferred | §3 Content, §14 out of scope |
| 012 | Free starter slab + starter business + budget-guidance advisor | §9 FTUE, LTY-21, LTY-27 |
| 013 | Cosmetics-only monetization | §10 Monetization, LTY-31 |
| 014 | Modern stylized-realistic graphics, Future lighting, real-clock day/night | §7 World, LTY-25 |
| 015 | Leaderboards: business count + trailing-7 avg net (×100, min 2) | §11, LTY-19, LTY-20 |
| 016 | Marketing = timed campaigns; cost optimization = permanent capped tiers | §2 R12/R13, LTY-17, LTY-18 |

User-added requirements captured during the interview: two leaderboards (ADR-015), marketing features (ADR-016), cost-optimization features (ADR-016), budget guidance in the FTUE (ADR-012).

## Tycoon-recipe overrides (recipe default → LeonTycoon)

- Dropper/conveyor style A → **management-station line with NPC customers** (recipe variant B + Retail/Restaurant Tycoon 2 line) — the pitch and ADR-008/010 demand it.
- 12 auto-assigned ring plots → **one persistent shared city with slab purchase** (ADR-003/004).
- Rebirth prestige layer → **permit chain** (ADR-006) — no rebirth exists.
- Recipe monetization table (Auto Collect, 2× Cash, cash packs) → **cosmetics-only** (ADR-013).
- Recipe offline earnings (0.15 rate, 4 h cap) → **full deterministic offline parity** (ADR-002) — the defining feature of this game.
- Recipe pacing (first purchase ~10 s, tier 4 ~13 min) → **real-time pacing** (first reward ≤ 40 s, first settlement at next 06:00, permit #2 in 3 real days).
- Recipe item cost curve → **settlement economy**: archetype wholesale/wages/rent/utilities + player-set prices vs pooled demand (ADR-005/008/009).

## Auto-mode / default assumptions (how to change)

- City scale 48 blocks / 2,352 slabs; population 4,000 citizens — sized for a 100-player shared server within the §13 budget. Change: §3 numbers + regen world build.
- Slab prices (500…25,000) and archetype table (§3) are **starting defaults** to be tuned by playtests via Config tables; the §6 example (Bakery net +100/day) is the sanity anchor.
- Leaderboard avg ×100 integer scaling, min 2 businesses (ADR-015 reading B).
- Lease terms permanent in v1 (MT's 25-year expiry deferred) — revisit as a spec revision.
- Force-auction griefing limits (ADR-004 note): 1 force per initiator per block per 24 h, ≤ 3 concurrent auctions, 120 s + 15 s bidding — concrete values in R9; tune from playtests.
- Scope: **launch** (M0–M4).

## Approvals

- (pending) spec revision 1 approval by user — data schema §5, product list §10, asset policy §14.

## Revisions

- (none yet)

## Revision 2026-12-01b — Ambient city composition: plots-first + 10% NPC buildings (user decision)

**Change:** the world no longer fills every slab with generic filler buildings. Composition is now:

- ~90% of building slabs render as **empty plots** until a player buys and builds (paved + kerb + subtle "for sale" hint; owned plot shows owner color).
- ~10% of slabs (seeded, spread across districts, never the 2x2 park, never the starter slab cluster) carry **permanent NPC-run general-purpose buildings** — café, newsstand, florist, barbershop, bookstore, deli — built from BuildingKit archetypes at low height bands, tagged `Ambience`, non-interactive in v1 (they shape density and street feel, they are not businesses).
- Owned/played slabs use the full BuildingKit archetype models (Wave V1).

**Why:** aerial reference (mt_08..mt_12) reads as *varied low-rise city with breathing room*; a full carpet of identical filler boxes reads monotone and cheap (user, round-00 paste). Player-built buildings stay the visual protagonists; NPC buildings give the pre-player city life (ADR-009 vibe) and street-wall continuity at intersections.

**Applies to:** WorldGenPlan/WorldGen (filler pass → plots + ambience pass), CityLogic (isAmbienceSlab seeded map), BuildingsSystem (ambience models use kit), FillerClear (must clear both filler and ambience parts on the slab a player builds on).
