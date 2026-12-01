# Research — Monopoly Tycoon (2001) → Roblox City Tycoon

Date: 2026-12-01. Feeds the design phase (game-spec) for the user's Roblox city/business tycoon.
Sources: official online manual (archive.org full text), Wikipedia, IGN 8.2/10, GameVortex 85%, GamesFirst, GameSpot 8.5/10, Rock Paper Shotgun "The Making of: Monopoly Tycoon" (Clive Robert, Deep Red founder), plus the user's own LeonTycoon project (`E:\neo-tasks\leon-tycoon\LeonTycoon`, docs/design.md + docs/research/simulation-research.md).

---

## 1. What Monopoly Tycoon is

- **Construction & management simulation** (business sim), Deep Red Games / Infogrames, PC, Sep 2001 (US) / Nov 2001 (EU). Metacritic **85/100**; ~**2 million copies** sold by 2006 (still selling years later — classic tycoon long-tail). Nominated for AIAS "Online Gameplay" + "Game Play Engineering"; CGW special prize "Best Use of a License That Was Ignored". Scripted in **Lua** (a good omen for a Luau port).
- Premise: the Monopoly **board became a living 3D city**. No dice, no turns. You run a property + retail empire: build shops and apartments, serve citizens, lease blocks at auction, collect rent. Up to 6 players (5 AI or human) compete in the same city in real time.
- Lead designer's own framing: *"we're not building Monopoly anymore… we could have developed a Monopoly boardgame or a Tycoon game, but what we were desperately trying to do was make something in the middle… a social-sim and world-building game."*

## 2. Gameplay, logic & rules (from the official manual)

### 2.1 The city
- All classic Monopoly streets exist as **city blocks** (UK London-themed set) + 3 extra dock blocks, arranged in a fixed landscape around a central park. Blocks always in the same position; build-up varies per game.
- Each block = **7×7 grid of 49 building units**. Businesses occupy footprints (1–4+ units, vertical or horizontal).
- Blocks carry **natural Prestige, 1–5 stars** (Whitechapel/Old Kent Road/docks ★ … Mayfair & Park Lane ★★★★★). Prestige shapes who shops/lives there and rent levels.
- Pre-placed civic landmarks (hospital, university, airport, museum, zoo, stations…) exist for flavor/routing; **cannot be bought or built over**.
- **Waterfront/docks** are the cheap 1★ land — a water-side district with low prestige.

### 2.2 Citizens — the demand engine
- **5 citizen types**: Child, Teenager, Adult, Retired, Tourist.
- **3 salary bands** with distinct decision rules:
  - **Low income**: hunts lowest price; *deterred* by high-prestige blocks; **will travel far**.
  - **Medium income**: quality + bargain; seeks best prestige at reasonable price; **short travel range**.
  - **High income**: pays for prestige & quality; **won't travel far** unless nothing local.
- Kids/teens: sweets + entertainment (teens add music/videos in later decades). Adults: staples (bread, dairy) + furnishings + clothing. Retired: abbreviated adult demands. **Tourists**: arrive by rail, buy nighttime entertainment (theatre, restaurants), need hotel beds, buy souvenirs by day.
- Needs **evolve across decades** — technology introduces new products (videos, computers); the city and catalog must keep up.
- **Store-choice model** (this is the supply/demand core): a citizen picks a store by
  1. number of **complementary shops on the same block** (clustering = shopping destination),
  2. **travel distance** vs. their band,
  3. **price vs. their income**,
  4. **block prestige** match,
  5. **building quality** tier.
- The UI shows per-block **"most wanted service" polls** — the game tells you what citizens lack where. Intuitive plays are rewarded (e.g. news stands near rail stations at 6am catch commuters — the AI doesn't script this, demand timing does).

### 2.3 Time & the daily settlement loop
- **1 game day = 24 game hours ≈ 10 real minutes**, and equals **5 game years**. A **decade = 2 game days ≈ 20 minutes**. Music, cars and tech change per decade (1930 → 2030 in the longest scenarios).
- **Business hours matter**: daytime stores open **9:00–17:00**; nighttime entertainment **18:00–24:00**. Two monetization windows per day.
- **6:00 AM daily settlement** — all money moves at once: stores **restock (pay wholesale)**, **rent is paid & collected**, **utility bills charged**. Big empires bleed heavily at 6am; debt risk is real.
- **Spoilage: 50% of unsold stock spoils overnight** (even jewellery). Inventory discipline = "sell out every day". Overstocking is a profit leak; understocking loses sales.
- **Midnight bank check**: negative balance → 24-hour solvency warning; still negative next midnight → **ejected, assets surrendered to the city**.

### 2.4 Business operation
- ~40 retail/residential building types. Each type is defined by: **commodities sold, stock capacity per building unit, business hours (day/night), utility costs per unit, available footprints, build-quality tiers**.
- **Build quality** attracts richer clientele (low/med/high band targeting).
- **Per-store player controls: price and stock level** — undercutting rivals is the primary competitive weapon ("retail war": build next to an opponent, drop prices, out-quality them).
- **Refurbish**: convert a store into a different type sharing the same footprint (pivot when demand shifts).
- New stores built during the day are **instantly stocked**; built at night they start empty (spoilage protection).
- **Apartments**: housing with thin margins normally; strong when housing is scarce (commuters). Raising rent makes existing tenants **re-evaluate** housing choice. **Captive audience**: residents favor nearby shops — housing placement feeds your retail.
- 1930 starter catalog: Bakery (bread), Butcher (meat), Book Store, Café (snacks), Clothes Store, Doctor… Later decades add supermarkets, department stores, electronics, fast food, cinemas, theatres, hotels, etc. (decade-gated unlocks).

### 2.5 Property layer (the Monopoly in Monopoly Tycoon)
- **All block leases are bought/sold at public auction** — no private trades. Anyone can flag any block (even an opponent's, via an offer) for auction; 2-minute inspection countdown, then timed bidding (bid £50/£100/£500 increments, pass, or pull out; timer reset on each bid; timer expiry = removal).
- Winning = a **25-year lease = 5 game days** (~50 real minutes). Leases expire — the city stays "in a state of flux"; monopolies can be broken by timing.
- **Landlord income**: rent from **every business on the block** (owner exempt on own businesses); rent scales with block prestige × building size.
- **Landlord powers**: build **parks** (+1★ per 10 of 49 units parkland, cumulative citizen attraction), **24h exclusive building rights** after winning an auction, **buy out** any business on their block (flat fee by building value + rental history).
- **Monopoly (full color group)**: lets you build **hotels** (permanent once built; attract tourists = megabucks) and **take over any business** on your color blocks at seriously reduced cost.
- **Utilities (Electric, Gas, Water, Telecom)**: every business pays daily utility fees (business types have distinct usage profiles — arcades/cinemas burn electric; food prep burns gas/water; dept stores/doctors burn telecom). Owner receives **25% of one utility's take, 50/75/100%** as you own more. Income scales with city growth — a landlord/meta-economy play.
- **Railroads (4)**: flat **£800/day freight + £5 per passenger** in/out. **Citizens who can't find housing in the city commute out by rail** (housing shortage feeds rail income); tourists arrive by rail. Nearest-station routing.
- **Chance card** at end of each day: cash delta, instant free restock (can double a good store's day), or sabotage (bad publicity on an opponent's block).

### 2.6 Modes & progression
- Scenario ladder with 3 difficulty tiers (Bronze/Silver/Gold): first-to-X daily profit, sales races, net-worth races with deadlines, **mayoral elections** (positive cash flow + citizen love), **elimination** (least popular player ejected daily).
- **Sandbox** — originally locked behind the campaign; **massive complaint → patched to unlock immediately**. Players wanted to "keep fiddling in their little world" after winning. Lesson institutionalized at Deep Red: never gate the sandbox.

## 3. Developer post-mortem lessons (RPS interview, 2006)

- **License through signifiers, not rules**: keep block colors, street names, tokens — rebuild the mechanics for the platform. *"You always felt like you were playing Monopoly"* without playing Monopoly.
- **It's a social simulation, not a spreadsheet**: player feedback should come from **watching citizens** enjoy the café they're sitting in, not from graphs. *"Being a voyeur is where it's at."* People aren't passionate about "a bakery" — they're passionate about whether it's **liked** by its inhabitants.
- **Ship sandbox day one**; let players continue after victory conditions.
- Acknowledged failure: **too hardcore, steep learning curve**; click-following tutorials didn't teach the systems. (GamesFirst's 3★ review: player forced to wear store-manager + franchise-owner + corporate-magnate hats simultaneously = "a real job". Modern Roblox tycoons must delegate/abstract these layers.)

## 4. Your LeonTycoon baseline (what carries over)

The user's existing browser city-sim already implements the hard simulation parts (docs/design.md, docs/research/simulation-research.md):

- **Architecture**: pure-logic sim (no rendering deps) / board rendering split; **seeded deterministic RNG**; every mutation is a JSON **command** (event sourcing) with snapshots + replay/travel; all tunables in one validated balance table. → Maps directly to Luau modules + Lune headless specs in this repo's gate.
- **Economy**: pooled commodity markets (food/goods) with **damped price elasticity**; **RCI interconnected demand** (SimCity 4 lineage: jobs pull residents, population pulls commerce, retail pulls industry) — damped with base drift so loops can't death-spiral; **desirability/attractiveness → probabilistic migration** (UrbanSim pattern); resident lifecycle (age, work 18–65, retire, births/deaths); services coverage maps; land value + pollution influence maps; monthly budget.
- **Maps**: JSON grid definitions, roads pre-placed + water carve, **building requires road adjacency**; exact land-cell counts asserted by generator. 3 city sizes (780 → 3040 land cells).
- **Visuals today**: SunsetCity style — vertex-color flat-shaded low-poly, golden-hour ACES, per-instance building variation (seeded hue/size), instanced people & cars. Reference bar in `gauntlet/reference/` = **Fortnite-quality city builds** (Tilted Towers set) — the "high standards" the user wants exceed the current LeonTycoon look.

## 5. Design translation for the Roblox game

| User requirement | Source mechanic | Proposed shape |
|---|---|---|
| Pre-built city map: roads, waterways, **concrete slabs** | MT fixed block landscape + docks; LeonTycoon map JSON | Big authored city grid; roads & water baked, slabs = purchasable build plots; road adjacency rule retained |
| Build businesses/houses for profit | MT shops + apartments + landlord rent | Plot purchase → building of archetype X; daily settlement (revenue − wages − stock − rent − utilities = net profit, recorded per day) |
| Start with 1 business; next only after **3 days / 72h of profit** | (New pacing mechanic — closest genre analog: async timers) | Per-business daily P&L ledger at settlement; 3 consecutive net-positive days unlocks +1 build permit. Streak vs. cumulative, real-time vs. in-game days = **open question Q1/Q4** |
| Economy "feels like real world sims… supply and demand" | MT citizen store-choice model + LeonTycoon pooled markets | Hybrid: citizen/customer demand allocated across competing stores by **price, quality, prestige-match, distance, complementary clustering**; city-level price drift on scarcity (damped); per-block "wanted service" poll UI |
| Manage primary processes **or delegate** | MT per-store price/stock/hours; genre standard (Restaurant Tycoon 2 staff, Retail Tycoon 2) | Each business archetype exposes 2–4 primary processes (stock ordering, pricing, staffing/shifts, quality upgrades). Player can run them actively (mini-interactions, better efficiency) or **hire NPC staff** (wages eat margin, less optimal but AFK-safe) |
| High graphics bar, MT-style detail | MT period 3D city, day/night, cars/pedestrians; LeonTycoon golden-hour look; Fortnite ref set | Roblox: Future lighting, PBR materials, period architecture kit, day/night cycle, instanced pedestrians/traffic, per-instance building variation, interiors/street-level detail near player plots |

**Roblox-native decisions to make** (per-server vs persistent world, monetization, anti-exploit server authority) are captured in the open questions below and go through the grill → `design/GAME_SPEC.md` pipeline (per AGENTS.md workflow).

## 6. Open questions (→ grill-docs session)

1. **72-hour gate**: real-world hours (daily-login pacing, persistent progress) or compressed in-game days that pass in-session?
2. **City**: fictional authored grid (LeonTycoon-style) or real-city-inspired layout? Target size? One city per server instance, or a persistent shared city across servers?
3. **Multiplayer stance**: shared city competition for the same customers (MT rivalry), co-op, or parallel plots?
4. **Profit definition**: net after wages/rent/stock/utilities? Does a single loss-day reset the 3-day streak? Per-business or per-portfolio?
5. **Delegation economics**: NPC staff wages/levels/shift schedules; how much better is active play vs delegated?
6. **Session structure**: teleport-hub vs single persistent place; offline progress rules (spoiled stock? idle income?).
7. **Monetization**: game passes / developer products (cosmetics vs speed-ups) — and Roblox paid-random-item policy constraints.
8. **Catalog scope for v1**: how many business archetypes (MT had ~40; LeonTycoon 15)? Day/night split? Decade/era progression or single modern era?

## Next steps

1. Grill (griller) to resolve the open questions → `CONTEXT.md` + ADRs.
2. `game-spec` skill → `design/GAME_SPEC.md`, `design/features.json` build plan.
3. `build-game` skill for feature-by-feature implementation with the evidence rule.
