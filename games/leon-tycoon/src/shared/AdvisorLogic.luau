--!strict
-- src/shared/AdvisorLogic.luau
-- The advisor's pure half: ONE next-best action plus the budget-guidance line (GAME_SPEC §4
-- AdvisorSystem, §9 FTUE step 4, ADR-012 override "budget guidance in the FTUE", LTY-21).
--
-- Nothing here touches the DataModel, a remote, a service or the clock: the client already holds
-- every number this module reads (its own cash, its own business records, the catalog row and the
-- city map) and the ManageViewModel day estimate is the same arithmetic the settlement uses. So the
-- advisor is a pure function of synced state — no AdvisorSystem remote exists (§4: "Remotes: none"),
-- and a hostile client cannot ask the server for advice it does not already own.
--
-- ── The acceptance line (LTY-21-AC1) ────────────────────────────────────────────────────────────
--   cash 700, a Bakery whose day costs 170 (60 units x wholesale 2 + wages 2 x 20 + utilities 10)
--     -> budget = "your day costs ≈ 170; you hold 700"
-- The "≈" is deliberate: `dayCost` is the FULL-STOCK day (the settlement's ceiling), not a forecast
-- of demand. The glyph is exported as `AdvisorLogic.APPROX` so a font problem is one edit, and the
-- spec asserts the string byte-for-byte.
--
-- ── The affordability invariant ────────────────────────────────────────────────────────────────
-- Every suggestion this module RETURNS satisfies `cost <= cash` (cash counted at 0 when negative),
-- and the two kinds of cost are kept apart on purpose:
--   * `cost`  — cash that leaves the wallet NOW (a slab, a campaign). Never above cash.
--   * recurring — a hire or an auto-order raises the DAILY bill. Those suggestions are dropped when
--     the raised bill would exceed the cash cushion (`canClearDayCosts`), because a recommendation
--     that bankrupts the player tomorrow is not advice.
-- A negative or NaN cash never produces a paid suggestion, and a NaN/inf dayCost heals to 0 rather
-- than poisoning the comparison (the same healing rule as ManageViewModel.healMult).
--
-- ── Order of advice (§9 FTUE 40-70 s, then the meta loop) ──────────────────────────────────────
--   1 price    "accept the suggested price"       (free, always the first lever the FTUE teaches)
--   2 staff    "hire 2 staff"                     (free up front, raises the daily wage bill)
--   3 stock    "turn auto stock-order on"         (free, keeps the shelves from emptying)
--   4 slab     "buy the next affordable slab"     (cash >= price + one day of costs)
--   5 campaign "start a campaign"                 (cash >= cost AND the portfolio is profitable)
--   0 costs    the caution line, only when the day costs exceed the cash on hand — it outranks every
--              lever because it is the one thing that can end a run (R7 insolvency)
--   9 hold     the last-resort line, so `suggestions` is never empty
-- Suggestions are sorted by (priority, id), so two calls with the same facts return the same order —
-- the card cannot flicker between equally ranked lines.

export type Upgrades = {
	supplier: number?,
	utilities: number?,
	training: number?,
}

--- One business as the advisor sees it. Superset-friendly: the client builds this from the §5 record
--- + the Catalog row (exactly what ManageViewModel.estimateDay already consumes), so no adapter.
export type BusinessFact = {
	-- Identity, for the card text. `name` is the catalog display name, falling back to `archetype`.
	slabId: string?,
	name: string,
	-- 0.5..1.5; anything but 1 is a price the advisor asks the player to accept or justify.
	priceMult: number?,
	staff: number?,
	staffSlots: number?,
	-- Daily wage of ONE extra staff member, when the caller knows it (Catalog wagePerStaff). Without
	-- it the hire suggestion is skipped: the advisor never recommends a cost it cannot price.
	wagePerStaff: number?,
	stockAuto: boolean?,
	-- Expected full-day costs: stock + wages + utilities from the settlement maths
	-- (ManageViewModel.estimateDay: `stock + wages + utilities` — the Bakery fixture is 170).
	dayCost: number?,
	-- Expected gross revenue if the whole stock sells at the chosen price (`estimateDay.revenue`).
	revenue: number?,
	-- Per-instance upkeep quirk (BusinessLogic.economicsFor, x0.970..x1.030). The day cost the caller
	-- passed already includes it (ManageViewModel.estimateDay applies it), so it is only needed to price
	-- an EXTRA hire truthfully — a quirky building pays quirk on the new wage too. Absent = x1.
	upkeepQuirk: number?,
	-- §5 ledger ring + streak, only used for wording (a business that never settled has no profit yet).
	ledgerDays: number?,
	streak: number?,
	-- R13 tiers, when known: they lower the day cost, so a hire priced at tier-0 wages over-estimates.
	upgrades: Upgrades?,
}

export type ProfileFacts = {
	cash: number?,
	businesses: { BusinessFact }?,
}

export type CityFacts = {
	-- Price of the cheapest slab the player could buy next (§6 curve). nil = unknown, no slab advice.
	nextSlabPrice: number?,
	-- Price of one campaign: 100 x district stars (R12). nil = no campaign advice.
	campaignCost: number?,
	-- Permits claimed, when the client knows it; the 10-business cap suppresses the slab advice.
	permits: number?,
}

export type Suggestion = {
	-- "price" | "staff" | "stock" | "slab" | "campaign" | "costs" | "hold"
	id: string,
	-- One line, ready for the advisor card (no markup, no newline).
	text: string,
	-- Cash the action costs NOW (0 for the free levers). Always <= cash in a returned list.
	cost: number,
	-- Lower runs first; see the order table in the header.
	priority: number,
	-- The action this suggestion is about (slab id), when it belongs to one business.
	slabId: string?,
	-- The day cost the advice assumes AFTER the action (equal to the current one for free levers).
	dayCost: number,
}

export type Advice = {
	-- The line the card renders first (`suggestions[1].text`, "" only for a defensive empty list).
	suggestion: string,
	-- Id of the top suggestion, so the UI can tint a caution differently from a chore.
	id: string,
	-- "your day costs ≈ 170; you hold 700" — the LTY-21-AC1 string.
	budget: string,
	-- Portfolio day costs today (sum of every business's dayCost).
	dayCost: number,
	cash: number,
	-- Does today's cash cover today's costs? The advisor's one health check.
	canClear: boolean,
	-- Every affordable suggestion, ordered (never empty).
	suggestions: { Suggestion },
}

-- "≈" — the AC's approximation mark. One constant so a font swap is a one-line fix.
local APPROX = "\u{2248}"
-- §9 FTUE: the counter wants two people behind it (capped by the archetype's slots).
local TARGET_STAFF = 2
-- R4: 10 businesses is the v1 cap, so no slab advice past it (mirrors BusinessLogic.MAX_BUSINESSES).
local MAX_BUSINESSES = 10
-- Lower = more urgent. "costs" outranks the levers (it is the run-ending state), "hold" is last.
local PRIORITY = {
	costs = 0,
	price = 1,
	staff = 2,
	stock = 3,
	slab = 4,
	campaign = 5,
	hold = 9,
}

local AdvisorLogic = {}

AdvisorLogic.APPROX = APPROX
AdvisorLogic.TARGET_STAFF = TARGET_STAFF
AdvisorLogic.MAX_BUSINESSES = MAX_BUSINESSES
AdvisorLogic.PRIORITY = PRIORITY

-- ── Number hygiene ────────────────────────────────────────────────────────────────────────────

--- A finite number, or `fallback` for NaN/inf/nil/wrong type (remote payloads are untrusted).
local function finite(value: unknown, fallback: number): number
	if type(value) ~= "number" then
		return fallback
	end
	local number = value :: number
	if number ~= number or number == math.huge or number == -math.huge then
		return fallback
	end
	return number
end

--- Round-half-up to a whole unit, keeping the sign (money is displayed in whole units here).
local function round(value: number): number
	if value >= 0 then
		return math.floor(value + 0.5)
	end
	return -math.floor(-value + 0.5)
end

local function groupInteger(value: number): string
	local digits = string.format("%.0f", math.floor(math.abs(value) + 0.5))
	local out = ""
	for index = #digits, 1, -1 do
		out = string.sub(digits, index, index) .. out
		if (#digits - index + 1) % 3 == 0 and index > 1 then
			out = "," .. out
		end
	end
	return out
end

--- "170" / "1,250" / "-25" — whole units, grouped, no currency sign (§9 keeps the card plain).
--- NaN/inf render as "0" rather than a lie, so the budget line can never read "≈ nan".
function AdvisorLogic.money(value: number?): string
	local safe = round(finite(value, 0))
	if safe < 0 then
		return "-" .. groupInteger(safe)
	end
	return groupInteger(safe)
end

--- The LTY-21-AC1 budget line: "your day costs ≈ 170; you hold 700".
--- With nothing to pay yet (no business, or a day cost of 0) the cost half is dropped instead of
--- reading "your day costs ≈ 0" at a player who has not built anything.
function AdvisorLogic.budgetLine(dayCost: number?, cash: number?): string
	local cost = round(finite(dayCost, 0))
	local pocket = round(finite(cash, 0))
	if cost <= 0 then
		return `you hold {AdvisorLogic.money(pocket)}`
	end
	return `your day costs {APPROX} {AdvisorLogic.money(cost)}; you hold {AdvisorLogic.money(pocket)}`
end

--- Can the cash on hand pay one full day of costs? (The advisor's only health check.)
function AdvisorLogic.canClearDayCosts(dayCost: number?, cash: number?): boolean
	return finite(cash, 0) >= finite(dayCost, 0)
end

--- Sum of every business's expected day cost (a NaN/infictitious line contributes 0).
function AdvisorLogic.totalDayCost(businesses: { BusinessFact }?): number
	local total = 0
	if businesses == nil then
		return 0
	end
	for _, business in businesses do
		total += math.max(0, finite(business.dayCost, 0))
	end
	return total
end

--- Sum of the expected revenue at the chosen prices (the campaign profitability input).
function AdvisorLogic.totalRevenue(businesses: { BusinessFact }?): number
	local total = 0
	if businesses == nil then
		return 0
	end
	for _, business in businesses do
		total += math.max(0, finite(business.revenue, 0))
	end
	return total
end

-- ── Advice inputs ────────────────────────────────────────────────────────────────────────────

local function nameOf(business: BusinessFact): string
	local name = business.name
	if type(name) == "string" and name ~= "" then
		return name
	end
	local slabId = business.slabId
	if type(slabId) == "string" and slabId ~= "" then
		return slabId
	end
	return "shop"
end

--- How many staff the FTUE wants at this business: two, capped by the counters it has.
local function staffGap(business: BusinessFact): number
	local slots = math.max(0, math.floor(finite(business.staffSlots, 0)))
	local staff = math.max(0, math.floor(finite(business.staff, slots)))
	local target = math.min(TARGET_STAFF, slots)
	if staff >= target then
		return 0
	end
	return target - staff
end

--- Day cost after hiring `count` people: the tier-0 wage is an over-estimate when training upgrades
--- are owned and the caller passed them (`units x wage x (1 - 0.1 x tier)`), so use the same factor.
--- The upkeep quirk multiplies the ADDED wage too: a quirky building pays quirk on every wage unit it
--- owes, so a hire priced at the unmodified wage would under-state the new bill by up to 3%.
local function dayCostAfterHire(business: BusinessFact, count: number): number
	local wage = finite(business.wagePerStaff, 0)
	if wage <= 0 or count <= 0 then
		return finite(business.dayCost, 0)
	end
	local upgrades = business.upgrades
	local tier = if upgrades ~= nil then math.max(0, finite(upgrades.training, 0)) else 0
	local factor = math.max(0, 1 - 0.1 * tier)
	local quirk = math.clamp(finite(business.upkeepQuirk, 1), 0.97, 1.03)
	return math.max(0, finite(business.dayCost, 0)) + wage * count * factor * quirk
end

local function priceIsOffSuggested(business: BusinessFact): boolean
	local mult = finite(business.priceMult, 1)
	return math.abs(mult - 1) > 1e-6
end

-- ── The advice ───────────────────────────────────────────────────────────────────────────────

--- Build one suggestion. Kept in one place so every line has the same field set.
local function makeSuggestion(
	id: string,
	text: string,
	cost: number,
	dayCost: number,
	slabId: string?
): Suggestion
	return {
		id = id,
		text = text,
		cost = cost,
		priority = PRIORITY[id] or PRIORITY.hold,
		slabId = slabId,
		dayCost = dayCost,
	}
end

--- Sort by (priority, id) — deterministic, so the card does not flicker between equal-rank lines.
local function ordered(list: { Suggestion }): { Suggestion }
	local sorted = table.clone(list)
	table.sort(sorted, function(a: Suggestion, b: Suggestion): boolean
		if a.priority ~= b.priority then
			return a.priority < b.priority
		end
		return a.id < b.id
	end)
	return sorted
end

--- The ordered suggestions for one player, already filtered by the affordability invariant.
--- Exported because tests assert the invariant over a fuzz grid, and because a "full tips" screen
--- (§8) will want the whole list, not only the top line.
function AdvisorLogic.suggestions(profile: ProfileFacts, cityFacts: CityFacts?): { Suggestion }
	local cash = finite(profile.cash, 0)
	local businesses: { BusinessFact } = profile.businesses or {}
	local dayCost = AdvisorLogic.totalDayCost(businesses)
	local canClear = AdvisorLogic.canClearDayCosts(dayCost, cash)
	local facts = cityFacts
	local list: { Suggestion } = {}

	-- 0. The one state that ends runs (R7): the day bill is bigger than the wallet. It outranks the
	--    levers on purpose — but the price lever stays available below it, because that is the fix.
	if #businesses > 0 and not canClear then
		table.insert(
			list,
			makeSuggestion(
				"costs",
				`Your day costs {APPROX} {AdvisorLogic.money(dayCost)} beat the {AdvisorLogic.money(
					cash
				)} you hold - raise a price or drop a hire`,
				0,
				dayCost
			)
		)
	end

	-- 1. Price: the first lever §9 teaches, and the fix for both thin margins and a red day bill.
	for _, business in businesses do
		if priceIsOffSuggested(business) then
			local mult = finite(business.priceMult, 1)
			table.insert(
				list,
				makeSuggestion(
					"price",
					`Accept the suggested price at your {nameOf(business)} (now {math.floor(
						mult * 100 + 0.5
					)}%)`,
					0,
					dayCost,
					business.slabId
				)
			)
		end
	end

	-- 2. Staff: two behind the counter (capped by the slots), only when the raised bill is covered.
	for _, business in businesses do
		local gap = staffGap(business)
		if gap > 0 and finite(business.wagePerStaff, 0) > 0 then
			local after = dayCostAfterHire(business, gap)
			local portfolioAfter = dayCost - math.max(0, finite(business.dayCost, 0)) + after
			if AdvisorLogic.canClearDayCosts(portfolioAfter, cash) then
				table.insert(
					list,
					makeSuggestion(
						"staff",
						`Hire {gap} staff at your {nameOf(business)} - day costs {APPROX} {AdvisorLogic.money(
							after
						)}`,
						0,
						portfolioAfter,
						business.slabId
					)
				)
			end
		end
	end

	-- 3. Auto stock-order: without it the shelves run dry and revenue stops mid-window.
	for _, business in businesses do
		if business.stockAuto == false and canClear then
			table.insert(
				list,
				makeSuggestion(
					"stock",
					`Turn on auto stock-order at your {nameOf(business)} so the shelves refill daily`,
					0,
					dayCost,
					business.slabId
				)
			)
		end
	end

	-- 4. Next slab: cash must cover the slab AND one day of the costs it comes with, so buying land
	--    never leaves the player unable to trade (the FTUE's "affordable" promise).
	local nextSlabPrice = finite(if facts ~= nil then facts.nextSlabPrice else nil, 0)
	local businessCount = #businesses
	if nextSlabPrice > 0 and businessCount < MAX_BUSINESSES then
		local cushion = if businessCount > 0 then dayCost else 0
		if cash >= nextSlabPrice + cushion then
			-- Wording follows the player's stage: the very first slab is the FTUE's step 2 (§9
			-- "arrow to the reserved starter slab"), later ones are the permit ladder.
			local text = if businessCount == 0
				then `Buy your first slab for {AdvisorLogic.money(nextSlabPrice)} - then pick a bakery or grocer`
				else `Buy your next slab for {AdvisorLogic.money(nextSlabPrice)} - cash {AdvisorLogic.money(
					cash
				)}`
			table.insert(list, makeSuggestion("slab", text, nextSlabPrice, dayCost))
		end
	end

	-- 5. Campaign: R12 spend buys +25% demand for 24 h, so it only pays when the portfolio is
	--    already profitable (§6: a loss day plus a campaign fee is a deeper loss).
	local campaignCost = finite(if facts ~= nil then facts.campaignCost else nil, 0)
	local revenue = AdvisorLogic.totalRevenue(businesses)
	if campaignCost > 0 and businessCount > 0 and revenue > dayCost then
		local cushion = if canClear then dayCost else 0
		if cash >= campaignCost + cushion then
			table.insert(
				list,
				makeSuggestion(
					"campaign",
					`Start a campaign for {AdvisorLogic.money(campaignCost)} - +25% demand for 24 h`,
					campaignCost,
					dayCost
				)
			)
		end
	end

	-- 9. Never leave the card empty: a player who owns nothing still gets a direction.
	if #list == 0 then
		table.insert(
			list,
			makeSuggestion(
				"hold",
				"Hold your line - the 06:00 settlement pays the day and unlocks your next permit",
				0,
				dayCost
			)
		)
	end

	return ordered(list)
end

--- The card's contents: the top suggestion, the AC budget line and the whole ordered list.
function AdvisorLogic.nextBestAction(profile: ProfileFacts, cityFacts: CityFacts?): Advice
	local cash = finite(profile.cash, 0)
	local businesses: { BusinessFact } = profile.businesses or {}
	local dayCost = AdvisorLogic.totalDayCost(businesses)
	local list = AdvisorLogic.suggestions(profile, cityFacts)
	local top = list[1]

	return {
		suggestion = if top ~= nil then top.text else "",
		id = if top ~= nil then top.id else "hold",
		budget = AdvisorLogic.budgetLine(dayCost, cash),
		dayCost = dayCost,
		cash = cash,
		canClear = AdvisorLogic.canClearDayCosts(dayCost, cash),
		suggestions = list,
	}
end

--- The slice of the §5 record + Catalog row this module consumes, in one call, so the client does
--- not have to remember which fields matter. A missing archetype still returns a fact (the raw id
--- is better than no advice); dayCost/revenue then default to 0 and only the free levers survive.
function AdvisorLogic.businessFact(record: {
	slabId: string,
	name: string?,
	priceMult: number?,
	staff: number?,
	staffSlots: number?,
	wagePerStaff: number?,
	stockAuto: boolean?,
	dayCost: number?,
	revenue: number?,
	ledgerDays: number?,
	streak: number?,
	upgrades: Upgrades?,
	upkeepQuirk: number?,
}): BusinessFact
	return {
		slabId = record.slabId,
		name = if type(record.name) == "string" and record.name ~= ""
			then record.name :: string
			else record.slabId,
		priceMult = finite(record.priceMult, 1),
		staff = math.max(0, finite(record.staff, 0)),
		staffSlots = math.max(0, finite(record.staffSlots, 0)),
		wagePerStaff = finite(record.wagePerStaff, 0),
		stockAuto = record.stockAuto ~= false,
		dayCost = math.max(0, finite(record.dayCost, 0)),
		revenue = math.max(0, finite(record.revenue, 0)),
		ledgerDays = math.max(0, finite(record.ledgerDays, 0)),
		streak = math.max(0, finite(record.streak, 0)),
		upgrades = record.upgrades,
		upkeepQuirk = math.clamp(finite(record.upkeepQuirk, 1), 0.97, 1.03),
	}
end

return AdvisorLogic
