--!strict
-- src/shared/WorldGenPlan.luau
-- Deterministic city blockout plan (CORE-06, GAME_SPEC §7): the pure half of world generation.
--
-- plan() walks CityLogic's layout — 8x6 blocks of 7x7 slabs, the road grid between them, the
-- canal along the east edge, two canal bridges, the central plaza pad and the spawn — and
-- returns ONE flat list of PartSpecs: plain numbers, no Instances, no engine calls. The engine
-- half (src/server/systems/WorldGen.luau) turns specs into anchored Parts at runtime.
-- Engine-free on purpose, so tests/world_gen_plan.spec.luau runs it headlessly through Lune.
--
-- Geometry, all derived from CityLogic (block pitch = 7 slabs * 8 studs + 16 road = 72):
--   * city span   x 8 * 56 + 7 * 16 = 560, z 6 * 56 + 5 * 16 = 416; centre (280, 208)
--   * roads       one 16-stud strip on every block boundary: 7 east-west + 9 north-south
--                 (roads sit at -8 + r * 72, so the outer strips clip the city edge in half)
--   * canal       flush east of the last north-south road, 32 studs of teal water
--   * bridges     rows 1 and 4, 48 x 16, raised half a stud above the street so they read
--                 as bridges instead of zebra crossings
--   * plaza       brass pad + spawn on the city centre crossing, inside the 2x2 park blocks
--
-- Palette: GAME_SPEC §7 / ADR-014 — brick #B5482F, cream #F2E8D5, slate #4A5568, canal teal
-- #2E8B8B, park green #5A8F4C, brass #D9A441, asphalt #3A3F46.
--
-- Determinism: no RNG anywhere. The same CityLogic always yields the same list, in the same
-- order (per-instance variation — hue, height, detail — is LTY-23 and belongs to a later pass).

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

export type PlanMeta = {
	slabCount: number,
	roadCount: number,
	total: number,
}

export type Plan = {
	parts: { PartSpec },
	meta: PlanMeta,
}

--- The slice of CityLogic this module needs. Structural on purpose: the real CityLogic is
--- assignable as-is, and the spec can drive the builder with a fake layout.
export type CityLayout = {
	BLOCKS_W: number,
	BLOCKS_H: number,
	SLABS_PER_SIDE: number,
	SLAB_STUDS: number,
	ROAD_STUDS: number,
	allBlockIds: () -> { string },
	slabsOfBlock: (block: string) -> { string },
	slabCenterWorld: (slab: string) -> (number, number),
	districtForBlock: (row: number, col: number) -> string,
	parseBlockId: (id: string) -> (number?, number?),
}

local SLAB_TAG = "Slab"
local ROAD_TAG = "Road"
local CANAL_TAG = "Canal"
local BRIDGE_TAG = "Bridge"
local PLAZA_TAG = "PlazaSpawn"

-- Slabs are 8x8x1 with the centre at y = 0.5, so the top face lands on y = 1: one stud above
-- ground level, which is what every later system (buildings, citizens, plot selection) assumes.
local SLAB_HEIGHT = 1
local SLAB_CENTER_Y = 0.5

-- Roads are thinner and lower than slabs (top face y = 0.75) so slab edges read as kerbs.
local ROAD_HEIGHT = 1
local ROAD_CENTER_Y = 0.25

local CANAL_WIDTH = 32
local CANAL_HEIGHT = 1
local CANAL_CENTER_Y = 0.25

local BRIDGE_LENGTH = 48
local BRIDGE_WIDTH = 16
local BRIDGE_HEIGHT = 1
-- Half a stud above the road top (0.75) — a raised deck, and no z-fighting with the canal.
local BRIDGE_CENTER_Y = 0.75
-- Block rows that get a bridge over the canal (1-based, matching CityLogic rows).
local BRIDGE_ROWS: { number } = { 1, 4 }

local PLAZA_PAD_SIZE = 24
local PLAZA_PAD_HEIGHT = 1
local PLAZA_PAD_CENTER_Y = 0.5

local SPAWN_SIZE = 12
local SPAWN_HEIGHT = 1
local SPAWN_CENTER_Y = 0.6

-- GAME_SPEC §7 / ADR-014. Shared between parts on purpose: specs are read-only downstream,
-- and one table per district keeps the plan small (2,373 parts, a handful of colour tables).
local PALETTE: { [string]: Rgb } = {
	brick = { r = 181, g = 72, b = 47 }, -- #B5482F
	cream = { r = 242, g = 232, b = 213 }, -- #F2E8D5
	slate = { r = 74, g = 85, b = 104 }, -- #4A5568
	canalTeal = { r = 46, g = 139, b = 139 }, -- #2E8B8B
	parkGreen = { r = 90, g = 143, b = 76 }, -- #5A8F4C
	brass = { r = 217, g = 164, b = 65 }, -- #D9A441
	asphalt = { r = 58, g = 63, b = 70 }, -- #3A3F46
}

-- District -> slab colour (design/GAME_SPEC.md §3 districts, §7 palette).
local DISTRICT_COLORS: { [string]: Rgb } = {
	Docks = PALETTE.cream,
	OldTown = PALETTE.brick,
	Midtown = PALETTE.cream,
	Uptown = PALETTE.slate,
	Parkside = PALETTE.parkGreen,
}

-- District -> slab surface. Only the park blocks are grass; every other district is paved.
local DISTRICT_MATERIALS: { [string]: string } = {
	Docks = "Concrete",
	OldTown = "Concrete",
	Midtown = "Concrete",
	Uptown = "Concrete",
	Parkside = "Grass",
}

--- Precomputed city measurements for one layout (block pitch, span, centre, half road).
type Metrics = {
	blockPitch: number,
	spanX: number,
	spanZ: number,
	centerX: number,
	centerZ: number,
	roadHalf: number,
}

local WorldGenPlan = {}

WorldGenPlan.PALETTE = PALETTE
WorldGenPlan.SLAB_TOP_Y = SLAB_CENTER_Y + SLAB_HEIGHT / 2

local boundCity: CityLayout? = nil

--- Bind the layout module once (WorldGen does it at boot) so later callers can call plan()
--- without carrying CityLogic around.
function WorldGenPlan.bind(city: CityLayout): ()
	boundCity = city
end

local function metricsOf(layout: CityLayout): Metrics
	local blockSpan = layout.SLABS_PER_SIDE * layout.SLAB_STUDS
	local blockPitch = blockSpan + layout.ROAD_STUDS
	-- N blocks plus the N-1 roads between them (the outer roads hang half off the edge).
	local spanX = layout.BLOCKS_W * blockSpan + (layout.BLOCKS_W - 1) * layout.ROAD_STUDS
	local spanZ = layout.BLOCKS_H * blockSpan + (layout.BLOCKS_H - 1) * layout.ROAD_STUDS
	return {
		blockPitch = blockPitch,
		spanX = spanX,
		spanZ = spanZ,
		centerX = spanX / 2,
		centerZ = spanZ / 2,
		roadHalf = layout.ROAD_STUDS / 2,
	}
end

--- How many parts plan() will produce — used to size the result table up front.
local function planCapacity(layout: CityLayout): number
	local slabs = layout.BLOCKS_W * layout.BLOCKS_H * layout.SLABS_PER_SIDE * layout.SLABS_PER_SIDE
	local roads = (layout.BLOCKS_H + 1) + (layout.BLOCKS_W + 1)
	local furniture = 1 + #BRIDGE_ROWS + 2 -- canal + bridges + plaza pad + spawn
	return slabs + roads + furniture
end

local function slabColor(district: string): Rgb
	local color = DISTRICT_COLORS[district]
	if color == nil then
		error(`WorldGenPlan: district "{district}" has no palette colour`)
	end
	return color
end

local function districtMaterial(district: string): string
	return DISTRICT_MATERIALS[district] or "Concrete"
end

--- One 8x8x1 slab per slab of every block, in CityLogic order ("B11:S11" first).
local function buildSlabs(layout: CityLayout, parts: { PartSpec }): number
	local count = 0
	for _, block in layout.allBlockIds() do
		local row, col = layout.parseBlockId(block)
		if row == nil or col == nil then
			error(`WorldGenPlan: CityLogic returned malformed block id "{block}"`)
		end
		local district = layout.districtForBlock(row, col)
		local color = slabColor(district)
		local material = districtMaterial(district)
		for _, slab in layout.slabsOfBlock(block) do
			local x, z = layout.slabCenterWorld(slab)
			table.insert(parts, {
				name = slab,
				x = x,
				y = SLAB_CENTER_Y,
				z = z,
				sx = layout.SLAB_STUDS,
				sy = SLAB_HEIGHT,
				sz = layout.SLAB_STUDS,
				color = color,
				material = material,
				tags = { SLAB_TAG },
			})
			count += 1
		end
	end
	return count
end

--- East-west and north-south road strips on every block boundary. The outer strips are
--- centred on the city edge (half of each hangs outside), which closes the grid visually.
local function buildRoads(layout: CityLayout, metrics: Metrics, parts: { PartSpec }): number
	local count = 0
	local roadLengthX = metrics.spanX + layout.ROAD_STUDS
	local roadLengthZ = metrics.spanZ + layout.ROAD_STUDS
	for row = 0, layout.BLOCKS_H do
		table.insert(parts, {
			name = `RoadH_{row}`,
			x = metrics.centerX,
			y = ROAD_CENTER_Y,
			z = row * metrics.blockPitch - metrics.roadHalf,
			sx = roadLengthX,
			sy = ROAD_HEIGHT,
			sz = layout.ROAD_STUDS,
			color = PALETTE.asphalt,
			material = "Slate",
			tags = { ROAD_TAG },
		})
		count += 1
	end
	for col = 0, layout.BLOCKS_W do
		table.insert(parts, {
			name = `RoadV_{col}`,
			x = col * metrics.blockPitch - metrics.roadHalf,
			y = ROAD_CENTER_Y,
			z = metrics.centerZ,
			sx = layout.ROAD_STUDS,
			sy = ROAD_HEIGHT,
			sz = roadLengthZ,
			color = PALETTE.asphalt,
			material = "Slate",
			tags = { ROAD_TAG },
		})
		count += 1
	end
	return count
end

--- Teal water strip flush against the east edge of the city (GAME_SPEC §7 Docks canal).
local function buildCanal(layout: CityLayout, metrics: Metrics, parts: { PartSpec })
	local eastEdge = metrics.spanX + layout.ROAD_STUDS
	table.insert(parts, {
		name = "Canal",
		x = eastEdge + CANAL_WIDTH / 2,
		y = CANAL_CENTER_Y,
		z = metrics.centerZ,
		sx = CANAL_WIDTH,
		sy = CANAL_HEIGHT,
		sz = metrics.spanZ + layout.ROAD_STUDS,
		color = PALETTE.canalTeal,
		-- Water is a Terrain material, not a Part one; glass keeps the depth cue.
		material = "Glass",
		tags = { CANAL_TAG },
	})
end

--- Bridges over the canal at the rows where the city's streets meet the Docks.
local function buildBridges(layout: CityLayout, metrics: Metrics, parts: { PartSpec })
	local canalX = metrics.spanX + layout.ROAD_STUDS + CANAL_WIDTH / 2
	for _, row in BRIDGE_ROWS do
		table.insert(parts, {
			name = `Bridge{row}`,
			x = canalX,
			y = BRIDGE_CENTER_Y,
			z = (row - 1) * metrics.blockPitch + (layout.SLABS_PER_SIDE * layout.SLAB_STUDS) / 2,
			sx = BRIDGE_LENGTH,
			sy = BRIDGE_HEIGHT,
			sz = BRIDGE_WIDTH,
			color = PALETTE.slate,
			material = "Plastic",
			tags = { BRIDGE_TAG },
		})
	end
end

--- Central plaza: a brass pad on the city centre crossing, plus the spawn pad on top of it.
local function buildPlaza(metrics: Metrics, parts: { PartSpec })
	table.insert(parts, {
		name = "PlazaPad",
		x = metrics.centerX,
		y = PLAZA_PAD_CENTER_Y,
		z = metrics.centerZ,
		sx = PLAZA_PAD_SIZE,
		sy = PLAZA_PAD_HEIGHT,
		sz = PLAZA_PAD_SIZE,
		color = PALETTE.brass,
		material = "Slate",
		tags = { PLAZA_TAG },
	})
	table.insert(parts, {
		name = "SpawnLocation",
		x = metrics.centerX,
		y = SPAWN_CENTER_Y,
		z = metrics.centerZ,
		sx = SPAWN_SIZE,
		sy = SPAWN_HEIGHT,
		sz = SPAWN_SIZE,
		color = PALETTE.slate,
		material = "Concrete",
		tags = { PLAZA_TAG },
	})
end

--- The whole blockout: slabs, roads, canal, bridges, plaza, spawn — in that order, so the
--- first spec is the first slab and the last is the spawn pad.
function WorldGenPlan.plan(city: CityLayout?): Plan
	local layout = city or boundCity
	if layout == nil then
		error("WorldGenPlan.plan: no layout bound - pass CityLogic or call WorldGenPlan.bind")
	end

	local metrics = metricsOf(layout)
	local parts: { PartSpec } = table.create(planCapacity(layout))
	local slabCount = buildSlabs(layout, parts)
	local roadCount = buildRoads(layout, metrics, parts)
	buildCanal(layout, metrics, parts)
	buildBridges(layout, metrics, parts)
	buildPlaza(metrics, parts)

	return {
		parts = parts,
		meta = {
			slabCount = slabCount,
			roadCount = roadCount,
			total = #parts,
		},
	}
end

--- Colour of a district's slabs (nil for an unknown district) — handy for UI legends.
function WorldGenPlan.colorOfDistrict(district: string): Rgb?
	return DISTRICT_COLORS[district]
end

return WorldGenPlan
