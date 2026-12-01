# Monopoly-Tycoon-Style City Tycoon (Roblox)

A Roblox construction-and-management simulation inspired by Monopoly Tycoon (2001): players buy build slabs on a pre-authored city grid, run businesses and housing for profit, and unlock further construction by sustaining profit over time. Design interview in progress — terms below are pinned as they resolve.

## Language

**City grid**:
The pre-authored map a player builds on: roads, waterways, and concrete build slabs already placed; only buildings on slabs change.
_Avoid_: Map, board, terrain

**Persistent shared city**:
One shared world-state that all players inhabit and compete over; the same slabs, customers, and leases persist across every server instance (per-server capacity 100).
_Avoid_: Per-server shard, parallel plot, private instance

**Slab**:
A single purchasable concrete build plot on the city grid where one building may be erected. Must be road-adjacent.
_Avoid_: Plot, tile, lot

**Acquisition**:
How a player comes to own a slab: regular slabs are bought outright at list price (prestige-tiered per block); premium/contested slabs are resolved by public timed auction. Ownership carries the landlord layer — rent collected from every business on the block (owner exempt on their own businesses).
_Avoid_: Plot acquisition, claim, lease purchase

**Building**:
Any structure the player erects on a slab — a business or housing.

**Business**:
A player-owned, profit-generating building of a specific archetype (bakery, butcher, shop, etc.).
_Avoid_: Shop, store (those are archetype names, not the general term)

**Archetype**:
The category of a business or housing type; defines what it sells/provides, its stock capacity, business hours, utility costs, and its primary processes.
_Avoid_: Type, kind, blueprint

**Catalog**:
The roster of business archetypes a player can build; a config-driven table (commodities sold, stock capacity, business hours day/night, utility-cost profile, footprints, build-quality tiers) with no bespoke mechanics per row — archetypes differ by configuration only (ADR-010, ADR-011).
_Avoid_: Building list, roster, type list

**Housing**:
Residential buildings (houses/apartments) that earn rent and feed local demand for nearby businesses.
_Avoid_: House, apartment, residence (use only when the archetype is specifically houses)

**Operational lever**:
One of the fixed player-controllable inputs a business exposes — price, stock level, staffing (count/shift), and a single quality/upgrade lever. The same small set is shared by every archetype; archetypes differ by configuration, not by bespoke levers (ADR-010).
_Avoid_: Primary process, task, mechanic, dial

**Delegation**:
Tiered hiring of NPC staff to run a business automatically: staff cover shifts; a full manager automates the whole business at a ~±10% efficiency penalty. Wages plus the manager penalty are real cost dials that can push a business below the net-profit line (ADR-010).
_Avoid_: Autopilot, idle mode

**Offline simulation**:
Deterministic advancement of the whole city sim on the real clock (stock sells/spoils, staff work, revenue and costs accrue); elapsed real time is settled via a seeded command-log fast-forward applied to the shared world state, so every server converges on one state (ADR-002).
_Avoid_: Idle income, offline earnings, catch-up bonus

**Day**:
One game day equals 24 real-world hours, running 1:1 with the real clock (real-time, not compressed or accelerated).
_Avoid_: In-game day, compressed day, tick, turn

**Profit**:
Net profit after all costs at the daily settlement: revenue − wholesale stock − wages − rent − utilities. A business is "profitable" on a day only when this net figure is positive (ADR-005).
_Avoid_: Revenue, income, earnings (those are gross inflows, not the net line)

**Settlement ledger**:
The authoritative per-business daily record of revenue and each cost line (stock, wages, rent, utilities) and the resulting net profit; persisted and replayable via ADR-002's deterministic command-log.
_Avoid_: Daily report, profit log

**Permit chain**:
The sequential unlock gate: a player's business slot N+1 unlocks only after business N posts 3 consecutive profitable real-time days (net settlement, ADR-005); each business's own ledger gates the next slot, so empire depth equals the player's worst recent business (ADR-006).
_Avoid_: Unlock, level-up, progression ladder

**Streak**:
A single business's current run of consecutive profitable days (net settlement); it gates the permit chain, and one net-loss day resets it to zero (ADR-007).
_Avoid_: Chain, combo, progress bar

**Declining state**:
A recoverable business condition entered after 3 consecutive net-loss days: prestige/quality decay and fewer customers while it persists; clears by returning to a profitable day. The player may sell, refurbish, or demolish at any time — decline never forces a sale on its own (ADR-007).
_Avoid_: Failing, bankrupt business, dying store

**Insolvency**:
A whole-player state reached after 2 consecutive negative-cash midnight settlements — the only event that forces asset surrender. Per-business losses never liquidate a business directly (ADR-007).
_Avoid_: Bankruptcy, broke, going under

**Leaderboard**:
One of the two global, cross-server rankings written server-side at every daily settlement: (1) **business-count leaderboard** — descending by number of businesses per player; (2) **portfolio-profit leaderboard** — descending by each player's trailing-7-settlement average net profit per business (minimum two businesses to qualify; negative values legal; stored ×100 as OrderedDataStore integers) (ADR-015).
_Avoid_: High score, ranking board, scoreboard

**Supply and demand**:
The economy model: customer demand is allocated across competing businesses by price, quality, prestige match, distance, and complementary clustering, with damped city-level price drift on scarcity.

**Demand engine**:
The deterministic system that produces each business's daily revenue. Its customers are simulated NPC citizens — 5 citizen types × 3 salary bands — choosing stores by price, quality, prestige match, travel distance, and complementary clustering; player presence is cosmetic/social only and never touches the ledger (ADR-008).
_Avoid_: Customer AI, shopper simulation, player-as-customer

**Demand simulation granularity**:
The resolution at which the demand engine runs: revenue is a pooled diffusion pass over district and commodity demand (damped price elasticity) — never per-citizen economics — while a bounded cosmetic pool of instanced representative citizens (≈400) and cars (≈120) renders crowd movement as a pure function of settled demand output (ADR-009).
_Avoid_: Full agent simulation, per-citizen economy

**Marketing**:
A timed, bounded demand-side lever: a campaign that adds a temporary demand-weight modifier to the business's store-choice score (price/quality/prestige/distance, ADR-008/009) for a fixed duration, bought at a recurring in-game-currency cost (never Robux, ADR-013). Timed — not permanent — because demand is a shared-city zero-sum pool; a permanent boost would lock in an outsized share forever (ADR-016).
_Avoid_: Ad campaign, permanent boost, promotion

**Cost optimization**:
A permanent, tier-capped cost-side lever: reductions to a business's cost base (bulk/supplier contracts on wholesale stock, efficiency upgrades on utilities, staffing automation on wages) bought once and kept, capped per tier so no business reaches a zero cost base. In-game-currency only, invisible to competitors, and it doubles as the persistent economy's capital sink (ADR-016).
_Avoid_: Cost reduction, efficiency upgrade, supplier discount

**Starting conditions**:
The first-session handout: a free starter slab (restricted to low-prestige districts), a free first business chosen from a small starter archetype set, and a small cash cushion for the first daily settlement. A contextual advisor guides archetype choice and budget management (expected daily costs vs the cushion, prestige/district explanation) — soft guidance, never forced placement (ADR-012).
_Avoid_: Onboarding grant, starter kit, tutorial placement

**Monetization**:
The paid revenue surface of the game. For v1 it is cosmetics-only — building skins, decorations, and name plates with zero economy impact; no paid demand boost, no permit-chain bypass, and no convenience/speed-up tier until the advisor and marketing/cost-optimization systems exist (ADR-013).
_Avoid_: Pay-to-win, paid progression, speed-ups, boosts

**Graphics direction**:
The visual bar and style of the city: modern stylized-realistic — Roblox Future lighting, PBR materials, a period-flavored architecture kit, a strong day/night cycle tied to the real-time 1:1 clock (business hours are gameplay), per-instance building variation, and detail concentrated near player plots with LOD/imposters at distance; Fortnite-quality reference bar. Cosmetics (ADR-013) are reskins of the archetype kit, and the crowd/cars (ADR-009) stay the bounded instanced pools, PBR-dressed (ADR-014).
_Avoid_: MT-era period 3D, flat-shaded golden-hour, cartoony

## Open questions (ordered by leverage)

1. ~~**Time model**~~ — resolved: real-time 1:1 (ADR-001).
2. ~~**Plot acquisition**~~ — resolved: hybrid — list-price purchase for regular slabs, public timed auctions for premium/contested slabs, landlord rent on owned blocks (ADR-004).
3. ~~**Multiplayer stance**~~ — resolved: shared-city competition (ADR-003).
4. ~~**City & persistence**~~ — resolved: persistent shared city, per-server capacity 100 (ADR-003).
5. ~~**Permit streak**~~ — resolved: hard reset + decay, no per-business ejection; only whole-player insolvency forces asset surrender (ADR-007).
6. ~~**Delegation economics**~~ — resolved: operational middle — fixed archetype-agnostic levers (price, stock, staffing, one quality/upgrade) + tiered delegation with a ~±10% manager penalty (ADR-010).
7. **Session structure** — single persistent place vs hub — _deferred_: out of scope for the economy-design interview; to be pinned when the game shell is built (the join flow — one place vs a hub — does not change the economy ADRs). Offline progress rules are already settled deterministically (ADR-002).
8. ~~**Monetization**~~ — resolved: cosmetics-only for v1 — building skins, decorations, name plates; zero economy impact; no paid demand or gate bypass; convenience tier deferred (ADR-013).
9. ~~**Catalog scope for v1**~~ — resolved: focused v1 (~10–14 archetypes; day/night split mandatory; era progression deferred, table extensible) (ADR-011).
14. ~~**Starting conditions / first-session flow**~~ — resolved: free low-prestige starter slab + starter-set first business + cash cushion, with a guided budget/archetype advisor (ADR-012).
10. ~~**Leaderboard metric**~~ — resolved: two leaderboards — business count (desc) and trailing-7-settlement portfolio average net per business (min 2, negatives legal, ×100 integers) (ADR-015).
11. ~~**Demand engine**~~ — resolved: simulated NPC citizens are the sole revenue source; player presence is cosmetic/social only, never touches the ledger (ADR-008).
12. ~~**Demand simulation granularity**~~ — resolved: hybrid — pooled district/commodity demand diffusion with damped price elasticity is the sole ledger engine, plus a bounded cosmetic citizen pool (≈400/≈120 cars) derived from demand output (ADR-009).
13. ~~**Marketing & cost-optimization persistence**~~ — resolved: mixed — permanent tier-capped cost reductions (private margin improvement, the capital sink) + timed recurring-cost marketing campaigns (bounded temporary demand-weight boosts, because demand is a shared-city zero-sum pool) (ADR-016).
15. ~~**Graphics direction**~~ — resolved: modern stylized-realistic — Future lighting, PBR, period architecture kit, clock-driven day/night, per-instance variation, LOD/imposters, cosmetics-as-reskins (ADR-014).

All questions resolved except item 7 (Session structure), which is explicitly deferred above with reason.

## Decision index

- **ADR-001** — Time model: real-time 1:1 with the real clock (24-hour game day).
- **ADR-002** — Offline behavior: deterministic, seed-replayable offline simulation settled on rejoin.
- **ADR-003** — City persistence: one persistent shared city, 100 players per server.
- **ADR-004** — Slab acquisition: hybrid — list-price purchase for regular slabs, public timed auctions for premium/contested slabs, landlord rent on owned blocks.
- **ADR-005** — Profit definition: net profit at daily settlement (revenue − wholesale stock − wages − rent − utilities).
- **ADR-006** — Permit gate: per-business chain — slot N+1 unlocks after business N posts 3 consecutive profitable days.
- **ADR-007** — Streak reset (hard reset on a loss day), declining state (decay, not eviction), and whole-player insolvency (only event that forces asset surrender).
- **ADR-008** — Demand engine: simulated NPC citizens are the sole revenue source; player presence is cosmetic/social only.
- **ADR-009** — Demand simulation granularity: pooled demand diffusion (damped price elasticity) + bounded cosmetic citizen pool (≈400 people / ≈120 cars).
- **ADR-010** — Operational middle: fixed archetype-agnostic levers (price, stock, staffing, one quality/upgrade) + tiered delegation (~±10% manager penalty).
- **ADR-011** — Catalog scope: focused v1 (~10–14 archetypes, day/night split mandatory), era progression deferred.
- **ADR-012** — Starting conditions: free low-prestige starter slab + starter-set first business + cash cushion, guided budget/archetype FTUE advisor.
- **ADR-013** — Monetization: cosmetics-only for v1 (building skins, decorations, name plates; no economy impact, no paid gate bypass).
- **ADR-014** — Graphics: modern stylized-realistic (Future lighting, PBR, period architecture kit, clock-driven day/night, per-instance variation, LOD/imposters).
- **ADR-015** — Leaderboards: business count (desc) + trailing-7-settlement portfolio average net per business (min 2, negatives legal, ×100 integers).
- **ADR-016** — Marketing & cost optimization: mixed persistence — permanent tier-capped cost reductions (private margin improvement, capital sink) + timed recurring-cost marketing campaigns (bounded temporary demand-weight boosts).
