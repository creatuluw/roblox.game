--!strict
-- src/shared/BuildingKit.luau
-- Deterministic building plan (LTY-23, GAME_SPEC §7): the pure half of "a placed business
-- becomes a building you can walk up to". One archetype + one slab id in, one flat list of
-- PartSpecs out — plain numbers, no Instances, no engine calls, no RNG.
--
-- Split of work: BuildingKit (shared, pure) decides WHAT a building looks like and WHERE its
-- parts sit; BuildingsSystem (src/server/systems/) only creates Instances and the prompt.
-- Engine-free on purpose, so tests/building_kit.spec.luau runs it headlessly through Lune.
--
-- Geometry, measured from the slab TOP (y = 1, see WorldGenPlan.SLAB_TOP_Y): a slab is 8x8, the
-- body is 7x7 so a one-stud kerb of slab shows on every side. All y values are absolute world y.
--   * body    7 x h x 7 on the slab centre            (h = heightFor(archetype), 14..48)
--   * roof    7.6 x 0.6 x 7.6 on top of the body      (slate; night venues brick)
--   * door    2 x 5 x 0.4 on the +z face              (brass)
--   * sign    4 x 1.2 x 0.3 above the door, proud of the facade (teal; night venues brass)
--   * windows 6 x 1.5 x 0.2 strips at 55% and 80% of the height (glass, h >= 14 only)
--
-- Palette: GAME_SPEC §7 / ADR-014 — cream #F2E8D5, slate #4A5568, brick #B5482F, brass #D9A441,
-- canal teal #2E8B8B, glass tint #D9E8F2.
--
-- Determinism: no RNG anywhere. Per-instance variety comes from hashId(slabId) — the same slab
-- always yields the same hue shift, and two slabs in the same district differ by up to ±3% per
-- channel, so no two bakeries read as clones (GAME_SPEC §7 "per-instance seeded variation").
--
-- The layout module is injected (bind / 4th argument) instead of required, matching
-- WorldGenPlan: shared modules stay require-free so Lune can load them and so the plan is not
-- coupled to CityLogic's engine-free-but-still-a-module identity.

export type Rgb = {
	r: number,
	g: number,
	b: number,
}

--- One part to create, positioned by CENTRE. Sizes are full sizes, not half-extents.
export type PartSpec = {
	name: string,
	x: number,
	y: number,
	z: number,
	sx: number,
	sy: number,
	sz: number,
	color: Rgb,
	-- Roblox Enum.Material NAME (the plan stays engine-free, so it carries strings).
	material: string,
	tags: { string },
}

--- The slice of Catalog.Archetype a building needs (Catalog.Archetype is a superset).
export type ArchetypeView = {
	id: string,
	name: string,
	-- Trading window: "day", "night" or "all". "night" venues get brick roofs and brass signs.
	window: string,
}

export type PlanMeta = {
	height: number,
	footprint: number,
}

export type Plan = {
	parts: { PartSpec },
	meta: PlanMeta,
}

--- The slice of CityLogic this module needs. Structural on purpose: the real CityLogic is
--- assignable as-is, and the spec can drive the builder with a fake layout.
export type CityLayout = {
	slabCenterWorld: (slab: string) -> (number, number),
}

local BUILDING_TAG = "Building"
local DOOR_TAG = "Door"
local SIGN_TAG = "Sign"

-- Slab top face: WorldGenPlan makes every slab 8x8x1 with its centre at y = 0.5.
local SLAB_TOP_Y = 1
local FOOTPRINT = 8

local BODY_SIZE = 7

local ROOF_SIZE = 7.6
local ROOF_HEIGHT = 0.6

local DOOR_WIDTH = 2
local DOOR_HEIGHT = 5
local DOOR_DEPTH = 0.4
-- Slab half width: the +z facade sits exactly on this line.
local FRONT_Z = 3.5

local SIGN_WIDTH = 4
local SIGN_HEIGHT = 1.2
local SIGN_DEPTH = 0.3
-- Proud of the facade so the sign reads as a mounted board over the glass strips.
local SIGN_Z = 3.6
-- Signs are shopfronts, not spires: they stop climbing at this height.
local SIGN_MAX_Y = 8

local WINDOW_WIDTH = 6
local WINDOW_HEIGHT = 1.5
local WINDOW_DEPTH = 0.2
local WINDOW_Z = FRONT_Z
-- Fraction of the body height for each window strip: low floor, then upper floor.
local WINDOW_FRACTIONS: { number } = { 0.55, 0.8 }
-- Below this height a building is one storey: a glass strip would not fit under the sign.
local MIN_WINDOW_HEIGHT = 14

-- Per-instance hue jitter: ((hash % 7) - 3) * 1% → -3%..+3% per channel.
local HUE_SPREAD = 7
local HUE_CENTER = 3
local HUE_STEP = 0.01
local HASH_MODULUS = 100000
local HASH_MULTIPLIER = 31

-- Height in studs per archetype (§7: 12–48 studs by archetype). Anything unknown is a low
-- single-storey shopfront rather than an error: the build must never fail on content drift.
local HEIGHTS: { [string]: number } = {
	Bakery = 14,
	Grocer = 14,
	Cafe = 14,
	Newsstand = 14,
	Butcher = 14,
	BookStore = 14,
	Diner = 20,
	Bar = 20,
	ClothesStore = 20,
	Cinema = 32,
	Theatre = 40,
	Hotel = 48,
}
local DEFAULT_HEIGHT = 14

-- GAME_SPEC §7 / ADR-014.
local CREAM: Rgb = { r = 242, g = 232, b = 213 } -- #F2E8D5
local SLATE: Rgb = { r = 74, g = 85, b = 104 } -- #4A5568
local BRICK: Rgb = { r = 181, g = 72, b = 47 } -- #B5482F
local BRASS: Rgb = { r = 217, g = 164, b = 65 } -- #D9A441
local CANAL_TEAL: Rgb = { r = 46, g = 139, b = 139 } -- #2E8B8B
local GLASS_TINT: Rgb = { r = 217, g = 232, b = 242 } -- #D9E8F2

-- Prestige above which a wall is slated rather than plastered (§7 "Uptown slate").
local SLATE_STARS = 4

local BuildingKit = {}

BuildingKit.SLAB_TOP_Y = SLAB_TOP_Y
BuildingKit.FOOTPRINT = FOOTPRINT
BuildingKit.DEFAULT_HEIGHT = DEFAULT_HEIGHT

local boundCity: CityLayout? = nil

--- Bind the layout module once (BuildingsSystem does it at boot) so later callers can call
--- plan() without carrying CityLogic around.
function BuildingKit.bind(city: CityLayout): ()
	boundCity = city
end

--- Tiny deterministic string hash: h = (h * 31 + byte) % 100000. Same string, same number, on
--- every platform — this is the only source of per-instance variation in the plan.
function BuildingKit.hashId(value: string): number
	local hash = 0
	for index = 1, #value do
		local byte = string.byte(value, index)
		hash = (hash * HASH_MULTIPLIER + byte) % HASH_MODULUS
	end
	return hash
end

--- Building height in studs for an archetype id (§7: 14 for shops up to 48 for the Hotel).
function BuildingKit.heightFor(archetypeId: string): number
	return HEIGHTS[archetypeId] or DEFAULT_HEIGHT
end

--- Wall colour for a district prestige: cream from ★1 to ★3, slate at ★4 and above.
function BuildingKit.wallColor(stars: number): Rgb
	if stars >= SLATE_STARS then
		return SLATE
	end
	return CREAM
end

local function scaled(channel: number, factor: number): number
	return math.clamp(math.floor(channel * factor + 0.5), 0, 255)
end

--- The same colour with a deterministic ±3% hue shift (one body per building, same seed).
local function varyHue(color: Rgb, seed: number): Rgb
	local factor = 1 + ((seed % HUE_SPREAD) - HUE_CENTER) * HUE_STEP
	return {
		r = scaled(color.r, factor),
		g = scaled(color.g, factor),
		b = scaled(color.b, factor),
	}
end

local function isNightVenue(window: string): boolean
	return window == "night"
end

--- The whole building for one archetype on one slab, in build order: body, roof, door, sign,
--- then the window strips (none below MIN_WINDOW_HEIGHT). `stars` is the district prestige,
--- which picks the wall colour; `city` defaults to the bound layout.
function BuildingKit.plan(
	archetype: ArchetypeView,
	slabId: string,
	stars: number,
	city: CityLayout?
): Plan
	local layout = city or boundCity
	if layout == nil then
		error("BuildingKit.plan: no city layout bound - pass CityLogic or call BuildingKit.bind")
	end

	local centerX, centerZ = layout.slabCenterWorld(slabId)
	local height = BuildingKit.heightFor(archetype.id)
	local seed = BuildingKit.hashId(slabId)
	local night = isNightVenue(archetype.window)

	local parts: { PartSpec } = table.create(4 + #WINDOW_FRACTIONS)

	table.insert(parts, {
		name = "Body",
		x = centerX,
		y = SLAB_TOP_Y + height / 2,
		z = centerZ,
		sx = BODY_SIZE,
		sy = height,
		sz = BODY_SIZE,
		color = varyHue(BuildingKit.wallColor(stars), seed),
		material = "Concrete",
		tags = { BUILDING_TAG },
	})

	table.insert(parts, {
		name = "Roof",
		x = centerX,
		y = SLAB_TOP_Y + height + ROOF_HEIGHT / 2,
		z = centerZ,
		sx = ROOF_SIZE,
		sy = ROOF_HEIGHT,
		sz = ROOF_SIZE,
		color = if night then BRICK else SLATE,
		material = "Slate",
		tags = { BUILDING_TAG },
	})

	table.insert(parts, {
		name = "Door",
		x = centerX,
		y = SLAB_TOP_Y + DOOR_HEIGHT / 2,
		z = centerZ + FRONT_Z,
		sx = DOOR_WIDTH,
		sy = DOOR_HEIGHT,
		sz = DOOR_DEPTH,
		color = BRASS,
		material = "SmoothPlastic",
		tags = { BUILDING_TAG, DOOR_TAG },
	})

	table.insert(parts, {
		name = "Sign",
		x = centerX,
		y = SLAB_TOP_Y + math.min(height, SIGN_MAX_Y),
		z = centerZ + SIGN_Z,
		sx = SIGN_WIDTH,
		sy = SIGN_HEIGHT,
		sz = SIGN_DEPTH,
		color = if night then BRASS else CANAL_TEAL,
		material = "Neon",
		tags = { BUILDING_TAG, SIGN_TAG },
	})

	if height >= MIN_WINDOW_HEIGHT then
		for index, fraction in WINDOW_FRACTIONS do
			table.insert(parts, {
				name = `Window{index}`,
				x = centerX,
				y = SLAB_TOP_Y + height * fraction,
				z = centerZ + WINDOW_Z,
				sx = WINDOW_WIDTH,
				sy = WINDOW_HEIGHT,
				sz = WINDOW_DEPTH,
				color = GLASS_TINT,
				material = "Glass",
				tags = { BUILDING_TAG },
			})
		end
	end

	return {
		parts = parts,
		meta = {
			height = height,
			footprint = FOOTPRINT,
		},
	}
end

return BuildingKit
