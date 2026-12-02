--!strict
-- src/shared/BusinessLogic.luau
-- Pure validation + cost math for placing and configuring a business (R4/R5/R13/R15).
--
-- Nothing here touches the DataModel, the player or the clock, and nothing is random: every
-- function is a total function of its arguments, so the server-side guards in BusinessSystem /
-- StaffSystem / UpgradeSystem are the same code the Lune specs exercise
-- (tests/business_logic.spec.luau). Content data (wholesale, wage, utility, build cost) is always
-- a PARAMETER — this module never requires Catalog, so a balance change never needs a code change.
--
-- Money is quantized to 1e-3 (the same precision the market pools use): percentages such as
-- `-10% / tier` or `-45% / tier` produce float noise (120 * 0.7 = 83.99999999999999), and a
-- ledger that reads "83.99999999999999" instead of "84" is a bug the player can see. Every value
-- returned in currency units passes through `quantize`.

local BusinessLogic = {}

-- ── Tunables (R4 / R13 / R8 / StaffSystem) ──────────────────────────────────────────────────────
-- Hard cap on businesses per player in v1 (R4: the permit chain gates slots, the cap stops it).
local MAX_BUSINESSES = 10
-- R13: 3 purchasable tiers per track (tier 0 = owned at build time, free).
local MAX_UPGRADE_TIER = 3
-- Price multiplier band around the archetype's suggested price (±50%).
local PRICE_MULT_MIN = 0.5
local PRICE_MULT_MAX = 1.5
-- R13 per-tier discounts: supplier -10% wholesale, training -10% wages, utilities -15% fees.
local SUPPLIER_DISCOUNT = 0.1
local TRAINING_DISCOUNT = 0.1
local UTILITIES_DISCOUNT = 0.15
-- StaffSystem: a manager automates stock/price for a flat daily wage.
local MANAGER_WAGE = 60
-- R8: every business pays 10% of daily revenue as block rent.
local RENT_RATE = 0.10
-- Upgrade price ladder: tier n costs 1000 * 5^n (5,000 / 25,000 / 125,000).
local UPGRADE_BASE_COST = 1000
local UPGRADE_COST_FACTOR = 5
-- Currency precision for every returned money figure.
local MONEY_EPSILON = 1000

BusinessLogic.MAX_BUSINESSES = MAX_BUSINESSES
BusinessLogic.MAX_UPGRADE_TIER = MAX_UPGRADE_TIER
BusinessLogic.PRICE_MULT_MIN = PRICE_MULT_MIN
BusinessLogic.PRICE_MULT_MAX = PRICE_MULT_MAX
BusinessLogic.MANAGER_WAGE = MANAGER_WAGE
BusinessLogic.RENT_RATE = RENT_RATE

-- ── Types ───────────────────────────────────────────────────────────────────────────────────────

-- Everything the server knows when a `BusinessPlaceRequest(slabId, archetype)` arrives.
export type PlaceParams = {
	-- Claimed permit-chain slots (R4); the caller has already folded it into `archetypeUnlocked`.
	permit: number,
	cash: number,
	slabOwned: boolean,
	slabEmpty: boolean,
	archetypeUnlocked: boolean,
	buildCost: number,
	businessesCount: number,
	-- Protected-park guard: true when the target slab's BLOCK is inside the central 2x2 park, i.e.
	-- `CityLogic.isParkSlab(slabId)` (or isParkCenter of the block) for the slab being built on. The
	-- layout owns that answer — this module stays index-free and engine-free — so the caller resolves
	-- it. Optional only for callers not wired for it yet: nil skips the guard instead of refusing
	-- every placement, and those callers still cannot reach park land, because CitySystem refuses to
	-- sell it and purges any park claim a saved registry brought back.
	parkBlock: boolean?,
}

-- R13 cost-optimization tiers, each 0..MAX_UPGRADE_TIER.
export type Upgrades = {
	supplier: number,
	utilities: number,
	training: number,
}

export type DailyCostParams = {
	-- Per-unit purchase cost of the archetype's commodity.
	wholesale: number,
	-- Units the business may stock per day (bound on `stockUnits`).
	stockCap: number,
	-- Units actually bought today; the caller decides via demand or the auto-order policy.
	stockUnits: number,
	wagePerStaff: number,
	-- Staff on shift, 0..slots.
	staff: number,
	utilityPerDay: number,
	upgrades: Upgrades,
	manager: boolean,
}

export type DailyCosts = {
	stock: number,
	wages: number,
	utilities: number,
	managerWage: number,
	total: number,
}

local function quantize(value: number): number
	return math.floor(value * MONEY_EPSILON + 0.5) / MONEY_EPSILON
end

-- ── Placement (R4 cap / protected park / ownership / archetype gate / cash) ──────────────────

--- Why a placement on park land is refused. Prose on purpose: it is the one refusal that ends up in
--- front of a player verbatim (QACommands' "placement refused: ..." and BusinessSystem's reply), and
--- "park blocks are protected" needs no translation. Mirrors CityLogic.PARK_PROTECTED_MESSAGE; the
--- two are asserted equal in tests/business_logic.spec.luau so they cannot drift.
local PARK_PROTECTED_MESSAGE = "park blocks are protected"

BusinessLogic.PARK_PROTECTED_MESSAGE = PARK_PROTECTED_MESSAGE

--- Validate a placement request. Returns `(true, nil)` or `(false, reasonCode)`.
--- Checks run cheapest-first and are reported as the first failing code, so the client can show
--- exactly one actionable message: "cap" (10 businesses), "park blocks are protected" (the slab is
--- inside the central park), "not-owned" (not your slab), "slab-occupied" (one business per slab),
--- "locked" (archetype permit gate), "cash".
function BusinessLogic.validatePlace(params: PlaceParams): (boolean, string?)
	if params.businessesCount >= MAX_BUSINESSES then
		return false, "cap"
	end
	-- Park land is nobody's building plot (round-01 critic: a business stood inside the park). This
	-- outranks the ownership checks on purpose — owning a park slab is a bug in the caller, and
	-- "not-owned" would hide it behind a message a QA run then "fixes" by granting the slab.
	if params.parkBlock == true then
		return false, PARK_PROTECTED_MESSAGE
	end
	if not params.slabOwned then
		return false, "not-owned"
	end
	if not params.slabEmpty then
		return false, "slab-occupied"
	end
	if not params.archetypeUnlocked then
		return false, "locked"
	end
	-- `params.cash` is a server mirror of the profile balance, never a client-supplied number.
	if params.cash < params.buildCost then
		return false, "cash"
	end
	return true, nil
end

-- ── Price configuration (BusinessConfigRequest: price ±50% of suggested) ───────────────────────

--- Clamp a stored price multiplier into the legal band, healing junk into a safe default.
--- nil or NaN (the classic `0/0` client exploit) becomes 1, i.e. the suggested price.
function BusinessLogic.clampPriceMult(value: number?): number
	if value == nil then
		return 1
	end
	if value ~= value then
		return 1
	end
	return math.clamp(value, PRICE_MULT_MIN, PRICE_MULT_MAX)
end

--- Validate a client-supplied price multiplier. Returns `(true, nil)` or `(false, reasonCode)`.
--- "nan" covers every non-finite value (NaN, ±inf) — nothing numeric to report — and "range" the
--- finite values outside [0.5, 1.5].
function BusinessLogic.validatePriceMult(value: number): (boolean, string?)
	local finite = value == value and value ~= math.huge and value ~= -math.huge
	if not finite then
		return false, "nan"
	end
	if value < PRICE_MULT_MIN or value > PRICE_MULT_MAX then
		return false, "range"
	end
	return true, nil
end

-- ── Quality tiers (Q1 base, Q2 +25% score, Q3 +50%) ────────────────────────────────────────────

--- Whether `tier` is a real quality tier: an integer 1..3.
function BusinessLogic.validateQuality(tier: number): (boolean, string?)
	if tier % 1 ~= 0 then
		return false, "tier"
	end
	if tier < 1 or tier > 3 then
		return false, "tier"
	end
	return true, nil
end

--- One-off cost of buying a quality tier; an unknown tier is a content bug, so it errors.
function BusinessLogic.qualityCost(tier: number): number
	if tier == 1 then
		return 0
	elseif tier == 2 then
		return 2500
	elseif tier == 3 then
		return 10000
	end
	error(`BusinessLogic.qualityCost: unknown quality tier {tier}`)
end

-- ── Cost-upgrade tracks (R13) ──────────────────────────────────────────────────────────────────

--- Price of the upgrade tier being BOUGHT (1..MAX_UPGRADE_TIER): 5,000 / 25,000 / 125,000.
--- Tier 0 is what the business boots with, so it is never purchasable — asking for it errors.
function BusinessLogic.upgradeCost(trackTier: number): number
	if trackTier % 1 ~= 0 or trackTier < 1 or trackTier > MAX_UPGRADE_TIER then
		error(
			`BusinessLogic.upgradeCost: tier {trackTier} outside 1..{MAX_UPGRADE_TIER} (content bug)`
		)
	end
	return math.floor(UPGRADE_BASE_COST * (UPGRADE_COST_FACTOR ^ trackTier))
end

-- ── Daily costs (R5 `net = revenue - stock - wages - rent - utilities`) ────────────────────────

--- The recurring costs of one business for one settlement day.
--- `stockUnits` is the caller's decision (demand or auto-order) and is clamped into
--- [0, stockCap] so a buggy caller can never buy more than the business can hold.
--- Each per-tier discount is linear and capped by MAX_UPGRADE_TIER (supplier/training 30%,
--- utilities 45% — R13).
function BusinessLogic.dailyCosts(params: DailyCostParams): DailyCosts
	local upgrades = params.upgrades
	local units = math.clamp(params.stockUnits, 0, params.stockCap)

	local supplierDiscount = SUPPLIER_DISCOUNT * upgrades.supplier
	local trainingDiscount = TRAINING_DISCOUNT * upgrades.training
	local utilitiesDiscount = UTILITIES_DISCOUNT * upgrades.utilities

	local stock = quantize(units * params.wholesale * (1 - supplierDiscount))
	local wages = quantize(params.wagePerStaff * params.staff * (1 - trainingDiscount))
	local utilities = quantize(params.utilityPerDay * (1 - utilitiesDiscount))
	local managerWage = if params.manager then MANAGER_WAGE else 0

	return {
		stock = stock,
		wages = wages,
		utilities = utilities,
		managerWage = managerWage,
		total = quantize(stock + wages + utilities + managerWage),
	}
end

--- Block rent on a day's revenue (R8): 10%, quantized like every other ledger figure.
-- A non-positive revenue earns no rent (a loss day must not pay the landlord a negative rent).
function BusinessLogic.rentFor(revenue: number): number
	return quantize(RENT_RATE * math.max(0, revenue))
end

-- ── Staff (StaffRequest: hire/fire within slots) ───────────────────────────────────────────────

--- Whether changing the staff count by `delta` keeps it inside [0, slots].
--- Firing past zero and hiring past the slot count are both refused rather than clamped, so the
--- server can tell the client its request was bogus.
function BusinessLogic.canHire(currentStaff: number, slots: number, delta: number): boolean
	local nextStaff = currentStaff + delta
	return nextStaff >= 0 and nextStaff <= slots
end

--- Largest staff count whose full daily wage bill fits in `cash` (advisor "you can afford N").
--- A non-positive wage is a content bug and yields 0 instead of dividing by zero.
function BusinessLogic.maxAffordableStaff(wagePerStaff: number, cash: number): number
	if cash <= 0 or wagePerStaff <= 0 then
		return 0
	end
	return math.floor(cash / wagePerStaff)
end

return BusinessLogic
