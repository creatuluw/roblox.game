--!strict
-- src/shared/Catalog.luau
-- Static game-content catalog for LeonTycoon: business archetypes, quality tiers, districts, and the
-- archetype IDENTITY table (accent + signature marker + ground style + roof family — what makes each
-- archetype recognisable at a glance, LTY-23 extension).
-- Pure data plus lookups (engine-free), so it is unit-tested by tests/catalog.spec.luau via Lune.
-- Data is validated once at module init: bad content fails loudly instead of in the economy.
--
-- The identity table covers 18 ids: the 12 game archetypes plus 6 ambience ids (the NPC shop family
-- WorldGenPlan sprinkles over the plots — Cafe / Newsstand / Florist / Barbershop / BookStore / Deli —
-- and the three the family can grow into). BuildingKit keeps its own copy of the two fields it draws
-- (it must stay require-free), and tests/building_kit.spec.luau cross-checks the copies every run.
-- Hex values for the report/design review: brick #B5482F, canal teal #2E8B8B, park green #5A8F4C,
-- brass #D9A441, slate #4A5568 (GAME_SPEC §7 / ADR-014).

export type Rgb = {
	r: number,
	g: number,
	b: number,
}

export type Archetype = {
	id: string,
	-- Display name (human readable), `id` is the stable content key.
	name: string,
	commodity: string,
	-- Trading window: "day", "night" or "all".
	window: string,
	-- Per-unit purchase cost from the supplier.
	wholesale: number,
	-- Per-unit price the player is nudged to charge.
	suggestedPrice: number,
	-- Units that may be stocked per day.
	stockCap: number,
	staffSlots: number,
	wagePerStaff: number,
	utilityPerDay: number,
	buildCost: number,
	-- Minimum permit chain slot that unlocks this archetype (1..8).
	unlockPermit: number,
	-- OPTIONAL price elasticity override (round-05), as the exponent in units ∝ price^-e. When absent
	-- the archetype uses its commodity family's band entry (MarketLogic.PRICE_ELASTICITY: 1.2..1.5),
	-- which is what every fixture and every other archetype does. It exists because ONE archetype has
	-- to make the §6 promise real - "healthy at the suggested price, breakable by bad pricing (\u00b150%)":
	-- with a capacity-bound shop and a 1.2 exponent a max-price day earns MORE than the suggested
	-- price (the round-04 critic measured +175 against +117), so the price lever was decorative for
	-- the shop every new player owns first. A steeper exponent is what makes a gouging shop LOSE money.
	-- MarketLogic.effectiveElasticity heals it into [PRICE_ELASTICITY_MIN, PRICE_ELASTICITY_MAX].
	priceElasticity: number?,
}

export type QualityTier = {
	tier: number,
	scoreBonus: number,
	cost: number,
}

export type BandMix = {
	low: number,
	mid: number,
	high: number,
}

export type District = {
	id: string,
	name: string,
	blocks: number,
	-- Prestige stars, 1 (cheapest) .. 5 (exclusive).
	stars: number,
	slabPrice: number,
	bandMix: BandMix,
}

--- The six signature marks BuildingKit can mount above a shopfront's fascia. Each one draws a
--- different silhouette from the street (hollow ring, solid cube, stepped wedge, ball, rolled
--- diamond, pair of raked bars), so a player can learn an archetype by its mark alone.
export type IdentityMarker = "ring" | "cube" | "wedge" | "sphere" | "diamond" | "chevron"

--- The three ground-floor families BuildingKit draws (glass shopfront, kiosk stall, glazed lobby).
export type GroundStyle = "shopfront" | "stall" | "lobby"

--- The six roof silhouettes BuildingKit draws (GAME_SPEC §7 "distinct roof shape per family").
export type RoofFamily = "flat" | "parapet" | "pitched" | "awning" | "mansard" | "tower"

--- One archetype's CONSTANT visual identity: the layer that does NOT change between two instances
--- of the same archetype, so a player learns to read the city at a glance (LTY-23 extension).
--- The random layer (height ±25%, hue jitter ±4%, window pattern, door position, blade sign) is
--- drawn on top of this by BuildingKit; these four fields are never seed-dependent:
---   * `accent`      the fascia band + marker colour, a GAME_SPEC §7 palette colour,
---   * `marker`      the signature 3D mark mounted above the fascia,
---   * `groundStyle` the street-level shopfront family,
---   * `roofFamily`  the roof silhouette family.
export type ArchetypeIdentity = {
	accent: Rgb,
	marker: IdentityMarker,
	groundStyle: GroundStyle,
	roofFamily: RoofFamily,
}

local MIN_PERMIT = 1
local MAX_PERMIT = 8
local BAND_MIX_TOLERANCE = 0.001
local EXPECTED_ARCHETYPE_COUNT = 12
-- The band a per-archetype `priceElasticity` override may live in (round-05). Mirrors
-- MarketLogic.PRICE_ELASTICITY_MIN/MAX (this module stays require-free, so the numbers are
-- duplicated on purpose and tests/catalog.spec.luau cross-checks them against MarketLogic).
local ELASTICITY_MIN = 1.2
local ELASTICITY_MAX = 4
-- 12 game archetypes + 6 ambience-only ids (the small NPC shops WorldGenPlan sprinkles over the
-- city, plus three the ambience family can grow into). Every one of them must carry an identity.
local EXPECTED_IDENTITY_COUNT = 18

-- Ordered ids: `unlockedAt` and every other list-shaped lookup needs a deterministic order,
-- since a keyed table has none.
local ARCHETYPE_ORDER: { string } = {
	"Bakery",
	"Grocer",
	"Cafe",
	"Butcher",
	"Newsstand",
	"Diner",
	"ClothesStore",
	"BookStore",
	"Bar",
	"Cinema",
	"Theatre",
	"Hotel",
}

local ARCHETYPES: { [string]: Archetype } = {
	Bakery = {
		id = "Bakery",
		name = "Bakery",
		commodity = "food",
		window = "day",
		wholesale = 2,
		suggestedPrice = 5,
		stockCap = 60,
		staffSlots = 2,
		wagePerStaff = 20,
		utilityPerDay = 10,
		buildCost = 800,
		unlockPermit = 1,
	},
	Grocer = {
		id = "Grocer",
		name = "Grocer",
		commodity = "food",
		window = "day",
		wholesale = 3,
		suggestedPrice = 6,
		stockCap = 80,
		staffSlots = 3,
		-- ROUND-05 ECONOMY TUNING (the loss-day lever; the arithmetic is pinned by "round-05: a
		-- max-price Grocer day is a real loss" in tests/market_logic.spec.luau, and the module header
		-- of src/shared/MarketLogic.luau derives why a capacity-bound shop NEEDS its own exponent).
		-- The Grocer is the reference "thin grocery trade": three shifts on the floor (30/staff, not
		-- the 20 of a two-person Bakery) plus refrigeration/lighting at 25/day, so the fixed bill is
		-- 115/day and does NOT fall when a high price drives volume down.
		-- Its demand response is steeper than the food baseline (4.0 vs 1.2) because a citizen has a
		-- substitute within walking distance (the next grocer, the canal market stalls §7): a grocer
		-- that over-prices loses the CUSTOMER, not just the margin.
		-- Arithmetic at default staffing (3) and full shelf, Old Town scale:
		--   suggested 6.00 -> 80 units, revenue 480, stock 240, wages 90, utilities 25, rent 48  = +77
		--   max       9.00 -> 15 units, revenue 135, stock  45, wages 90, utilities 25, rent 13.5 = -38.5
		-- The per-instance charm/upkeep pair (x0.95..1.05 / x0.97..1.03) cannot flip either verdict:
		-- the worst roll still loses at max price and still keeps +44 at the suggested one.
		wagePerStaff = 30,
		utilityPerDay = 25,
		buildCost = 1000,
		unlockPermit = 1,
		priceElasticity = 4,
	},
	Cafe = {
		id = "Cafe",
		name = "Cafe",
		commodity = "snacks",
		window = "day",
		wholesale = 2,
		suggestedPrice = 6,
		stockCap = 50,
		staffSlots = 2,
		wagePerStaff = 20,
		utilityPerDay = 12,
		buildCost = 900,
		unlockPermit = 1,
	},
	Butcher = {
		id = "Butcher",
		name = "Butcher",
		commodity = "food",
		window = "day",
		wholesale = 4,
		suggestedPrice = 8,
		stockCap = 50,
		staffSlots = 2,
		wagePerStaff = 20,
		utilityPerDay = 15,
		buildCost = 1200,
		unlockPermit = 2,
	},
	Newsstand = {
		id = "Newsstand",
		name = "Newsstand",
		commodity = "papers",
		window = "day",
		wholesale = 1,
		suggestedPrice = 3,
		stockCap = 80,
		staffSlots = 1,
		wagePerStaff = 20,
		utilityPerDay = 5,
		buildCost = 600,
		unlockPermit = 2,
	},
	Diner = {
		id = "Diner",
		name = "Diner",
		commodity = "meals",
		window = "night",
		wholesale = 5,
		suggestedPrice = 12,
		stockCap = 60,
		staffSlots = 3,
		wagePerStaff = 22,
		utilityPerDay = 20,
		buildCost = 1800,
		unlockPermit = 2,
	},
	ClothesStore = {
		id = "ClothesStore",
		name = "Clothes Store",
		commodity = "clothing",
		window = "day",
		wholesale = 8,
		suggestedPrice = 20,
		stockCap = 25,
		staffSlots = 2,
		wagePerStaff = 22,
		utilityPerDay = 12,
		buildCost = 2000,
		unlockPermit = 3,
	},
	BookStore = {
		id = "BookStore",
		name = "Book Store",
		commodity = "books",
		window = "day",
		wholesale = 5,
		suggestedPrice = 12,
		stockCap = 30,
		staffSlots = 1,
		wagePerStaff = 20,
		utilityPerDay = 8,
		buildCost = 1500,
		unlockPermit = 3,
	},
	Bar = {
		id = "Bar",
		name = "Bar",
		commodity = "drinks",
		window = "night",
		wholesale = 3,
		suggestedPrice = 9,
		stockCap = 70,
		staffSlots = 2,
		wagePerStaff = 22,
		utilityPerDay = 18,
		buildCost = 1600,
		unlockPermit = 3,
	},
	Cinema = {
		id = "Cinema",
		name = "Cinema",
		commodity = "entertainment",
		window = "night",
		wholesale = 4,
		suggestedPrice = 12,
		stockCap = 100,
		staffSlots = 3,
		wagePerStaff = 22,
		utilityPerDay = 30,
		buildCost = 4000,
		unlockPermit = 5,
	},
	Theatre = {
		id = "Theatre",
		name = "Theatre",
		commodity = "entertainment",
		window = "night",
		wholesale = 6,
		suggestedPrice = 18,
		stockCap = 60,
		staffSlots = 3,
		wagePerStaff = 25,
		utilityPerDay = 25,
		buildCost = 5000,
		unlockPermit = 6,
	},
	Hotel = {
		id = "Hotel",
		name = "Hotel",
		commodity = "lodging",
		window = "all",
		wholesale = 10,
		suggestedPrice = 35,
		stockCap = 20,
		staffSlots = 4,
		wagePerStaff = 25,
		utilityPerDay = 40,
		buildCost = 8000,
		unlockPermit = 8,
	},
}

-- GAME_SPEC §7 / ADR-014 palette. The identity accents are drawn from these exact values (never
-- a shade the art-direction doc does not name), so a critic can match a building to the spec.
local PALETTE: { [string]: Rgb } = {
	brick = { r = 181, g = 72, b = 47 }, -- #B5482F
	cream = { r = 242, g = 232, b = 213 }, -- #F2E8D5
	slate = { r = 74, g = 85, b = 104 }, -- #4A5568
	teal = { r = 46, g = 139, b = 139 }, -- #2E8B8B
	park = { r = 90, g = 143, b = 76 }, -- #5A8F4C
	brass = { r = 217, g = 164, b = 65 }, -- #D9A441
}

-- Identity order: the 12 catalog archetypes, then the 6 ambience-only ids. Ordered because a keyed
-- table has no order and the identity table is quoted in the design report.
local IDENTITY_ORDER: { string } = {
	-- 12 game archetypes (catalog order).
	"Bakery",
	"Grocer",
	"Cafe",
	"Butcher",
	"Newsstand",
	"Diner",
	"ClothesStore",
	"BookStore",
	"Bar",
	"Cinema",
	"Theatre",
	"Hotel",
	-- 6 ambience-only ids: the NPC small-shop family (WorldGenPlan) + three spare street shops.
	"Florist",
	"Barbershop",
	"Deli",
	"Fishmonger",
	"Tailor",
	"Pottery",
}

--- The archetype identity table (LTY-23 extension: "each archetype has its own appearance, and a
--- player can learn it at a glance"). Design rules baked into the data:
---   * an accent family is a MEANING family: brick = the oven/food trade, canal teal = goods and
---     print, park green = fresh and green, brass = hospitality and the night trade, slate = service
---     and craft. Two archetypes sharing an accent always differ in marker (never confusable).
---   * no two of the 18 (accent, marker) pairs repeat, so the pair alone names the archetype.
---   * every one of the six markers is used exactly three times across the city, so no marker reads
---     as "the generic one".
local IDENTITIES: { [string]: ArchetypeIdentity } = {
	-- Brick: the oven and griddle trade.
	Bakery = {
		accent = PALETTE.brick,
		marker = "sphere",
		groundStyle = "shopfront",
		roofFamily = "pitched",
	},
	Butcher = {
		accent = PALETTE.brick,
		marker = "wedge",
		groundStyle = "shopfront",
		roofFamily = "pitched",
	},
	Diner = {
		accent = PALETTE.brick,
		marker = "chevron",
		groundStyle = "shopfront",
		roofFamily = "awning",
	},
	Deli = {
		accent = PALETTE.brick,
		marker = "cube",
		groundStyle = "shopfront",
		roofFamily = "pitched",
	},
	-- Canal teal: goods, print and the fish market on the canal edge.
	Grocer = {
		accent = PALETTE.teal,
		marker = "diamond",
		groundStyle = "shopfront",
		roofFamily = "parapet",
	},
	Newsstand = {
		accent = PALETTE.teal,
		marker = "wedge",
		groundStyle = "stall",
		roofFamily = "flat",
	},
	BookStore = {
		accent = PALETTE.teal,
		marker = "cube",
		groundStyle = "shopfront",
		roofFamily = "mansard",
	},
	Fishmonger = {
		accent = PALETTE.teal,
		marker = "ring",
		groundStyle = "stall",
		roofFamily = "flat",
	},
	-- Park green: fresh food, flowers and the potter's kiln.
	Cafe = {
		accent = PALETTE.park,
		marker = "ring",
		groundStyle = "shopfront",
		roofFamily = "awning",
	},
	Florist = {
		accent = PALETTE.park,
		marker = "sphere",
		groundStyle = "stall",
		roofFamily = "awning",
	},
	Pottery = {
		accent = PALETTE.park,
		marker = "diamond",
		groundStyle = "stall",
		roofFamily = "awning",
	},
	-- Brass: hospitality, entertainment and the night trade.
	Bar = {
		accent = PALETTE.brass,
		marker = "chevron",
		groundStyle = "shopfront",
		roofFamily = "awning",
	},
	Cinema = {
		accent = PALETTE.brass,
		marker = "diamond",
		groundStyle = "lobby",
		roofFamily = "parapet",
	},
	Theatre = {
		accent = PALETTE.brass,
		marker = "cube",
		groundStyle = "lobby",
		roofFamily = "mansard",
	},
	Hotel = {
		accent = PALETTE.brass,
		marker = "ring",
		groundStyle = "lobby",
		roofFamily = "tower",
	},
	-- Slate: service and craft.
	ClothesStore = {
		accent = PALETTE.slate,
		marker = "wedge",
		groundStyle = "lobby",
		roofFamily = "parapet",
	},
	Barbershop = {
		accent = PALETTE.slate,
		marker = "chevron",
		groundStyle = "shopfront",
		roofFamily = "parapet",
	},
	Tailor = {
		accent = PALETTE.slate,
		marker = "sphere",
		groundStyle = "shopfront",
		roofFamily = "mansard",
	},
}

local MARKERS: { [string]: boolean } = {
	ring = true,
	cube = true,
	wedge = true,
	sphere = true,
	diamond = true,
	chevron = true,
}

local GROUND_STYLES: { [string]: boolean } = {
	shopfront = true,
	stall = true,
	lobby = true,
}

local ROOF_FAMILIES: { [string]: boolean } = {
	flat = true,
	parapet = true,
	pitched = true,
	awning = true,
	mansard = true,
	tower = true,
}

-- The palette values an identity accent may use, keyed by rgb so validation can check membership.
local ACCENT_KEYS: { [string]: boolean } = {}
for _, color in PALETTE do
	ACCENT_KEYS[`{color.r}:{color.g}:{color.b}`] = true
end

local QUALITY_TIERS: { QualityTier } = {
	{ tier = 1, scoreBonus = 0, cost = 0 },
	{ tier = 2, scoreBonus = 0.25, cost = 2500 },
	{ tier = 3, scoreBonus = 0.5, cost = 10000 },
}

local DISTRICTS: { [string]: District } = {
	Docks = {
		id = "Docks",
		name = "Docks",
		blocks = 8,
		stars = 1,
		slabPrice = 500,
		bandMix = { low = 0.6, mid = 0.3, high = 0.1 },
	},
	OldTown = {
		id = "OldTown",
		name = "Old Town",
		blocks = 12,
		stars = 2,
		slabPrice = 1500,
		bandMix = { low = 0.45, mid = 0.35, high = 0.2 },
	},
	Midtown = {
		id = "Midtown",
		name = "Midtown",
		blocks = 12,
		stars = 3,
		slabPrice = 4000,
		bandMix = { low = 0.3, mid = 0.4, high = 0.3 },
	},
	Uptown = {
		id = "Uptown",
		name = "Uptown",
		blocks = 10,
		stars = 4,
		slabPrice = 10000,
		bandMix = { low = 0.2, mid = 0.4, high = 0.4 },
	},
	Parkside = {
		id = "Parkside",
		name = "Parkside",
		blocks = 6,
		stars = 5,
		slabPrice = 25000,
		bandMix = { low = 0.1, mid = 0.35, high = 0.55 },
	},
}

local Catalog = {}

Catalog.archetypes = ARCHETYPES
Catalog.qualityTiers = QUALITY_TIERS
Catalog.districts = DISTRICTS
Catalog.palette = PALETTE
Catalog.PRICE_ELASTICITY_MIN = ELASTICITY_MIN
Catalog.PRICE_ELASTICITY_MAX = ELASTICITY_MAX

--- The archetype with this content id, or nil when the id is unknown.
function Catalog.get(id: string): Archetype?
	return ARCHETYPES[id]
end

--- Build/upgrade cost of a quality tier; errors on an unknown tier so bad data is loud.
function Catalog.qualityCost(tier: number): number
	for _, entry in QUALITY_TIERS do
		if entry.tier == tier then
			return entry.cost
		end
	end
	error(`Catalog.qualityCost: unknown quality tier {tier}`)
end

--- The district with this content id, or nil when the id is unknown.
function Catalog.district(id: string): District?
	return DISTRICTS[id]
end

--- The constant visual identity of an archetype (accent + marker + ground style + roof family), or
--- nil when the id is unknown. Covers the 12 game archetypes AND the 6 ambience ids, so the NPC
--- shops WorldGenPlan sprinkles over the empty plots read as distinct shops too.
function Catalog.identity(id: string): ArchetypeIdentity?
	return IDENTITIES[id]
end

--- Every id that carries an identity, in report order: 12 archetypes then 6 ambience ids.
function Catalog.identityIds(): { string }
	local ids: { string } = {}
	for _, id in IDENTITY_ORDER do
		table.insert(ids, id)
	end
	return ids
end

--- Archetype ids unlocked by a permit chain slot, in catalog order.
function Catalog.unlockedAt(permit: number): { string }
	local ids: { string } = {}
	for _, id in ARCHETYPE_ORDER do
		local archetype = ARCHETYPES[id]
		if archetype ~= nil and archetype.unlockPermit <= permit then
			table.insert(ids, id)
		end
	end
	return ids
end

-- Identity validation: the visual layer a player learns from. A duplicate (accent, marker) pair
-- would make two archetypes genuinely confusable, so it fails the module load instead of shipping.
local function validateIdentities(): ()
	local identityKeys: { string } = {}
	local seenIds = 0
	for _, id in IDENTITY_ORDER do
		if IDENTITIES[id] == nil then
			error(`Catalog: identity id "{id}" is missing from the identity table`)
		end
		seenIds += 1
	end

	local records = 0
	for id, identity in IDENTITIES do
		records += 1
		if not MARKERS[identity.marker] then
			error(`Catalog: identity "{id}" has unknown marker "{identity.marker}"`)
		end
		if not GROUND_STYLES[identity.groundStyle] then
			error(`Catalog: identity "{id}" has unknown groundStyle "{identity.groundStyle}"`)
		end
		if not ROOF_FAMILIES[identity.roofFamily] then
			error(`Catalog: identity "{id}" has unknown roofFamily "{identity.roofFamily}"`)
		end
		local accent = identity.accent
		local key = `{accent.r}:{accent.g}:{accent.b}`
		if not ACCENT_KEYS[key] then
			error(`Catalog: identity "{id}" accent {key} is not a GAME_SPEC §7 palette colour`)
		end
		-- A keyed table iterates in any order, so the duplicate check has to collect then sort.
		table.insert(identityKeys, `{key}/{identity.marker}`)
	end

	if seenIds ~= EXPECTED_IDENTITY_COUNT or records ~= EXPECTED_IDENTITY_COUNT then
		error(
			`Catalog: expected {EXPECTED_IDENTITY_COUNT} identities, order has {seenIds}, table has {records}`
		)
	end

	table.sort(identityKeys)
	for index = 2, #identityKeys do
		if identityKeys[index] == identityKeys[index - 1] then
			error(
				`Catalog: two archetypes share the identity "{identityKeys[index]}" - they would be confusable`
			)
		end
	end
end

-- Init validation: fails the module load (and therefore the gate) on malformed content.
local function validate(): ()
	local archetypeCount = 0
	for _ in ARCHETYPES do
		archetypeCount += 1
	end
	if archetypeCount ~= EXPECTED_ARCHETYPE_COUNT then
		error(`Catalog: expected {EXPECTED_ARCHETYPE_COUNT} archetypes, found {archetypeCount}`)
	end

	for _, id in ARCHETYPE_ORDER do
		local archetype = ARCHETYPES[id]
		if archetype == nil then
			error(`Catalog: archetype id "{id}" is missing from the catalog table`)
		end
		if archetype.id ~= id then
			error(`Catalog: archetype key "{id}" carries id "{archetype.id}"`)
		end
		if archetype.suggestedPrice <= archetype.wholesale then
			error(`Catalog: archetype "{id}" has suggestedPrice <= wholesale (no margin)`)
		end
		if archetype.unlockPermit < MIN_PERMIT or archetype.unlockPermit > MAX_PERMIT then
			error(`Catalog: archetype "{id}" unlockPermit {archetype.unlockPermit} is out of range`)
		end
		local elasticity = archetype.priceElasticity
		if elasticity ~= nil then
			if
				elasticity ~= elasticity
				or elasticity < ELASTICITY_MIN
				or elasticity > ELASTICITY_MAX
			then
				error(
					`Catalog: archetype "{id}" priceElasticity {elasticity} is outside `
						.. `[{ELASTICITY_MIN}, {ELASTICITY_MAX}]`
				)
			end
		end
	end

	local districtCount = 0
	for id, district in DISTRICTS do
		districtCount += 1
		local mix = district.bandMix
		local sum = mix.low + mix.mid + mix.high
		if math.abs(sum - 1) > BAND_MIX_TOLERANCE then
			error(`Catalog: district "{id}" bandMix sums to {sum}, not 1`)
		end
		if district.blocks <= 0 or district.slabPrice <= 0 then
			error(`Catalog: district "{id}" needs positive blocks and slabPrice`)
		end
	end
	if districtCount == 0 then
		error("Catalog: no districts defined")
	end

	validateIdentities()
end

validate()

return Catalog
