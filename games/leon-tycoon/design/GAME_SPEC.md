# LeonTycoon

> Build a business empire in a living shared city — one shop at a time, and each new shop must first prove itself with three profitable real-world days.

Spec revision: 1 · Scope: launch · Genre: management tycoon (tycoon recipe, variant-B management line + NPC customers) · Recipes: game-spec/references/genres/tycoon.md

Design authority: `CONTEXT.md` + `docs/adr/0001..0016` (grill-docs interview, 2026-12-01) + `docs/research/monopoly-tycoon-city-tycoon-research.md`. Where the tycoon recipe default conflicts with an ADR, the ADR wins (overrides logged in `design/DECISIONS.md`).

## §0 Identity

- **Fantasy:** "I turned one bakery on the docks into a city-wide empire — every shop earned its place."
- **Pillars (3):** 1) The city is alive — NPC citizens shop, commute and travel on the real clock. 2) Profit is earned, never given — the 3-profitable-day permit gate is the whole ladder. 3) Manage it or delegate it — every business runs hands-on or under a manager, online or offline, with identical rules.
- **Audience:** 9–16, tycoon/management players (Retail Tycoon 2, Restaurant Tycoon 2, Monopoly Tycoon nostalgics).
- **Platforms:** phone first (390×844 minimum), PC equally supported; gamepad navigation for panels.
- **Server:** up to **100 players** in one persistent shared city (ADR-003); competitive-coexist (rivalry for land and customers, no direct combat); private servers yes (same city, own instance rules).
- **Session target:** 15–30 min sessions, daily return cadence driven by the 06:00 settlement; the game is designed to be checked, not grinded.
- **Hook:** placing your free first shop in the first 2 minutes and watching your first citizens walk in — then the advisor telling you exactly when your first settlement lands (06:00 real time).

## §1 Loops

| Loop | Cadence | Player does | Gets |
|---|---|---|---|
| Core | seconds–minutes | Inspect a business, adjust price/stock/staff, watch citizens browse | Sales cash pops during open hours |
| Meta | daily (06:00 settlement) | Read the ledger, collect profit, reinvest: next slab, upgrades, campaign | Permit streak progress; capital |
| Long-term | days–weeks | Permit chain 1→10 businesses, district climb ★1→★5, block landlord empire, leaderboards | Empire + rank |

Pacing targets: first reward ≤ 40 s (signing bonus + first sale pop); first business placed ≤ 2 min; first settlement at the next 06:00 (real time); permit #2 after business #1 posts 3 consecutive profitable days; 10-business empire ≈ 30+ days of skilled play. There is **no rebirth/prestige layer** (replaced by the permit chain — recipe override).

## §2 Rules

- **R1 (World):** one persistent shared city; every state mutation is server-authoritative. World-state persists across servers via DataStore + MemoryStore; concurrent mutations serialize through a single authority.
- **R2 (Clock):** 1 game day = 24 real hours. Daily settlement at **06:00**. Day businesses trade **09:00–17:00**, night businesses **18:00–24:00**. The clock is injectable for tests (accelerated in QA only).
- **R3 (Land):** slabs are bought instantly at prestige-tiered list price (§6); 1 business per slab; ownership persists. Blocks can be leased (landlord) only by auction.
- **R4 (Permit chain):** business slot N+1 unlocks only when business N records **3 consecutive daily net profits** (ADR-005/006). Cap **10 businesses** per player in v1.
- **R5 (Profit):** `net = revenue − stockCost − wages − rent − utilities`, computed once per settlement; every business keeps a 7-day ledger ring (persisted).
- **R6 (Streak/decay):** a day with `net ≤ 0` resets that business's streak. 3 consecutive `net < 0` days → **declining** state: −10% effective quality per day (compounding) until the next profitable day. Buildings are never auto-destroyed.
- **R7 (Insolvency):** `cash < 0` at two consecutive settlements → assets surrendered to the city (slabs relisted, businesses cleared), player restarts with the starter package. This is the only forced-loss event.
- **R8 (Rent):** every business pays **10% of daily revenue** as block rent — to the block's landlord, or to the city treasury (sink) if unleased.
- **R9 (Auctions):** ★4/★5 blocks are lease-auction-only; any owned block can be forced to auction by any player (cooldown: 1 force per initiator per block per 24 h; ≤ 3 concurrent auctions city-wide; 120 s bidding with 15 s extension per bid).
- **R10 (Spoilage):** 50% of unsold stock is destroyed at each settlement (sell-out discipline).
- **R11 (Demand):** NPC citizens are the **only** revenue source; players never touch the ledger. Purchase share = price-band affinity × quality × prestige match × distance decay × (1 + campaign bonus). Player presence is cosmetic only.
- **R12 (Marketing):** ≤ 1 active campaign per business; 24 h duration; cost `100 × district stars`; +25% demand weight while active. In-game cash only.
- **R13 (Cost upgrades):** 3 permanent tracks × 3 tiers: Supplier −10%/tier wholesale, Utilities −15%/tier utility fees, Training −10%/tier wages (caps −30%/−45%/−30%).
- **R14 (Delegation):** staff slots gate service capacity; a **manager** (60/day wage) automates price + stock at 90% optimality. Delegation must sustain the permit gate offline (ADR-002).
- **R15 (Safety):** every remote validated (type/range/ownership/rate: 6 management actions per business per minute); no client-trusted economy values.
- **R16 (Offline):** the full city sim advances while players are away via deterministic seeded catch-up; offline yields are identical to in-session yields.

## §3 Content

**City (launch):** 8×6 = **48 blocks**, each a 7×7 grid of **8×8-stud slabs** (49/block, **2,352 slabs** total), 16-stud roads, a canal along the east edge with 2 bridges, a rail station (NE docks), and a 2×2-block central park. Districts:

| District | Blocks | ★ | Slab price | Citizen band mix (L/M/H) |
|---|---|---|---|---|
| Docks | 8 | 1 | 500 | 60/30/10 |
| Old Town | 12 | 2 | 1,500 | 45/35/20 |
| Midtown | 12 | 3 | 4,000 | 30/40/30 |
| Uptown | 10 | 4 | 10,000 | 20/40/40 |
| Parkside | 6 | 5 | 25,000 | 10/35/55 |

**Population (simulated):** 4,000 citizens (adult 55%, child 15%, teen 15%, retired 15%) distributed by district; ~300 tourist arrivals/day by rail. Demand units per citizen per day: food 1.0, snacks 0.4, meals 0.5, drinks 0.5, clothing 0.15, books 0.1, papers 0.3, entertainment 0.5. Tourists/day: meals 1.0, drinks 0.5, entertainment 1.0, **lodging 1.0**, snacks 0.3, papers 0.1.

**Business archetypes (12 launch; day/night split 7/5):**

| Archetype | Sells (commodity) | Window | Wholesale/unit | Suggested price | Stock cap/day | Staff | Wage/staff/day | Utility/day | Build cost | Unlock |
|---|---|---|---|---|---|---|---|---|---|---|
| Bakery | food | day | 2 | 5 | 60 | 2 | 20 | 10 | 800 | starter |
| Grocer | food | day | 3 | 6 | 80 | 3 | 20 | 15 | 1,000 | starter |
| Café | snacks | day | 2 | 6 | 50 | 2 | 20 | 12 | 900 | starter |
| Butcher | food | day | 4 | 8 | 50 | 2 | 20 | 15 | 1,200 | permit 2 |
| Newsstand | papers | day | 1 | 3 | 80 | 1 | 20 | 5 | 600 | permit 2 |
| Diner | meals | night | 5 | 12 | 60 | 3 | 22 | 20 | 1,800 | permit 2 |
| Clothes Store | clothing | day | 8 | 20 | 25 | 2 | 22 | 12 | 2,000 | permit 3 |
| Book Store | books | day | 5 | 12 | 30 | 1 | 20 | 8 | 1,500 | permit 3 |
| Bar | drinks | night | 3 | 9 | 70 | 2 | 22 | 18 | 1,600 | permit 3 |
| Cinema | entertainment | night | 4 | 12 | 100 | 3 | 22 | 30 | 4,000 | permit 5 |
| Theatre | entertainment | night | 6 | 18 | 60 | 3 | 25 | 25 | 5,000 | permit 6 + ★4+ district |
| Hotel | lodging | all | 10 | 35 | 20 | 4 | 25 | 40 | 8,000 | permit 8 |

Quality tiers per business: Q1 base, Q2 (+25% score, 2,500), Q3 (+50%, 10,000). Example healthy day (Bakery, full stock 60 × price 5 = 300 revenue; costs: stock 120 + wages 40 + utilities 10 + rent 30 = 200 → **net +100**).

**Cosmetics (launch, §10):** 3 building-skin families, rooftop decorations, name plates, fence styles, balloon follower.

## §4 Systems

### ClockSystem
- **Owns:** authoritative server time, day/window phase, settlement schedule; `src/shared/ClockLogic.luau` (pure, injectable for tests).
- **Client:** HUD clock chip (phase + next settlement countdown).
- **Remotes:** none (client reads synced phase). **Config:** SETTLEMENT_HOUR=6, DAY_WINDOW={9,17}, NIGHT_WINDOW={18,24}.
- **Depends on:** —. **Abuse:** nothing client-settable.

### CitySystem
- **Owns:** slab/block registry, ownership, district/prestige data; slab purchase; `src/shared/CityLogic.luau`.
- **Client:** slab price tags, owned-slab highlight, purchase prompt.
- **Remotes:** `CityBuySlabRequest(slabId)` → validate: slab free, player cash ≥ price, rate-limited; `CitySync(ownership snapshot)`.
- **Persists:** `slabs: {[slabId]: true}` per player; city slab registry in world-state store.
- **Config:** prices per §3; 1 business/slab. **Depends on:** ClockSystem, Data.
- **Abuse:** forged slabId, double-buy race → single-authority mutation + ownership check.

### MarketSystem
- **Owns:** citizen population, per-district per-commodity per-window demand pools, share scoring; `src/shared/MarketLogic.luau` (pure: pools + scoring, seeded).
- **Client:** crowd/car instanced pools (≤400 people, ≤120 cars) placed as a pure function of demand output; per-block "wanted service" poll view.
- **Remotes:** none for revenue (server-side only); `MarketPollRequest(blockId)` → read-only poll.
- **Persists:** none (recomputed deterministically from world state each tick; pools quantized to 1e-3).
- **Config:** population 4,000; need weights §3; distance decay halves at 2 blocks, zero at 6 (low band 8).
- **Depends on:** ClockSystem, CitySystem. **Abuse:** no client path to revenue.

### BusinessSystem
- **Owns:** placement, per-business config (price multiplier per commodity, stock order on/off, quality tier); `src/shared/BusinessLogic.luau`.
- **Client:** placement flow, management panel.
- **Remotes:** `BusinessPlaceRequest(slabId, archetype)` → validate permit availability, slab owned+empty, archetype unlocked; `BusinessConfigRequest(businessId, field, value)` → ranges (price ±50% of suggested, quality cost check), rate limit 6/min.
- **Persists:** `businesses: [{slabId, archetype, priceMult, stockAuto, quality, upgrades, staff, manager, campaignUntil, streak, decliningDays, ledger[7]}]`.
- **Depends on:** CitySystem, PermitSystem, Catalog. **Abuse:** placing on another's slab, impossible archetype unlock, NaN price → validator rejects.

### SettlementSystem
- **Owns:** the 06:00 settlement: stock purchase, spoilage (50%), wages, rent (10% revenue), utilities, ledger write, streak/declining updates, insolvency check; deterministic **chunked catch-up** for elapsed real time (ADR-002, ≤ 8 ms/frame budget).
- **Client:** settlement toast + ledger screen.
- **Remotes:** none (server-scheduled); settlement digest synced on join.
- **Persists:** ledger rings, `cash`, `lastSettledDay`, declining flags.
- **Config:** SETTLEMENT_HOUR=6, SPOILAGE=0.5, RENT_RATE=0.10.
- **Depends on:** ClockSystem, MarketSystem, BusinessSystem, StaffSystem. **Abuse:** rejoin timing manipulation → settlement idempotent per day index.

### StaffSystem
- **Owns:** staff counts, wages, manager automation; service capacity `= baseCap × (0.6 + 0.2×staffActive)`; manager auto-prices at 90% optimality.
- **Client:** staff panel (hire/fire/manager toggle). **Remotes:** `StaffRequest(businessId, action, count)`. **Persists:** staff fields in business record. **Config:** manager wage 60/day.
- **Depends on:** BusinessSystem. **Abuse:** negative counts, over-slot hire → clamped server-side.

### PermitSystem
- **Owns:** the permit chain (R4), archetype unlock gates, 10-business cap.
- **Client:** permit progress UI (per-business streak chips), unlock cards.
- **Remotes:** `PermitClaimRequest(slot)` → validate chain condition. **Persists:** `permits: number`.
- **Depends on:** SettlementSystem. **Abuse:** claim without 3-day streak → ledger is server truth.

### AuctionSystem
- **Owns:** block leases; premium-block auctions; force-auction with cooldowns (R9); timed bidding (120 s + 15 s per bid, ≤3 concurrent).
- **Client:** auction board UI, bid buttons (50/100/500 increments), gavel timer.
- **Remotes:** `AuctionStartRequest(blockId, kind)`, `AuctionBidRequest(auctionId, amount)` → validate cooldowns, concurrency cap, cash escrow.
- **Persists:** `blockLeases: {[blockId]: userId}` (winner), escrow released on loss.
- **Depends on:** CitySystem. **Abuse:** bid wars from broke players → escrow at bid time; cooldown spoofing → server timestamps.

### CampaignSystem
- **Owns:** marketing campaigns (R12): start/expire, cost, +25% weight.
- **Client:** campaign button in management panel with cost + countdown.
- **Remotes:** `CampaignStartRequest(businessId)` → validate cash ≥ cost, no active campaign.
- **Persists:** `campaignUntil` timestamp. **Depends on:** BusinessSystem, MarketSystem.

### UpgradeSystem
- **Owns:** cost-optimization tracks (R13), permanent tiered effects.
- **Client:** upgrade panel with tier costs/effects. **Remotes:** `UpgradeBuyRequest(businessId, track)` → validate tier < 3, cash. **Persists:** `upgrades: {supplier, utilities, training}` (0–3 each).
- **Depends on:** BusinessSystem, SettlementSystem.

### LeaderboardSystem
- **Owns:** two OrderedDataStore boards (ADR-015): business count; trailing-7-settlement portfolio average net ×100 (min 2 businesses). Written at each settlement (throttled, 6 s/key).
- **Client:** plaza leaderboard walls + panel. **Remotes:** read-only.
- **Depends on:** SettlementSystem, Data.

### AdvisorSystem
- **Owns:** contextual FTUE + budget guidance (ADR-012): next-best-action hints, "can this business clear its costs?" check (expected daily costs vs cash cushion), district/prestige explainers.
- **Client:** advisor card (bottom-left, one line at a time), arrow anchors.
- **Remotes:** none (derived from synced state). **Depends on:** all M1 systems.

### CosmeticsSystem
- **Owns:** equip/ownership of skins, decorations, name plates; server-validated visual state only (never touches the ledger).
- **Remotes:** `CosmeticEquipRequest(itemId)`. **Persists:** `ownedCosmetics`, `equipped`. **Depends on:** Data.

## §5 Data

```luau
export type BusinessRecord = {
	slabId: string, archetype: string,
	priceMult: number,          -- 0.5..1.5, × suggested price
	stockAuto: boolean, quality: number, -- 1..3
	upgrades: { supplier: number, utilities: number, training: number }, -- 0..3
	staff: number,              -- 0..slots, manager boolean stored as staff flag
	manager: boolean,
	campaignUntil: number,      -- os.time()
	streak: number,             -- consecutive net>0 days
	decliningDays: number,      -- consecutive net<0 days (3 → declining)
	ledger: { { day: number, revenue: number, stock: number, wages: number, rent: number, utilities: number, net: number } }, -- last 7
}

export type Profile = {
	version: number,            -- 1
	cash: number,               -- ≥ -softGrace, clamped at settlement
	slabs: { [string]: true },  -- owned slab ids
	businesses: { BusinessRecord }, -- ≤ 10
	permits: number,            -- claimed chain slots
	forceAuctions: { [string]: number }, -- blockId → last force os.time()
	ownedCosmetics: { [string]: true },
	equipped: { [string]: string },
	flags: { tutorialDone: boolean, advisorDone: boolean },
	settings: { music: boolean, sfx: boolean },
	redeemedCodes: { [string]: true },
	lastSettledDay: number,     -- city day index of last settled settlement
}
```

- **Store:** ProfileStore `"LeonTycoonProd_v1"`, key = `UserId`. Default new player: `cash 500`, empty everything else.
- **City world-state** (shared, not per-player): slab ownership, block leases, business records indexed by slab — DataStore `"LeonTycoonCity_v1"` (versioned document) + MemoryStore for hot coordination + MessagingService for cross-server invalidation; all mutations serialized through UpdateAsync on the city document.
- **Session-only:** crowd/car instances, auction UI state, escrow-in-flight, advisor hints.
- **Leaderboards:** OrderedDataStore `"LTY_BusinessCount_v1"`, `"LTY_AvgNet_v1"`.

## §6 Economy

**Currency:** Cash (soft only; no premium currency — ADR-013).

**Sources:** sales (citizen demand × captured share), signing bonus 200, daily reward (§11). **Sinks:** slab purchases, business build costs, wholesale stock, wages, rent (10% revenue), utilities, quality tiers, campaigns, cost-upgrade tiers, auction bids (escrowed → winner's payment).

**Curves (first 5 values):**
- Slab price: `500 × 3^(★−1)` → 500, 1,500, 4,500→**4,000 (district-tuned)**, 10,000, 25,000.
- Campaign cost: `100 × ★` → 100, 200, 300, 400, 500.
- Cost upgrades (each track): `1000 × 5^tier` → 1,000, 5,000, 25,000→**20,000** (cap tuned).
- Quality: Q2 2,500, Q3 10,000.
- Healthy-day targets: Bakery net +100 (starter), Diner net ≈ +150, Cinema net ≈ +250 at suggested prices with full staff — the gate must be passable at suggested prices with good placement, and breakable by bad pricing (±50%).

**Inflation guard:** demand pools are fixed by population (4,000 citizens); more shops = thinner shares (pooled competition, ADR-009), so late-game empires compete for the same demand rather than printing more. Rent (10%) scales revenue into a sink automatically.

## §7 World and art direction

- **Zones:** Central Plaza (spawn, advisor, leaderboard walls, auction board; 2×2 blocks around park), Docks + rail station (canal east edge, 2 bridges), Old Town, Midtown, Uptown, Parkside. Tags: `Slab`, `Block`, `District` (attribute `stars`), `PlazaSpawn`, `RailStation`, `AuctionBoard`, `LeaderboardWall`.
- **Scale:** slab 8×8 studs; buildings 1 slab footprint, heights 12–48 studs by archetype; roads 16 studs; R15 character ~5 studs; doors ≥ 8×5.
- **Art direction (ADR-014):** modern stylized-realistic — Roblox **Future lighting**, PBR materials (brick, plaster, glass, asphalt), warm palette: brick red `#B5482F`, cream `#F2E8D5`, slate roof `#4A5568`, canal teal `#2E8B8B`, park green `#5A8F4C`, brass accent `#D9A441`, asphalt `#3A3F46`. Day/night cycle driven by the **real server clock** (same clock as settlement): the city visibly opens at 09:00 and lights up at 18:00. Per-instance seeded variation (hue/height/detail) so no two bakeries look identical.
- **Reference shots (CORE-00, ≤ 12):** `mood-plaza` (spawn, golden hour), `zone-docks` (canal + rail), `zone-oldtown`, `zone-midtown`, `zone-uptown`, `zone-parkside`, `biz-bakery-day` (open shop, citizens browsing), `biz-bar-night` (neon night window), `settlement-ledger` (UI), `hud-phone`, `auction-board`, `leaderboard-wall`.
- **Asset sources:** built from parts + Studio generation (quota 50/month) for kit variation; Creator Store assets allowed only after backdoor scan (per AGENTS.md) + license note in `assets/CREDITS.md`.

## §8 UI and input

- **HUD:** cash (top center, large), clock chip with phase icon + "next settlement in H h M m" (top right), permit streak chips (per business, top-left stack), advisor card (bottom-left), business tracker button (bottom-right).
- **Screens:** Manage Business (price slider ±50%, stock auto toggle, staff hire/fire, manager toggle, quality buy, campaign button, upgrades, 7-day ledger table), City Map (district stars, slab prices, ownership), Auction Board (live auctions, bid buttons, cooldown status), Advisor (full tips), Settings, Cosmetics (equip/owned).
- **Input:** panels = tap/click (touch targets ≥ 56 px, ≥ 44 px logical), gamepad: left-stick navigate + `ButtonA` select; walk: default thumbstick/keyboard. Camera: orbit tycoon camera (wheel/pinch zoom 15–160 studs, pitch 20–75°).
- **Accessibility:** text ≥ 18 px on phone; colour never the only cue (streak chips show ✓/✗ glyphs); all screens closable with a single Back.

## §9 FTUE

1. **0–5 s:** spawn at Central Plaza; advisor greets with one line ("Welcome to LeonTycoon — your first shop is waiting"); no popups.
2. **5–20 s:** arrow + beacon walk (~40 studs) to the reserved starter slab (nearest free ★1–★2 slab, city-assigned).
3. **20–40 s:** pick a starter card — **Bakery or Grocer** — placed free with build-up animation; **+200 signing bonus** (cash 500 → 700). *First reward ≤ 40 s.*
4. **40–70 s:** advisor walks the three levers: accept suggested price (one tap), hire 2 staff (one tap), stock auto-order ON (default). Cost check shown: "your day costs ≈ 170; you hold 700".
5. **< 2 min:** ledger explainer card: settlement is **06:00 real time tomorrow**; 3 profitable days unlock your next permit. Return prompt registered. `tutorialDone` set.
6. **If placed before 09:00:** first citizens browse the open shop (crowd pool), cash pops on each sale. Daily reward available immediately after placement.
7. **Next-day 06:00:** join → settlement digest popup (yesterday's ledger line, streak ✓), arrow to the next affordable slab.

## §10 Monetization

| Item | Type | Price R$ | What it gives | Rule |
|---|---|---|---|---|
| Brick & timber skin family | Pass | 149 | Skin set for food/retail archetypes | Cosmetic only |
| Art-deco skin family | Pass | 149 | Skin set for night venues | Cosmetic only |
| Rooftop deco pack | Pass | 99 | 6 rooftop props | Cosmetic only |
| Name plate styles | Pass | 79 | 5 plate styles | Cosmetic only |
| Fence & planter styles | Pass | 99 | 5 plot-edge styles | Cosmetic only |
| Balloon follower | Product (repeatable equip, one-time buy) | 199 | Cosmetic follower | Cosmetic only |
| Neon sign editor | Pass | 299 | Custom shop sign text (filtered) | Cosmetic; text filtered |

- **Policy:** cosmetics-only (ADR-013) — **no cash, demand, permit or speed products, ever**; nothing paid touches the ledger. No paid random items (no odds/PolicyService path needed). Receipts idempotent via shared `ReceiptHandler`; products created by the user (Creator Dashboard / Open Cloud with explicit go-ahead), ids in `src/shared/Products.luau`. Prices are defaults; Managed Pricing may adjust regionally.

## §11 Social and retention

- **Leaderboards (ADR-015):** Business Count (desc); Portfolio average net per business — trailing 7 settlements, min 2 businesses, ×100 integers (desc). Plaza walls + panel.
- **Daily reward (7-day cycle, UTC):** day n pays `n × 50` cash (50…350), day 7 pays 350 + a free 24 h campaign token; one forgiven missed day.
- **Playtime rewards (per UTC day):** 10 min = 100, 20 min = 150, 40 min = 250 cash.
- **Settlement digest:** every join shows yesterday's per-business ledger summary (offline parity proof — R16).
- **Codes:** server table with expiry, 5/min limit, single-use per profile.
- **Group reward:** once, 200 cash + name plate style.
- **Visiting:** players walk the shared city freely; inspecting rival businesses shows revenue-ranked info only (no private ledger detail).

## §12 Analytics

- **Funnel:** Join → AdvisedStart → BusinessPlaced → FirstConfigDone → FirstSettlementSeen → FirstProfitDay → PermitUnlocked2 → CampaignStarted → UpgradeBought → LeaderboardSeen.
- **Economy events:** sources `Sale_<commodity>`, `Bonus_Signing`, `Reward_Daily/Playtime/Code/Group`; sinks `Slab_<district>`, `Build_<archetype>`, `Stock_<archetype>`, `Wages`, `Rent`, `Utilities`, `Quality`, `Campaign`, `Upgrade_<track>`, `Auction_<block>`. Report the balance the mutation returned; < 100 SKUs.
- **Custom:** `SettlementCompleted` (value = city day), `DecliningEntered`, `Insolvency`, `AuctionWon`, `ManagerHired`. Questions answered: where do players stall in the permit chain, median days to permit #2 (target ≤ 3.5), share of settlements with net>0 per archetype (balance evidence).

## §13 Technical budget

- Max players 100 (shared city). StreamingEnabled **on** (radius ~1,000 studs) — 2,352 slabs demand it.
- Cosmetic crowd ≤ 400 instanced people, ≤ 120 cars (ADR-009). No physical ore/stock — economy is analytic.
- Settlement catch-up: chunked ≤ 8 ms server/frame; full catch-up burst ≤ 2 s wall per rejoin; deterministic (seeded RNG, floats quantized 1e-3, command-log replay).
- Targets: server heartbeat ≥ 55 Hz, client ≥ 55 FPS (desktop) / ≥ 30 FPS (390×844 phone), no memory growth across 3 full settlement cycles in QA-accelerated time.

## §14 Decisions, assumptions and approvals

- **Interview answers:** the full grill-docs interview (16 ADRs, `docs/adr/0001..0016`) is the interview of record; `design/DECISIONS.md` maps each ADR → spec section and logs every tycoon-recipe override (shared city, management-station loop, permit chain instead of rebirth, full offline parity, cosmetics-only monetization, real-time pacing targets).
- **Approved high-impact choices (pending user sign-off):** data schema §5 (per-player profile + shared city document), product list §10 (cosmetics-only, prices above), paid random items **no**, content maturity expectation **Minimal** (management sim, no violence; not a social-hangout game), Studio generation allowed (50/month), Creator Store allowed (scanned), reference-image budget 12 via `roblox-reference-art`.
- **Out of scope for revision 1:** era/decade progression (ADR-011), convenience monetization tier (ADR-013 deferral), lease expiry terms, trade/player-to-player payments.
