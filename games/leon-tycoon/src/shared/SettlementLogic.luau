--!strict
-- src/shared/SettlementLogic.luau
-- Pure daily-settlement math for ONE LeonTycoon business, plus the player-level cash rules
-- (design/GAME_SPEC.md R5 profit, R6 streak, R7 insolvency, R8 permit gate, R10 spoilage).
--
-- Engine-free and require-free on purpose: every input (revenue, units, staff, upgrades,
-- ledger) is a parameter, so tests/settlement_logic.spec.luau runs the whole day headlessly
-- through Lune and the server's 06:00 settlement can replay offline days deterministically
-- (ADR-002) with the same code path.
--
-- Money model (GAME_SPEC §3, healthy Bakery day):
--   net = revenue - stock - wages - utilities - rent, rent = 10% of revenue
--   revenue 300 - stock 120 - wages 40 - utilities 10 - rent 30 = net +100
--
-- Per-instance economics (ADR-002 / user requirement "no two businesses earn alike"): a business also
-- carries a `charm` multiplier on GROSS revenue (x0.950..x1.050) and an `upkeepQuirk` on the cost block
-- (x0.970..x1.030), both derived by BusinessLogic.economicsFor from (archetype, slabId) — never drawn
-- at placement time, so a replay stays bit-exact. They are applied here, not in MarketLogic: demand
-- share stays a clean function of price/quality/staff/district, and only money carries the flavour.
-- With both at x1 this file's arithmetic is exactly the pre-feature arithmetic (the healthy-day test
-- pins that, so every existing fixture keeps its numbers).
--
-- Every money term is quantized to 1e-3 BEFORE it is summed, so the ledger is bit-stable
-- across replays and platforms (GAME_SPEC §11 "floats quantized 1e-3").
--
-- Revenue arrives ALREADY declining-adjusted from MarketLogic: this module never re-applies
-- the declining factor to money, it only tracks the declining STATE (days counter).

export type Upgrades = {
	supplier: number,
	utilities: number,
	training: number,
}

export type LedgerEntry = {
	day: number,
	-- takings AFTER the spot's charm multiplier (what the ledger calls revenue). The modifiers
	-- themselves are NOT stored per entry: they are immutable per business, they already live on the §5
	-- record (`charm` / `upkeepQuirk`), and DataSystem.LedgerLine is the persisted ring's type — so the
	-- note is derived by SettlementLogic.charmNote(business charm) instead of being written 7x.
	revenue: number,
	stock: number,
	wages: number,
	rent: number,
	utilities: number,
	net: number,
}

export type SettleParams = {
	-- Day index of this settlement (ClockLogic.dayIndexAt), stamped on the ledger entry.
	day: number,
	-- Revenue for the day from MarketLogic, already multiplied by decliningFactor.
	revenue: number,
	-- suggestedPrice * priceMult; kept in the contract for v1 diagnostics / UI, not for rent.
	effectivePrice: number,
	-- Units actually sold (from MarketLogic) and units bought for the day.
	unitsSold: number,
	stockUnits: number,
	-- Optional auto-stock cap; when set, the day buys at most this many units.
	stockCap: number?,
	wholesale: number,
	staff: number,
	wagePerStaff: number,
	utilityPerDay: number,
	upgrades: Upgrades,
	manager: boolean,
	-- District stars: unused for rent in v1 (rent is always 10% of revenue).
	districtStars: number?,
	streak: number,
	decliningDays: number,
	-- Per-instance economics (BusinessLogic.economicsFor): `charm` scales GROSS revenue and
	-- `upkeepQuirk` scales the cost block (stock + wages + utilities; rent follows the revenue it is a
	-- share of). Absent = x1 = the exact pre-feature arithmetic, so a legacy save and every existing
	-- fixture settle to the same numbers they always did.
	charm: number?,
	upkeepQuirk: number?,
	-- Previous ledger entries, oldest first, at most LEDGER_SIZE of them.
	ledger: { LedgerEntry }?,
}

export type SettlementResult = {
	net: number,
	stock: number,
	wages: number,
	utilities: number,
	rent: number,
	-- takings the business actually banked (`revenue = gross x charm`), then the pre-charm gross, the
	-- charm multiplier applied to it, and the quirk the cost block paid
	revenue: number,
	gross: number,
	charm: number,
	upkeepQuirk: number,
	-- "charm +2.1%" / "charm -1.4%" / "charm exact" — the one line that explains a net the raw
	-- catalogue arithmetic cannot reproduce (ADR-002: the modifier is stated, never hidden).
	charmNote: string,
	upkeepNote: string,
	spoilageUnits: number,
	spoilageNote: string,
	streak: number,
	decliningDays: number,
	-- ADR-007: the business is in the declining state AFTER this settlement
	declining: boolean,
	ledger: { LedgerEntry },
}

export type CashResult = {
	cash: number,
	negativeStreak: number,
	insolvent: boolean,
}

export type SurrenderParams = {
	slabs: number,
	businesses: number,
}

export type SurrenderResult = {
	slabsRelisted: boolean,
	businessesCleared: boolean,
	starterRestored: boolean,
	-- R7 + ADR-012: what the surrendered player restarts with.
	cash: number,
	permits: number,
	-- ADR-012: the starter slab is free but restricted to ★1 (Docks) land.
	starterSlabStars: number,
}

--- The starting/surrender package (ADR-012 + R7): a free ★1 slab entitlement, the free starter
--- business (slot 1 of the permit chain) and a cash cushion for one settlement cycle.
export type StarterPackage = {
	cash: number,
	permits: number,
	starterSlabStars: number,
	-- the +200 signing bonus (§9) is granted at first placement, never on a surrender.
	signingBonus: number,
}

-- --- offline catch-up (ADR-002 / LTY-16) --------------------------------------------------------

--- The days one returning player replays, oldest first. `missed` is the true gap between his
--- `lastSettledDay` and today; `collapsed` is how many of the OLDEST missed days the cap dropped.
export type CatchUpPlan = {
	-- first day replayed (currentDay + 1 when there is nothing to replay)
	firstDay: number,
	-- newest day replayed (currentDay when there is nothing to replay)
	lastDay: number,
	days: { number },
	missed: number,
	collapsed: number,
}

--- One business's line in the join digest: what its own ledger says happened that day.
export type DigestLine = {
	slabId: string,
	archetype: string,
	revenue: number,
	-- stock + wages + rent + utilities, quantized; revenue - costs == net
	costs: number,
	net: number,
	-- Per-instance economics this business trades with (immutable, so one note explains every day of
	-- its ledger): "charm +2.1%" / "upkeep +0.8%" / "charm exact".
	charm: number,
	upkeepQuirk: number,
	charmNote: string,
	upkeepNote: string,
	-- the business's current profitable-day streak (its record's `streak` after the last settlement)
	streak: number,
	-- §8: the ✓/✗ glyph, never colour alone — true when the day earned a streak day (net > 0)
	streakOk: boolean,
	declining: boolean,
}

--- One settled day in the digest.
export type DigestDay = {
	day: number,
	lines: { DigestLine },
	net: number,
	-- businesses that traded profitably that day
	profitable: number,
}

--- What the digest reads from one business record: its ledger ring plus the state the line needs.
export type DigestSource = {
	slabId: string,
	archetype: string,
	ledger: { LedgerEntry },
	streak: number,
	decliningDays: number,
	-- Per-instance modifiers (BusinessLogic.economicsFor). Absent = x1, so a source that does not carry
	-- them gets "charm exact" instead of a wrong number.
	charm: number?,
	upkeepQuirk: number?,
}

export type Digest = {
	-- settled days, oldest first
	days: { DigestDay },
	-- ledger lines across every day (one per business per settled day)
	settlements: number,
	totalNet: number,
}

-- Landlord rent is a flat share of revenue (GAME_SPEC §3, R5).
local RENT_RATE = 0.10
-- Half of the unsold stock is destroyed at settlement (R10, sell-out discipline).
local SPOILAGE = 0.5
-- Flat daily wage of a hired manager, on top of staff wages.
local MANAGER_WAGE = 60
-- A business enters the declining state after this many consecutive loss days.
local DECLINE_THRESHOLD_DAYS = 3
-- Demand multiplier step once declining: -10%, compounding (first declining day is -10%).
local DECLINE_STEP = 0.9
-- Two consecutive negative settlements at 06:00 means insolvency (R7).
local INSOLVENCY_CONSECUTIVE = 2
-- Days of history kept per business (R5: a 7-day ledger ring).
local LEDGER_SIZE = 7
-- Cash a surrendered player restarts with, plus a free slab and starter business (R7).
local STARTER_CASH = 500
-- ADR-012: the free starter slab is confined to ★1 (Docks) land.
local STARTER_SLAB_STARS = 1
-- ADR-002 / LTY-16: bound on the offline replay. More missed days than this collapse to the most
-- recent window (the older ones are lost, never half-settled).
local CATCH_UP_MAX_DAYS = 30
-- ADR-002 frame budget: a catch-up settles ONE day per heartbeat, so a single day of settlement
-- work (measured well under this for a full city) never spans two heartbeats.
local CATCH_UP_BUDGET_MS = 8
-- ADR-002 wall budget for a full catch-up; past this the remaining days continue in the
-- background (still one day per heartbeat) instead of stretching the join.
local CATCH_UP_WALL_SECONDS = 2
-- Days kept in the join digest: the 7-day ledger ring (R5) is its backing store.
local DIGEST_DAYS = LEDGER_SIZE
-- Per-instance economics bands (BusinessLogic.CHARM_MIN..MAX / QUIRK_MIN..MAX). Duplicated as numbers
-- on purpose — this module stays require-free — and asserted equal to BusinessLogic's by the spec,
-- exactly like RENT_RATE / MANAGER_WAGE already are.
local CHARM_MIN = 0.95
local CHARM_MAX = 1.05
local QUIRK_MIN = 0.97
local QUIRK_MAX = 1.03

local SettlementLogic = {}

SettlementLogic.RENT_RATE = RENT_RATE
SettlementLogic.SPOILAGE = SPOILAGE
SettlementLogic.MANAGER_WAGE = MANAGER_WAGE
SettlementLogic.DECLINE_THRESHOLD_DAYS = DECLINE_THRESHOLD_DAYS
SettlementLogic.DECLINE_STEP = DECLINE_STEP
SettlementLogic.INSOLVENCY_CONSECUTIVE = INSOLVENCY_CONSECUTIVE
SettlementLogic.LEDGER_SIZE = LEDGER_SIZE
SettlementLogic.STARTER_CASH = STARTER_CASH
SettlementLogic.STARTER_SLAB_STARS = STARTER_SLAB_STARS
SettlementLogic.CATCH_UP_MAX_DAYS = CATCH_UP_MAX_DAYS
SettlementLogic.CATCH_UP_BUDGET_MS = CATCH_UP_BUDGET_MS
SettlementLogic.CATCH_UP_WALL_SECONDS = CATCH_UP_WALL_SECONDS
SettlementLogic.DIGEST_DAYS = DIGEST_DAYS
SettlementLogic.CHARM_MIN = CHARM_MIN
SettlementLogic.CHARM_MAX = CHARM_MAX
SettlementLogic.QUIRK_MIN = QUIRK_MIN
SettlementLogic.QUIRK_MAX = QUIRK_MAX
-- R4/ADR-006: the starting package grants the first permit slot (the free starter business).
SettlementLogic.STARTER_PERMITS = 1

--- Money quantization to 1e-3, half-up. Applied to every term before summing so replays
--- (offline catch-up, tests) reproduce the ledger bit-for-bit.
local function money(value: number): number
	return math.floor(value * 1000 + 0.5) / 1000
end

--- The same 1e-3 quantum, exposed to callers that sum settled money themselves (the catch-up
--- tally, a spec comparing a replayed run against a continuous control).
function SettlementLogic.quantize(value: number): number
	return money(value)
end

--- One per-instance modifier, healed into its designed band. nil / NaN / ±inf all mean "not there"
--- and give exactly x1 — the pre-feature arithmetic — while a saved value outside the band (a corrupt
--- or hand-edited profile) is clamped instead of being allowed to multiply the economy by 40.
local function modifier(value: number?, min: number, max: number): number
	if value == nil then
		return 1
	end
	if value ~= value or value == math.huge or value == -math.huge then
		return 1
	end
	return money(math.clamp(value, min, max))
end

--- The spot's charm multiplier applied to gross revenue, healed (see `modifier`).
function SettlementLogic.charmFactor(value: number?): number
	return modifier(value, CHARM_MIN, CHARM_MAX)
end

--- The upkeep quirk applied to the cost block, healed (see `modifier`).
function SettlementLogic.upkeepFactor(value: number?): number
	return modifier(value, QUIRK_MIN, QUIRK_MAX)
end

--- One decimal of a percent delta, without the float noise a raw `(factor - 1) * 100` carries.
local function percentText(delta: number): string
	local magnitude = math.abs(delta)
	if magnitude % 1 == 0 then
		return string.format("%d", magnitude)
	end
	return string.format("%.1f", magnitude)
end

--- "charm +2.1%" / "charm -1.4%" / "charm exact" — how one modifier reads on a ledger line.
local function modifierNote(prefix: string, factor: number): string
	local delta = money((factor - 1) * 100)
	if delta == 0 then
		return `{prefix} exact`
	end
	local sign = if delta > 0 then "+" else "-"
	return `{prefix} {sign}{percentText(delta)}%`
end

--- The charm adjustment of one settlement, ready for a ledger line (e.g. `charm +2.1%`).
function SettlementLogic.charmNote(charm: number?): string
	return modifierNote("charm", SettlementLogic.charmFactor(charm))
end

--- The upkeep-quirk adjustment of one settlement (e.g. `upkeep +0.8%`).
function SettlementLogic.upkeepNote(quirk: number?): string
	return modifierNote("upkeep", SettlementLogic.upkeepFactor(quirk))
end

--- Demand multiplier for a business in the declining state: 1 until DECLINE_THRESHOLD_DAYS
--- consecutive loss days, then DECLINE_STEP compounding per extra day (-10%, -19%, ...).
--- Quantized to 1e-3 so the market maths never carries float noise into revenue.
function SettlementLogic.decliningFactor(decliningDays: number): number
	if decliningDays < DECLINE_THRESHOLD_DAYS then
		return 1
	end
	return money(DECLINE_STEP ^ (decliningDays - DECLINE_THRESHOLD_DAYS + 1))
end

--- Units destroyed at settlement: SPOILAGE of whatever was stocked but not sold.
--- Auto-restock buys exactly what sold, so this is 0 on the default path; the manual-stock
--- path (v2) and over-ordering are what pay the sell-out discipline price.
function SettlementLogic.spoilageUnits(stockUnits: number, unitsSold: number): number
	local unsold = math.max(0, stockUnits - unitsSold)
	return money(unsold * SPOILAGE)
end

--- ADR-007: a business is in the declining state once it has 3 consecutive net-loss days.
--- Declining is recoverable and NEVER removes the business (no auto-eviction).
function SettlementLogic.isDeclining(decliningDays: number): boolean
	return decliningDays >= DECLINE_THRESHOLD_DAYS
end

--- Effective quality of a business under decline (ADR-007 / R6): the quality tier's score is
--- decayed 10% compounding per declining day (day 3 of the losses = -10%, day 4 = -19%, ...),
--- and restored in full the moment the business posts a net>=0 day (decliningDays back to 0).
--- `baseQuality` is the tier's score from Catalog (Q1 1.0, Q2 +25%, Q3 +50%), so callers pass
--- the tier score, not the tier number.
function SettlementLogic.effectiveQuality(baseQuality: number, decliningDays: number): number
	if baseQuality <= 0 then
		return 0
	end
	return money(baseQuality * SettlementLogic.decliningFactor(decliningDays))
end

--- The starting package a new player (and a surrendered one, R7) receives — ADR-012: a free ★1
--- slab entitlement, the free first business (permit slot 1) and a cash cushion.
function SettlementLogic.starterPackage(): StarterPackage
	return {
		cash = STARTER_CASH,
		permits = SettlementLogic.STARTER_PERMITS,
		starterSlabStars = STARTER_SLAB_STARS,
		signingBonus = 0,
	}
end

--- Settlement of one business's trading day: stock, wages, utilities, rent, net, spoilage,
--- streak / declining counters and the 7-day ledger ring.
---
--- Per-instance economics (ADR-002, BusinessLogic.economicsFor): `charm` multiplies GROSS revenue and
--- `upkeepQuirk` multiplies the cost block (stock + wages + utilities). Both are applied BEFORE the 1e-3
--- quantization of the term they belong to, so
---   net = round((gross x charm) - (stock + wages + utilities) x quirk - rent, 3)
--- with rent staying the landlord's 10% share of what the shop actually took. charm x1 / quirk x1 is
--- byte-identical to the pre-feature arithmetic, which is why every existing fixture still reads
--- 300 - 120 - 40 - 10 - 30 = +100.
---
--- Spoilage is computed BEFORE costs (it is a property of what was bought, not of the net);
--- the spoilage note is descriptive only — spoiled units are already paid for inside `stock`.
function SettlementLogic.settleBusiness(params: SettleParams): SettlementResult
	local buyUnits = params.stockUnits
	local cap = params.stockCap
	if cap ~= nil then
		buyUnits = math.min(buyUnits, cap)
	end

	local spoilage = SettlementLogic.spoilageUnits(buyUnits, params.unitsSold)
	local spoilageNote: string
	if spoilage > 0 then
		spoilageNote = `{spoilage} units spoiled at settlement`
	else
		spoilageNote = "no spoilage (restock matched sales)"
	end

	-- Per-instance modifiers, healed into their bands (nil = x1, the legacy arithmetic).
	local charm = SettlementLogic.charmFactor(params.charm)
	local quirk = SettlementLogic.upkeepFactor(params.upkeepQuirk)

	-- Cost terms, each quantized before summing. The quirk multiplies the whole recurring block, not the
	-- per-tier discounts: a quirky building is quirkier on top of whatever the upgrades already saved.
	local supplierMult = 1 - 0.1 * params.upgrades.supplier
	local stock = money(buyUnits * params.wholesale * supplierMult * quirk)
	local trainingMult = 1 - 0.1 * params.upgrades.training
	local managerWage = if params.manager then MANAGER_WAGE else 0
	local wages = money((params.wagePerStaff * params.staff * trainingMult + managerWage) * quirk)
	local utilitiesMult = 1 - 0.15 * params.upgrades.utilities
	local utilities = money(params.utilityPerDay * utilitiesMult * quirk)
	local gross = money(params.revenue)
	local revenue = money(gross * charm)
	local rent = money(RENT_RATE * revenue)

	local net = money(revenue - stock - wages - utilities - rent)

	local streak = if net > 0 then params.streak + 1 else 0
	local decliningDays = if net < 0 then params.decliningDays + 1 else 0

	local ledger: { LedgerEntry } = {}
	if params.ledger ~= nil then
		for _, entry in params.ledger do
			table.insert(ledger, entry)
		end
	end
	table.insert(ledger, {
		day = params.day,
		revenue = revenue,
		stock = stock,
		wages = wages,
		rent = rent,
		utilities = utilities,
		net = net,
	})
	while #ledger > LEDGER_SIZE do
		table.remove(ledger, 1)
	end

	return {
		net = net,
		stock = stock,
		wages = wages,
		utilities = utilities,
		rent = rent,
		revenue = revenue,
		gross = gross,
		charm = charm,
		upkeepQuirk = quirk,
		charmNote = SettlementLogic.charmNote(charm),
		upkeepNote = SettlementLogic.upkeepNote(quirk),
		spoilageUnits = spoilage,
		spoilageNote = spoilageNote,
		streak = streak,
		decliningDays = decliningDays,
		declining = SettlementLogic.isDeclining(decliningDays),
		ledger = ledger,
	}
end

--- Player cash after a settlement batch. `nets` is every settled business's net for the day;
--- the negative streak is what drives insolvency, so it is carried in explicitly.
function SettlementLogic.settleCash(
	cash: number,
	nets: { number },
	prevNegativeStreak: number?
): CashResult
	local total = 0
	for _, net in nets do
		total += net
	end
	local nextCash = money(cash + total)
	local negativeStreak = if nextCash < 0 then (prevNegativeStreak or 0) + 1 else 0
	return {
		cash = nextCash,
		negativeStreak = negativeStreak,
		insolvent = negativeStreak >= INSOLVENCY_CONSECUTIVE,
	}
end

--- The forced-loss event (R7): slabs relist to the city, the businesses are cleared and the
--- player restarts with the starter package (ADR-012: cash STARTER_CASH, permit slot 1, a free
--- ★1 slab entitlement).
--- Pure marker — the city layer performs the actual relist / clear / grant, so this function only
--- reports what the surrender hands back.
function SettlementLogic.surrenderValue(params: SurrenderParams): SurrenderResult
	local starter = SettlementLogic.starterPackage()
	return {
		slabsRelisted = params.slabs >= 0,
		businessesCleared = params.businesses >= 0,
		starterRestored = true,
		cash = starter.cash,
		permits = starter.permits,
		starterSlabStars = starter.starterSlabStars,
	}
end

-- --- offline catch-up (ADR-002 / LTY-16) -------------------------------------------------------

--- The day indices a returning player must replay: every day after `lastSettledDay` up to
--- `currentDay`, capped to the most recent `maxDays`. Deterministic and side-effect free, so the
--- server replays exactly what this returns and a spec can prove the window is contiguous.
---
--- Empty cases: a first-ever session (`lastSettledDay <= 0`, nothing to catch up from) and an
--- already-settled player (`lastSettledDay >= currentDay`) both return no days.
function SettlementLogic.catchUpWindow(
	lastSettledDay: number,
	currentDay: number,
	maxDays: number?
): CatchUpPlan
	local cap = if maxDays ~= nil and maxDays >= 1 then math.floor(maxDays) else CATCH_UP_MAX_DAYS
	if lastSettledDay <= 0 or lastSettledDay >= currentDay then
		return {
			firstDay = currentDay + 1,
			lastDay = currentDay,
			days = {},
			missed = 0,
			collapsed = 0,
		}
	end

	local missed = currentDay - lastSettledDay
	local firstDay = math.max(lastSettledDay + 1, currentDay - cap + 1)
	local days: { number } = {}
	for day = firstDay, currentDay do
		table.insert(days, day)
	end
	return {
		firstDay = firstDay,
		lastDay = currentDay,
		days = days,
		missed = missed,
		collapsed = missed - #days,
	}
end

--- Split a replay into heartbeat-sized chunks, preserving order (ADR-002: a long absence settles in
--- slices, not one giant tick). Never drops or duplicates a day; `perChunk` is at least 1.
function SettlementLogic.chunkDays(days: { number }, perChunk: number?): { { number } }
	local size = if perChunk ~= nil and perChunk >= 1 then math.floor(perChunk) else 1
	local chunks: { { number } } = {}
	local current: { number } = {}
	for _, day in days do
		table.insert(current, day)
		if #current >= size then
			table.insert(chunks, current)
			current = {}
		end
	end
	if #current > 0 then
		table.insert(chunks, current)
	end
	return chunks
end

--- Deterministic seed of one replay window (ADR-002 "seeded replay"). A settlement consumes NO
--- randomness, so this seed is recorded rather than drawn from: it labels the replay with the
--- player and the days it covered, and a future rule that needs randomness draws from a Random
--- seeded here so a replay stays identical to the live run.
function SettlementLogic.catchUpSeed(userId: number, firstDay: number, lastDay: number): number
	local seed = 17
	for _, value in { userId, firstDay, lastDay } do
		seed = (seed * 31 + math.abs(math.floor(value)) % 2147483647) % 2147483647
	end
	return seed
end

--- ADR-002's wall budget: has a catch-up used up its 2 s? (Past this the remaining days continue
--- in the background so the join is never held hostage by a month of missed days.)
function SettlementLogic.catchUpExhausted(elapsedSeconds: number, budgetSeconds: number?): boolean
	local budget = if budgetSeconds ~= nil and budgetSeconds > 0
		then budgetSeconds
		else CATCH_UP_WALL_SECONDS
	return elapsedSeconds >= budget
end

-- --- settlement digest (GAME_SPEC §11 "offline parity proof", LTY-16) --------------------------

--- The settled days the digest can show, oldest first: the union of the businesses' ledger days,
--- capped to the newest `limit` (the 7-day ring). Pure — the digest always reads persisted ledger
--- lines, never a second copy of the money.
function SettlementLogic.recentLedgerDays(sources: { DigestSource }, limit: number?): { number }
	local cap = if limit ~= nil and limit >= 1 then math.floor(limit) else DIGEST_DAYS
	local seen: { [number]: boolean } = {}
	local days: { number } = {}
	for _, source in sources do
		for _, line in source.ledger do
			if not seen[line.day] then
				seen[line.day] = true
				table.insert(days, line.day)
			end
		end
	end
	table.sort(days)

	local kept: { number } = {}
	local first = math.max(1, #days - cap + 1)
	for index = first, #days do
		table.insert(kept, days[index])
	end
	return kept
end

--- The join digest: one line per business per settled day, newest day last. A business that did not
--- trade on a day (placed later, or no ledger line) simply has no line for it. Lines inside a day
--- are ordered by slab id, so two runs of the same data produce the same payload byte for byte.
function SettlementLogic.digestFor(days: { number }, sources: { DigestSource }): Digest
	local ordered: { number } = {}
	for _, day in days do
		table.insert(ordered, day)
	end
	table.sort(ordered)

	local out: { DigestDay } = {}
	local settlements = 0
	local totalNet = 0
	for _, day in ordered do
		local lines: { DigestLine } = {}
		for _, source in sources do
			local entry: LedgerEntry? = nil
			for _, line in source.ledger do
				if line.day == day then
					entry = line
					break
				end
			end
			if entry ~= nil then
				local charm = SettlementLogic.charmFactor(source.charm)
				local quirk = SettlementLogic.upkeepFactor(source.upkeepQuirk)
				table.insert(lines, {
					slabId = source.slabId,
					archetype = source.archetype,
					revenue = entry.revenue,
					costs = money(entry.stock + entry.wages + entry.rent + entry.utilities),
					net = entry.net,
					charm = charm,
					upkeepQuirk = quirk,
					charmNote = SettlementLogic.charmNote(charm),
					upkeepNote = SettlementLogic.upkeepNote(quirk),
					streak = source.streak,
					streakOk = entry.net > 0,
					declining = SettlementLogic.isDeclining(source.decliningDays),
				})
			end
		end
		table.sort(lines, function(a: DigestLine, b: DigestLine): boolean
			return a.slabId < b.slabId
		end)

		local dayNet = 0
		local profitable = 0
		for _, line in lines do
			dayNet += line.net
			if line.streakOk then
				profitable += 1
			end
		end
		settlements += #lines
		totalNet = money(totalNet + money(dayNet))
		table.insert(
			out,
			{ day = day, lines = lines, net = money(dayNet), profitable = profitable }
		)
	end

	return { days = out, settlements = settlements, totalNet = totalNet }
end

return SettlementLogic
