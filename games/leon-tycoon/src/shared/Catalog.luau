--!strict
-- src/shared/Catalog.luau
-- Static game-content catalog for LeonTycoon: business archetypes, quality tiers and districts.
-- Pure data plus lookups (engine-free), so it is unit-tested by tests/catalog.spec.luau via Lune.
-- Data is validated once at module init: bad content fails loudly instead of in the economy.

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

local MIN_PERMIT = 1
local MAX_PERMIT = 8
local BAND_MIX_TOLERANCE = 0.001
local EXPECTED_ARCHETYPE_COUNT = 12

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
		wagePerStaff = 20,
		utilityPerDay = 15,
		buildCost = 1000,
		unlockPermit = 1,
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
end

validate()

return Catalog
