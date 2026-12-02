--!strict
-- src/shared/BusinessLogic.luau
-- Pure validation + cost math for placing and configuring a business (R4/R5/R13/R15), plus the
-- permit chain itself (R4 / ADR-006 / ADR-007): slot n+1 is claimable only when the business on
-- slot n has posted 3 consecutive profitable net settlements, capped at 10 slots.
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
--
-- ── R13 cost-optimization tracks (LTY-18) ───────────────────────────────────────────────────────
-- One permanent, tier-capped ladder per business (ADR-016: cost cuts are private margin, so they may
-- persist; marketing is timed and lives in MarketLogic).
--
--   track      | tier 1 | tier 2 | tier 3 | AC
--   supplier   |  x0.90 |  x0.80 |  x0.70 | stock cost      (-10% / tier, cap -30%)
--   utilities  |  x0.85 |  x0.70 |  x0.55 | utility fees    (-15% / tier, cap -45%)
--   training   |  x0.90 |  x0.80 |  x0.70 | wages           (-10% / tier, cap -30%)
--
-- The chain is LINEAR per tier (`1 - rate * tier`), which is what R13's "−10%/tier … caps
-- −30%/−45%/−30%" means and what LTY-18-AC1 asserts: Supplier tier 2 must read `x0.8` and
-- Utilities tier 3 must read `x0.55`. A geometric reading (`0.8^tier` / `0.55^tier`) would give
-- 0.64 and 0.166 for exactly those two cases, i.e. it would fail the acceptance criteria and blow
-- past the R13 caps — so `upgradeDiscount` is the one place that maps (track, tier) -> factor and
-- both the settlement cost math and the panel preview read it.
--
-- Prices (§6 "Cost upgrades (each track): 1000 x 5^tier -> 1,000, 5,000, 25,000 -> 20,000 (cap
-- tuned)", features.json LTY-18 "costs 1,000/5,000/20,000 per track"): tier 1 = 1,000, tier 2 =
-- 5,000, tier 3 = 20,000. Tier 3 is the tuned cap value, not 25,000, and it is the last tier — every
-- track is 3 tiers deep, so a fourth purchase is refused with `"cap"`.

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
-- R13 track ids, in panel order. The same three keys the §5 record stores in `upgrades`.
local UPGRADE_TRACKS = { "supplier", "utilities", "training" }
-- StaffSystem: a manager automates stock/price for a flat daily wage.
local MANAGER_WAGE = 60
-- R8: every business pays 10% of daily revenue as block rent.
local RENT_RATE = 0.10
-- R4 / ADR-006: consecutive PROFITABLE net settlements (ADR-005) a business must post before the
-- NEXT chain slot can be claimed. The proof always comes from that business's own ledger.
local PERMIT_STREAK_DAYS = 3
-- R4: the permit chain is the ladder to the 10-business cap, so the two caps are one number.
local MAX_PERMITS = MAX_BUSINESSES
-- Upgrade price ladder per §6: 1000 x 5^tier with the cap-tuned tier 3 -> 1,000 / 5,000 / 20,000.
-- Indexed by the tier being BOUGHT (1..MAX_UPGRADE_TIER); tier 0 is what the business boots with.
local UPGRADE_COSTS = { 1000, 5000, 20000 }
-- Currency precision for every returned money figure.
local MONEY_EPSILON = 1000

BusinessLogic.MAX_BUSINESSES = MAX_BUSINESSES
BusinessLogic.MAX_UPGRADE_TIER = MAX_UPGRADE_TIER
BusinessLogic.PRICE_MULT_MIN = PRICE_MULT_MIN
BusinessLogic.PRICE_MULT_MAX = PRICE_MULT_MAX
BusinessLogic.MANAGER_WAGE = MANAGER_WAGE
BusinessLogic.RENT_RATE = RENT_RATE
BusinessLogic.PERMIT_STREAK_DAYS = PERMIT_STREAK_DAYS
BusinessLogic.MAX_PERMITS = MAX_PERMITS
BusinessLogic.UPGRADE_TRACKS = UPGRADE_TRACKS
BusinessLogic.UPGRADE_COSTS = UPGRADE_COSTS

-- ── Types ───────────────────────────────────────────────────────────────────────────────────────

-- Everything the server knows when a `BusinessPlaceRequest(slabId, archetype)` arrives.
export type PlaceParams = {
	-- Claimed permit-chain slots (R4). This is the chain gate: slot n (n = businessesCount + 1)
	-- may only be built on once that slot has been CLAIMED, and a slot is only claimable after
	-- the previous business posted PERMIT_STREAK_DAYS profitable net settlements (ADR-006).
	-- `archetypeUnlocked` is the separate §3 archetype gate (unlockPermit <= permits).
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

-- ── Per-instance economics (charm / upkeep quirk) ──────────────────────────────────────────────
--
-- USER REQUIREMENT: no two businesses earn EXACTLY the same, even two of one archetype. ADR-002's
-- counterpart is that nothing may be drawn from placement-time randomness: a replay of a day has to
-- reproduce the ledger bit for bit, so every modifier is a pure function of the instance IDENTITY
-- (`archetypeId`, `slabId`) — the two values that are already in the save. Same slab, same shop,
-- same numbers forever; a rebuild after a sale lands on the same modifiers, which is what makes a
-- surrendered-then-rebuilt business reproducible in a spec (tests/business_logic.spec.luau).
--
--   charm        x0.950..x1.050  (101 steps of 0.001)  — the spot's pull: scales GROSS revenue
--   upkeepQuirk  x0.970..x1.030  ( 61 steps of 0.001)  — the building's quirks: scales the COST block
--
-- Both are deliberately small: the archetype content (wholesale, wage, price) stays the dominant term
-- and the player's levers (price, staff, upgrades) still dominate the outcome; the modifier only
-- breaks the tie between two shops built from the same catalogue row.
--
-- Where the two halves live: this module OWNS the derivation (and heals a save), SettlementLogic
-- APPLIES the result to money, so the panel estimate and the 06:00 settlement can never disagree.

export type Economics = {
	charm: number,
	upkeepQuirk: number,
}

--- A §5 record as far as its economics are concerned: the identity the derivation needs plus the two
--- cached modifiers. Every field is optional, so an old save (no `charm` / `upkeepQuirk`) and a
--- struct-typed caller both fit without an adapter.
export type EconomicsSource = {
	slabId: string?,
	archetype: string?,
	charm: number?,
	upkeepQuirk: number?,
}

--- The writable half of EconomicsSource, for the placement path: a record's identity is fixed when it
--- is created, so its modifiers are stamped once and never recomputed.
export type EconomicsFields = {
	charm: number?,
	upkeepQuirk: number?,
}

local CHARM_MIN = 0.95
local CHARM_MAX = 1.05
local QUIRK_MIN = 0.97
local QUIRK_MAX = 1.03
-- Steps of 0.001 across each band: 0..CHARM_STEPS -> 0.950..1.050, 0..QUIRK_STEPS -> 0.970..1.030.
local CHARM_STEPS = 100
local QUIRK_STEPS = 60
local CHARM_STEP = (CHARM_MAX - CHARM_MIN) / CHARM_STEPS
local QUIRK_STEP = (QUIRK_MAX - QUIRK_MIN) / QUIRK_STEPS
-- Domain salt: the economics stream must not be BuildingKit's visual seed (a shop's takings and its
-- window pattern are two independent draws, or a "lucky" shop would also look lucky).
local ECONOMICS_SALT = 0x9E3779B9
-- In-block lattice stride, coprime with the 101 charm bins, so the 49 slabs of one block take 49
-- DIFFERENT charm values. Neighbours are the comparison a player actually makes, and a pure hash of
-- two adjacent slab ids collides about 1% of the time — the lattice makes that impossible.
local BLOCK_STRIDE = 21
local BLOCK_JITTER_STEP = 7
local BLOCK_JITTER_COUNT = 5
local SLAB_SIDE = 7

-- Same pinned byte-sum hash as BuildingKit.hashId (exported here so a spec can assert the two agree).
local HASH_MODULUS = 100000
local HASH_MULTIPLIER = 31
local MIX_BITS = 0x100000000
local MIX_MULTIPLIER = 0x45D9F3B
local MIX_SHIFT = 16

BusinessLogic.CHARM_MIN = CHARM_MIN
BusinessLogic.CHARM_MAX = CHARM_MAX
BusinessLogic.QUIRK_MIN = QUIRK_MIN
BusinessLogic.QUIRK_MAX = QUIRK_MAX
BusinessLogic.CHARM_STEPS = CHARM_STEPS
BusinessLogic.QUIRK_STEPS = QUIRK_STEPS

--- Byte-sum string hash (h = (h * 31 + byte) % 100000). Same value on every platform.
function BusinessLogic.hashId(value: string): number
	local hash = 0
	for index = 1, #value do
		hash = (hash * HASH_MULTIPLIER + string.byte(value, index)) % HASH_MODULUS
	end
	return hash
end

--- 32-bit multiply, exactly (a plain `a * b` would need 64 bits, which a double cannot hold).
local function mul32(a: number, b: number): number
	local low16 = a % 65536
	local high16 = (a - low16) / 65536
	local low = low16 * b
	local high = (high16 * b) % 65536
	return (low + high * 65536) % MIX_BITS
end

--- Scatter a small integer across all 32 bits (lowbias32: xor-shift, multiply, three rounds).
local function scramble(value: number): number
	local x = math.floor(math.abs(value)) % MIX_BITS
	for round = 1, 3 do
		x = bit32.bxor(x, bit32.rshift(x, MIX_SHIFT))
		if round < 3 then
			x = mul32(x, MIX_MULTIPLIER)
		end
	end
	return x
end

--- The 32-bit economics seed of one instance: BOTH inputs matter, so one slab built twice with two
--- different archetypes gets two different draws ("the same corner, two different trades").
local function economicsSeed(archetypeId: string, slabId: string): number
	local combined = BusinessLogic.hashId(archetypeId) * HASH_MODULUS
		+ BusinessLogic.hashId(slabId)
		+ ECONOMICS_SALT
	return scramble(combined)
end

--- The 7x7 in-block coordinates of a slab id ("B21:S14" -> x 1, y 4) plus the block id itself. nil
--- for anything that is not a city slab id — a synthetic id (QA, a spec fixture) simply uses the
--- per-slab hash draw alone.
local function slabPoint(slabId: string): (number?, number?, string?)
	local blockId = string.match(slabId, "^(B%d%d):S%d%d$")
	local xText, yText = string.match(slabId, ":S(%d)(%d)$")
	if xText == nil or yText == nil then
		return nil, nil, nil
	end
	local x = tonumber(xText)
	local y = tonumber(yText)
	if x == nil or y == nil then
		return nil, nil, nil
	end
	if x < 1 or x > SLAB_SIDE or y < 1 or y > SLAB_SIDE then
		return nil, nil, nil
	end
	return x, y, blockId
end

--- The modifiers a business on `slabId` trading `archetypeId` earns. Deterministic: no clock, no RNG,
--- no DataModel — the same two strings give the same two numbers on every machine and every replay.
function BusinessLogic.economicsFor(archetypeId: string, slabId: string): Economics
	local seed = economicsSeed(archetypeId, slabId)
	local charmIndex = seed % (CHARM_STEPS + 1)
	local quirkIndex = bit32.rshift(seed, 7) % (QUIRK_STEPS + 1)

	-- In-block lattice. 21 and 101 are coprime, so `BLOCK_STRIDE * cell` walks 49 distinct bins across
	-- the 49 cells of one block, and the per-block jitter is a CONSTANT shift (so it keeps that property
	-- while stopping every block in the city from sharing one arithmetic progression). The base has to
	-- come from the BLOCK — a per-slab base plus a per-slab offset is just another hash, and two of the
	-- seven slabs behind each other would then be free to collide (measured: 34 of 49 distinct).
	local x, y, blockId = slabPoint(slabId)
	if x ~= nil and y ~= nil then
		local blockSeed = economicsSeed(archetypeId, blockId or slabId)
		local cell = (x - 1) * SLAB_SIDE + (y - 1)
		local jitter = (bit32.rshift(blockSeed, 13) % BLOCK_JITTER_COUNT) * BLOCK_JITTER_STEP
		charmIndex = (blockSeed + BLOCK_STRIDE * cell + jitter) % (CHARM_STEPS + 1)
	end

	-- No business is economically vanilla. charm x1.000 AND upkeep x1.000 is the one combination that
	-- would leave the arithmetic untouched, i.e. a shop the feature does not reach; it is nudged one
	-- quirk step (x1.001) instead. Deterministic, so a replay stays bit-exact.
	if charmIndex == CHARM_STEPS / 2 and quirkIndex == QUIRK_STEPS / 2 then
		quirkIndex = (quirkIndex + 1) % (QUIRK_STEPS + 1)
	end

	return {
		charm = quantize(CHARM_MIN + charmIndex * CHARM_STEP),
		upkeepQuirk = quantize(QUIRK_MIN + quirkIndex * QUIRK_STEP),
	}
end

--- The neutral pair: the unmodified arithmetic (pre-feature behaviour, and what a caller with no
--- identity at all — a fixture, a save whose identity is corrupt — falls back to).
function BusinessLogic.economicsBaseline(): Economics
	return { charm = 1, upkeepQuirk = 1 }
end

--- The economics a stored business actually trades with.
---
--- Precedence, and the migration story:
---   1. BOTH cached modifiers present and inside their bands  -> use them (the normal path: placement
---      stamped them, and the settlement must not re-derive what the record already answers).
---   2. otherwise, identity known                              -> derive it. A record written before
---      this feature (or by a tool that forgot the fields) therefore trades exactly like the same
---      business placed today: uniqueness reaches old saves instead of freezing them at 1.0, and
---      determinism is preserved because the derivation reads no state but the identity.
---   3. no identity, or junk that cannot be healed                  -> x1.000 / x1.000, i.e. the exact
---      pre-feature arithmetic (this is the literal "absent fields = 1.000" case).
function BusinessLogic.economicsOf(source: EconomicsSource?): Economics
	if source == nil then
		return BusinessLogic.economicsBaseline()
	end

	local charm = source.charm
	local quirk = source.upkeepQuirk
	if charm ~= nil and quirk ~= nil then
		local charmFinite = charm == charm and charm >= CHARM_MIN and charm <= CHARM_MAX
		local quirkFinite = quirk == quirk and quirk >= QUIRK_MIN and quirk <= QUIRK_MAX
		if charmFinite and quirkFinite then
			return { charm = quantize(charm), upkeepQuirk = quantize(quirk) }
		end
	end

	local slabId = source.slabId
	local archetypeId = source.archetype
	if slabId ~= nil and archetypeId ~= nil and slabId ~= "" and archetypeId ~= "" then
		return BusinessLogic.economicsFor(archetypeId, slabId)
	end

	return BusinessLogic.economicsBaseline()
end

--- Stamp the derived modifiers onto a fresh §5 record (the placement path, BusinessSystem). The
--- identity of a record never changes, so this runs exactly once per business.
function BusinessLogic.stampEconomics(
	target: EconomicsFields,
	archetypeId: string,
	slabId: string
): Economics
	local economics = BusinessLogic.economicsFor(archetypeId, slabId)
	target.charm = economics.charm
	target.upkeepQuirk = economics.upkeepQuirk
	return economics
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
--- "chain" (slot not claimed yet — R4), "locked" (archetype permit gate), "cash".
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
	-- R4 / ADR-006: business n may only be built once chain slot n has been claimed. Claimed, not
	-- earned: the 3-profitable-day proof happens at PermitClaimRequest, so a placement can never
	-- be the place where a player "skips" the gate. This reads `permits` (the same field
	-- QA `Permits.set` writes), so a QA run that claims slots can build them — round-03 critic.
	if params.permit < params.businessesCount + 1 then
		return false, "chain"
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

--- Price of the upgrade tier being BOUGHT (1..MAX_UPGRADE_TIER): 1,000 / 5,000 / 20,000 (§6).
--- Tier 0 is what the business boots with, so it is never purchasable — asking for it errors.
function BusinessLogic.upgradeCost(trackTier: number): number
	local cost = UPGRADE_COSTS[trackTier]
	if trackTier % 1 ~= 0 or cost == nil then
		error(
			`BusinessLogic.upgradeCost: tier {trackTier} outside 1..{MAX_UPGRADE_TIER} (content bug)`
		)
	end
	return cost
end

--- Whether `track` names a real R13 track ("supplier" | "utilities" | "training").
--- Type-guarded for the network boundary: a client string is never trusted past this check.
function BusinessLogic.isUpgradeTrack(track: string): boolean
	for _, known in UPGRADE_TRACKS do
		if known == track then
			return true
		end
	end
	return false
end

--- Cost factor the given tier applies to its track's cost base (R13): supplier/training
--- `1 - 0.10 * tier` (tier 2 -> 0.8, tier 3 -> 0.7), utilities `1 - 0.15 * tier` (tier 3 -> 0.55).
--- Tier is clamped into 0..MAX_UPGRADE_TIER so a corrupted save heals into the capped factor instead
--- of making costs negative; an unknown track is a content bug and errors loudly.
function BusinessLogic.upgradeDiscount(track: string, tier: number): number
	local rounded = if tier == tier then math.floor(tier + 0.5) else 0
	local safeTier = math.clamp(rounded, 0, MAX_UPGRADE_TIER)
	if track == "supplier" then
		return quantize(1 - SUPPLIER_DISCOUNT * safeTier)
	elseif track == "utilities" then
		return quantize(1 - UTILITIES_DISCOUNT * safeTier)
	elseif track == "training" then
		return quantize(1 - TRAINING_DISCOUNT * safeTier)
	end
	error(`BusinessLogic.upgradeDiscount: unknown upgrade track "{track}" (content bug)`)
end

export type UpgradeBuyParams = {
	-- the track the client asked for; validated against UPGRADE_TRACKS
	track: string,
	-- the tier the business OWNS right now (0..MAX_UPGRADE_TIER), read from the server-side record
	tier: number,
	-- the caller's profile balance, server mirror only (never a client number)
	cash: number,
}

export type UpgradeBuyResult = {
	ok: boolean,
	-- "track" (unknown track) | "tier" (not a whole tier in 0..MAX) | "cap" (tier 3 already held,
	-- LTY-18-AC1) | "cash" (balance below the next tier's price)
	reason: string?,
	-- tier AFTER the purchase; the OLD tier when refused
	tier: number,
	-- price charged (0 when refused); the panel shows it before the click as `upgradeCost(tier+1)`
	cost: number,
	-- cash after the charge; the OLD balance when refused
	cash: number,
	-- cost factor the NEW tier applies to that track (1 for a refused / tier-0 business)
	discount: number,
}

--- Validate + apply one `UpgradeBuyRequest(businessId, track)` (R13, LTY-18-AC1). Pure: the caller
--- writes `result.tier` / `result.cash` into the record and profile only when `result.ok`.
---
--- Upgrades are one-way and permanent (ADR-016) and each track stops at MAX_UPGRADE_TIER, so the
--- fourth purchase of a maxed track is refused with "cap" rather than clamped — the client is told
--- its request was bogus instead of being silently charged a second time for the same tier.
function BusinessLogic.buyUpgrade(params: UpgradeBuyParams): UpgradeBuyResult
	-- A NaN balance (a corrupted save, never a settled profile) must not read as "infinitely
	-- rich": every comparison against NaN is false, so it is healed to 0 before the cash check.
	local cash = if params.cash == params.cash then params.cash else 0
	local result: UpgradeBuyResult = {
		ok = false,
		reason = nil,
		tier = params.tier,
		cost = 0,
		cash = cash,
		discount = 1,
	}

	if not BusinessLogic.isUpgradeTrack(params.track) then
		result.reason = "track"
		return result
	end
	if params.tier % 1 ~= 0 or params.tier < 0 or params.tier > MAX_UPGRADE_TIER then
		result.reason = "tier"
		return result
	end
	if params.tier >= MAX_UPGRADE_TIER then
		result.reason = "cap"
		return result
	end

	local nextTier = params.tier + 1
	local cost = BusinessLogic.upgradeCost(nextTier)
	if cash < cost then
		result.reason = "cash"
		return result
	end

	result.ok = true
	result.tier = nextTier
	result.cost = cost
	result.cash = quantize(cash - cost)
	result.discount = BusinessLogic.upgradeDiscount(params.track, nextTier)
	return result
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

	-- One mapping from (track, tier) to cost factor, shared with the purchase guard and the panel.
	local stock = quantize(
		units * params.wholesale * BusinessLogic.upgradeDiscount("supplier", upgrades.supplier)
	)
	local wages = quantize(
		params.wagePerStaff
			* params.staff
			* BusinessLogic.upgradeDiscount("training", upgrades.training)
	)
	local utilities = quantize(
		params.utilityPerDay * BusinessLogic.upgradeDiscount("utilities", upgrades.utilities)
	)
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

-- ── Permit chain (R4 / ADR-006 / ADR-007) ─────────────────────────────────────────────────────
--
-- One ladder, two facts per rung:
--   * `claimed`  — the slot was bought (`permits >= slot`); something may be built there.
--   * `complete` — the business standing on that slot has posted PERMIT_STREAK_DAYS profitable
--                  NET settlements (ADR-005), which is what makes the NEXT slot claimable.
-- Slot 1 is the starter business, granted by the starting package (ADR-012): permits starts at 1.
--
-- Chain position is PLACEMENT order: BusinessSystem appends records and never reorders them, so
-- `businesses[n]` is the business standing on slot n. The helpers take scalars (slot, streak,
-- permits) rather than a record array: the caller owns the §5 record shape, this module owns the
-- rule, and Luau table types are invariant, so `{BusinessRecord}` is not a `{ChainRecord}`.

export type ChainEntry = {
	slot: number,
	streak: number,
	-- the slot is bought: `permits >= slot`
	claimed: boolean,
	-- the business here has earned the NEXT slot (streak >= PERMIT_STREAK_DAYS)
	complete: boolean,
}

--- One chain rung as the HUD and the claim gate read it. Scalars on purpose: the caller owns the
--- record shape (§5), this module owns the rule, so no engine table type has to be reshaped here.
function BusinessLogic.chainEntry(slot: number, streak: number, permits: number): ChainEntry
	local safeStreak = if streak < 0 then 0 else streak
	return {
		slot = slot,
		streak = safeStreak,
		claimed = slot <= permits,
		complete = safeStreak >= PERMIT_STREAK_DAYS,
	}
end

--- The §8 streak chip for one chain position: "2/3 profitable days" plus the ✓/✗ glyph.
--- Positive means "this business made money on its last settlement" — a net<=0 day resets the
--- streak to 0, so the chip flips to ✗ (ADR-007, round-03 legibility requirement). Colour is never
--- the only cue (§8), so the glyph is part of the pure contract, not the client's taste.
function BusinessLogic.streakChip(
	streak: number,
	required: number?
): {
	label: string,
	glyph: string,
	positive: boolean,
}
	local need = required or PERMIT_STREAK_DAYS
	local safeStreak = if streak < 0 then 0 else streak
	local positive = safeStreak > 0
	return {
		label = `{math.min(safeStreak, need)}/{need} profitable days`,
		glyph = if positive then "✓" else "✗",
		positive = positive,
	}
end

--- QA / save-consistency patch for ONE chain slot (R4/ADR-006): a slot that has already been
--- BOUGHT must not read as "pending", or a tester's `Permits.set 5` leaves the HUD showing five
--- unearned rungs (round-03 critic: "Permits.set 5 still does not claim the Hotel slot").
--- Returns the streak to store, or nil when nothing must change.
---
--- The gating slot (`slot >= permits`) is never patched: that business gates the next claim, so a
--- loss day there has to keep showing ✗ or the gate would read as passed when it is not.
function BusinessLogic.claimedSlotStreak(slot: number, streak: number, permits: number): number?
	if slot >= permits then
		return nil
	end
	if streak >= PERMIT_STREAK_DAYS then
		return nil
	end
	return PERMIT_STREAK_DAYS
end

export type PermitClaimParams = {
	-- claimed chain slots right now (profile `permits`, server truth)
	permits: number,
	-- the slot the client asks for, 1..MAX_PERMITS; only `permits + 1` is ever valid
	slot: number,
	-- streak of the business standing on slot `slot - 1` — the rung that proves this claim. 0 when
	-- that slot is empty: a player with no business cannot claim slot 2.
	streak: number,
	-- that business's slab, echoed back so the client can point at the right chip
	slabId: string?,
}

export type PermitClaimResult = {
	ok: boolean,
	-- "cap" (chain exhausted / slot past the cap) | "slot" (out of order or not a whole slot) |
	-- "chain" (the gating business has not posted PERMIT_STREAK_DAYS profitable days)
	reason: string?,
	-- permits AFTER the claim (unchanged when it is refused)
	permits: number,
	-- streak required / streak the gating business actually posted, for the refusal message
	required: number,
	streak: number,
	slabId: string?,
}

--- Validate + apply one `PermitClaimRequest(slot)` (R4, ADR-006). Pure: the caller writes
--- `result.permits` back into the profile only when `result.ok`.
---
--- The proof is the gating business's own net-profit streak: slot n is unlocked by the business on
--- slot n-1, so the gate is per-business and never portfolio-wide (ADR-006), and a loss day on
--- that business costs the full three days again (ADR-007).
function BusinessLogic.claimPermit(params: PermitClaimParams): PermitClaimResult
	local streak = if params.streak > 0 then params.streak else 0

	local result: PermitClaimResult = {
		ok = false,
		reason = nil,
		permits = params.permits,
		required = PERMIT_STREAK_DAYS,
		streak = streak,
		slabId = params.slabId,
	}

	-- 1. The cap is checked before the slot: the 11th claim of a full chain is refused because the
	--    chain is exhausted, not because the slot number looks odd (LTY-11-AC3).
	if params.permits >= MAX_PERMITS or params.slot > MAX_PERMITS then
		result.reason = "cap"
		return result
	end

	-- 2. Permits are bought one rung at a time, in chain order: a client cannot skip a slot.
	local wholeSlot = params.slot % 1 == 0
	if not wholeSlot or params.slot < 2 or params.slot ~= params.permits + 1 then
		result.reason = "slot"
		return result
	end

	-- 3. The chain proof: the business on the previous slot must have posted 3 profitable days.
	if streak < PERMIT_STREAK_DAYS then
		result.reason = "chain"
		return result
	end

	result.ok = true
	result.permits = params.slot
	return result
end

return BusinessLogic
