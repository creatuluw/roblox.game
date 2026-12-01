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
-- Filler buildings (zoomed-out fidelity, MT reference refs in
-- docs/reference/visual-refs/monopoly-tycoon/): every sellable slab starts with a decorative
-- block so the city reads dense from far away, instead of 2,352 empty pads. A real business
-- replaces it (server/systems/FillerClear.luau destroys the "Filler_<slabId>" parts).
--
-- Block outlines: one thin neon plate per block, tinted by the district's star rating, so the
-- 8x6 block structure and the district tiers stay legible from the zoomed-out camera (and the
-- client's 2D CityMap mirrors the same palette).
--
-- Palette: GAME_SPEC §7 / ADR-014 — brick #B5482F, cream #F2E8D5, slate #4A5568, canal teal
-- #2E8B8B, park green #5A8F4C, brass #D9A441, asphalt #3A3F46.
--
-- Determinism: no RNG anywhere. Per-slab variation (filler height, wall shade, roof colour) comes
-- from a hash of the slab id, so the same CityLogic always yields the same list, in the same
-- order, on every server.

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
	-- Optional see-through decoration (block outlines): 0..1, absent means opaque. A part with
	-- transparency > 0 is decoration only, so WorldGen leaves CanCollide off for it.
	transparency: number?,
}

export type PlanMeta = {
	slabCount: number,
	roadCount: number,
	-- Filler building PARTS (body + roof per slab), not buildings: 2 per filler.
	fillerCount: number,
	-- One transparent outline plate per block (48 on the 8x6 grid).
	outlineCount: number,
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
	-- District prestige (CityLogic.districtData) — the outline tint and the map legend need it.
	districtData: (id: string) -> DistrictInfo?,
	-- The 2x2 central park: park blocks never get filler buildings (they stay green).
	isParkCenter: (row: number, col: number) -> boolean,
}

--- Structurally identical to CityLogic.DistrictData (mirrored on purpose: this module stays
--- engine-free and require-free apart from its type contract, so the spec can pass a fake layout).
export type DistrictInfo = {
	id: string,
	stars: number,
	slabPrice: number,
	bandMix: { low: number, mid: number, high: number },
}

local SLAB_TAG = "Slab"
local ROAD_TAG = "Road"
local CANAL_TAG = "Canal"
local BRIDGE_TAG = "Bridge"
local PLAZA_TAG = "PlazaSpawn"
local FILLER_TAG = "Filler"
local OUTLINE_TAG = "BlockOutline"

-- Filler buildings: one body box + one roof slab on every sellable, non-plaza slab.
local FILLER_PREFIX = "Filler_"
local FILLER_FOOTPRINT = 7
local FILLER_MIN_HEIGHT = 8
local FILLER_HEIGHT_SPREAD = 13 -- heights 8..20 studs, seeded per slab
local FILLER_ROOF_SIZE = 7.4
local FILLER_ROOF_HEIGHT = 0.5

-- Block outlines: 56 x 56, one thin plate per block, floating above the street furniture.
local OUTLINE_SIZE = 56
local OUTLINE_HEIGHT = 0.15
local OUTLINE_CENTER_Y = 2.2
local OUTLINE_TRANSPARENCY = 0.75

-- The plaza pad + spawn sit on the road crossing at the city centre; fillers keep this clear so
-- no block clips the pad. (On this layout the four slabs inside the radius are park slabs and
-- are skipped by the park rule already — the clearance is the invariant, not a second filter.)
local PLAZA_CLEAR_RADIUS = 20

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

-- Filler wall shades per district: 2-3 muted cream/slate variants, picked by the slab's hash.
-- Kept next to the slab palette on purpose — the fillers are the district's colour from far out.
local WALL_SHADES: { [string]: { Rgb } } = {
	Docks = {
		{ r = 242, g = 232, b = 213 }, -- #F2E8D5 cream
		{ r = 227, g = 216, b = 195 },
		{ r = 250, g = 242, b = 226 },
	},
	OldTown = {
		{ r = 212, g = 198, b = 176 },
		{ r = 226, g = 212, b = 190 },
		{ r = 199, g = 184, b = 162 },
	},
	Midtown = {
		{ r = 242, g = 232, b = 213 },
		{ r = 231, g = 221, b = 203 },
		{ r = 250, g = 243, b = 228 },
	},
	Uptown = {
		{ r = 74, g = 85, b = 104 }, -- #4A5568 slate
		{ r = 92, g = 104, b = 124 },
		{ r = 58, g = 68, b = 85 },
	},
	Parkside = {
		{ r = 238, g = 234, b = 214 },
		{ r = 226, g = 226, b = 205 },
		{ r = 246, g = 242, b = 226 },
	},
}

-- Filler roofs alternate slate / brick by seed (MT reference: dark slate and terracotta mixes).
local ROOF_COLORS: { Rgb } = { PALETTE.slate, PALETTE.brick }

-- Block outline tint per district star rating: 1 teal, 2 yellow, 3 green, 4 purple, 5 red.
local STAR_COLORS: { [number]: Rgb } = {
	[1] = PALETTE.canalTeal, -- #2E8B8B
	[2] = PALETTE.brass, -- #D9A441
	[3] = PALETTE.parkGreen, -- #5A8F4C
	[4] = { r = 139, g = 75, b = 139 }, -- #8B4B8B
	[5] = PALETTE.brick, -- #B5482F
}

local FILLER_PARTS_PER_SLAB = 2 -- body + roof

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

-- Top face of every slab: the ground floor of every building (filler or business).
local SLAB_TOP_Y = SLAB_CENTER_Y + SLAB_HEIGHT / 2

WorldGenPlan.PALETTE = PALETTE
WorldGenPlan.SLAB_TOP_Y = SLAB_TOP_Y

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

--- How many parts plan() will produce — used to size the result table up front. An upper bound
--- for the fillers (the park and plaza clearances only ever remove some).
local function planCapacity(layout: CityLayout): number
	local slabs = layout.BLOCKS_W * layout.BLOCKS_H * layout.SLABS_PER_SIDE * layout.SLABS_PER_SIDE
	local roads = (layout.BLOCKS_H + 1) + (layout.BLOCKS_W + 1)
	local furniture = 1 + #BRIDGE_ROWS + 2 -- canal + bridges + plaza pad + spawn
	local outlines = layout.BLOCKS_W * layout.BLOCKS_H
	return slabs + roads + furniture + slabs * FILLER_PARTS_PER_SLAB + outlines
end

--- Stable hash of an id, kept inside 2^53 so doubles stay exact: FNV-style with a 31 multiplier
--- and a prime modulus. This is the whole "seeded RNG": the same slab id always yields the same
--- height, wall shade and roof, on every server and in every test run.
local function hashOf(id: string): number
	local hash = 7
	for index = 1, #id do
		hash = (hash * 31 + string.byte(id, index)) % 1000003
	end
	return hash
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

--- Filler buildings: one body + one roof on every slab of every non-park block, except the
--- slabs the central plaza pad sits on. Returns the number of PARTS added (2 per building).
local function buildFillers(layout: CityLayout, metrics: Metrics, parts: { PartSpec }): number
	local count = 0
	local clearRadiusSquared = PLAZA_CLEAR_RADIUS * PLAZA_CLEAR_RADIUS
	for _, block in layout.allBlockIds() do
		local row, col = layout.parseBlockId(block)
		if row == nil or col == nil then
			error(`WorldGenPlan: CityLogic returned malformed block id "{block}"`)
		end
		if not layout.isParkCenter(row, col) then
			local district = layout.districtForBlock(row, col)
			local shades = WALL_SHADES[district]
			if shades == nil then
				error(`WorldGenPlan: district "{district}" has no filler wall shades`)
			end
			for _, slab in layout.slabsOfBlock(block) do
				local x, z = layout.slabCenterWorld(slab)
				local dx = x - metrics.centerX
				local dz = z - metrics.centerZ
				if dx * dx + dz * dz >= clearRadiusSquared then
					local seed = hashOf(slab)
					local height = FILLER_MIN_HEIGHT + seed % FILLER_HEIGHT_SPREAD
					local wall = shades[(seed % #shades) + 1]
					local roof = ROOF_COLORS[(seed % #ROOF_COLORS) + 1]
					table.insert(parts, {
						name = FILLER_PREFIX .. slab,
						x = x,
						y = SLAB_TOP_Y + height / 2,
						z = z,
						sx = FILLER_FOOTPRINT,
						sy = height,
						sz = FILLER_FOOTPRINT,
						color = wall,
						material = "Concrete",
						tags = { FILLER_TAG },
					})
					table.insert(parts, {
						name = `{FILLER_PREFIX}{slab}_Roof`,
						x = x,
						y = SLAB_TOP_Y + height + FILLER_ROOF_HEIGHT / 2,
						z = z,
						sx = FILLER_ROOF_SIZE,
						sy = FILLER_ROOF_HEIGHT,
						sz = FILLER_ROOF_SIZE,
						color = roof,
						material = "Slate",
						tags = { FILLER_TAG },
					})
					count += FILLER_PARTS_PER_SLAB
				end
			end
		end
	end
	return count
end

--- One transparent neon plate per block, tinted by the district's stars. This is the zoomed-out
--- read of the city: the 8x6 block structure and the district tiers, visible from the camera's
--- highest zoom (the client's 2D CityMap paints the same palette).
local function buildOutlines(layout: CityLayout, metrics: Metrics, parts: { PartSpec }): number
	local count = 0
	local half = OUTLINE_SIZE / 2
	for _, block in layout.allBlockIds() do
		local row, col = layout.parseBlockId(block)
		if row == nil or col == nil then
			error(`WorldGenPlan: CityLogic returned malformed block id "{block}"`)
		end
		local district = layout.districtForBlock(row, col)
		local data = layout.districtData(district)
		local stars = if data ~= nil then data.stars else 1
		local color = STAR_COLORS[stars]
		if color == nil then
			error(`WorldGenPlan: district "{district}" has {stars} stars, no outline colour for it`)
		end
		table.insert(parts, {
			name = `BlockOutline_{block}`,
			x = (col - 1) * metrics.blockPitch + half,
			y = OUTLINE_CENTER_Y,
			z = (row - 1) * metrics.blockPitch + half,
			sx = OUTLINE_SIZE,
			sy = OUTLINE_HEIGHT,
			sz = OUTLINE_SIZE,
			color = color,
			material = "Neon",
			tags = { OUTLINE_TAG },
			transparency = OUTLINE_TRANSPARENCY,
		})
		count += 1
	end
	return count
end

--- The whole blockout: slabs, roads, canal, bridges, plaza, spawn, then the filler buildings and
--- the block outlines — in that order, so the first spec is the first slab, the slab run keeps
--- its indices, and the decoration trails the structural city.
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
	local fillerCount = buildFillers(layout, metrics, parts)
	local outlineCount = buildOutlines(layout, metrics, parts)

	return {
		parts = parts,
		meta = {
			slabCount = slabCount,
			roadCount = roadCount,
			fillerCount = fillerCount,
			outlineCount = outlineCount,
			total = #parts,
		},
	}
end

--- Colour of a district's slabs (nil for an unknown district) — handy for UI legends.
function WorldGenPlan.colorOfDistrict(district: string): Rgb?
	return DISTRICT_COLORS[district]
end

return WorldGenPlan
