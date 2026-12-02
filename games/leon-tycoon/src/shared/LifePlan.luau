--!strict
-- src/shared/LifePlan.luau
-- Deterministic plan for the living-city layer: sidewalk ledges, block-edge walking rings,
-- traffic circuits, bus loops, demand-weighted population, the cosmetic palettes and the
-- quantized 10 Hz transform codec. The pure half of the city-life system
-- (src/server/systems/CityLife.luau): plain numbers, no Instances, no engine calls, so
-- tests/life_plan.spec.luau runs it headlessly through Lune (and a future client renderer can
-- decode the same payload with the same module).
--
-- GEOMETRY mirrors CityLogic / WorldGenPlan exactly (block pitch = 7 slabs * 8 + 16 road = 72;
-- city span 560 x 416, centre (280, 208); 7 east-west roads at z = row * 72 - 8 and 9
-- north-south roads at x = col * 72 - 8, each 16 studs wide). Every road strip carries two
-- sidewalk ledges 9 studs off its centreline (road half 8 + 1 curb). WorldGenPlan's road strips
-- are the single source of truth for that grid; the constants below are a copy (this module
-- stays require-free so Lune can load it), and the spec pins them against CityLogic so the two
-- cannot drift silently.
--
-- LANES (ADR-009 / GAME_SPEC §7 street life, Monopoly-Tycoon reference DNA):
--   * pedestrians walk RINGS around blocks, along the two curbs that bound each block. A ring is
--     4 waypoints and 216 studs long; 48 blocks give 10,368 studs of block-edge walking, which
--     is where the density of a tycoon city actually lives. Half the walkers traverse their
--     ring backwards, so every curb has foot traffic in both directions.
--   * cars drive RINGS around blocks on the ROAD CENTRELINES with a +3 stud right-hand lane
--     offset. Because a ring runs clockwise in grid order, two neighbouring blocks share a road
--     in opposite directions and the +3 offset lands on the correct side of each: right-hand
--     traffic falls out of the geometry instead of being hand-placed. Turning at an
--     intersection is what a ring does four times per lap.
--   * buses drive 3 long concentric loops (2016 / 1440 / 864 studs), max 6 of them.
--
-- CAPS (ADR-009, hard): <= 400 cosmetic people, <= 120 cars, <= 6 buses. `LifePlan.LIMITS` is
-- the only place those numbers live; every pool function clamps against it, and the spec
-- asserts the clamps by asking for absurd populations.
--
-- DETERMINISM: the whole plan is a closed-form function of (grid, seed, phase, demand weights).
-- The only randomness is mulberry32 seeded by LifePlan.SEED: walk speed, walk direction, slot
-- offsets and cosmetic-only vehicle pauses. Same seed + same phase -> byte-identical plan, so a
-- replay (or a reconnecting client) sees the same city.
--
-- NETWORK CODEC (why it lives here): the server must never replicate 500+ individual CFrames.
-- One RemoteEvent carries every actor as a fixed 7-byte record (id+kind, quantized x, quantized
-- z, 16-way facing) behind an 8-byte header. At the caps (400 people + 120 cars + 6 buses = 526
-- actors) one tick is 3,690 bytes = ~36 KB/s at 10 Hz; a typical day pool is ~28 KB/s.
-- packBatch / unpackBatch are pure and covered by the spec, so the client renderer (Wave UI)
-- can decode with this module and never guess the layout.
--
-- Part budget (what CityLife actually creates):
--   * sidewalks    32 static ledges
--   * citizens     <= 400 x 5 parts (torso, head, hair, two legs)
--   * cars         <= 120 x 6 parts (body, cabin, 4 wheel stubs)
--   * buses         <= 6 x 9 parts (long body, cabin, 6 wheels, roof sign, interior strip)
--
-- Road surface: the road strips' top face is y 0.75 and the sidewalk ledges' top is y 1.05
-- (see GEOMETRY), so walkers stand on the curb and wheels stand on the asphalt.

export type Rgb = { r: number, g: number, b: number }

--- One point on a route. Routes are flat (x, z) — the engine picks the height (curb, road).
export type Waypoint = { x: number, z: number }

--- A walking/driving loop. `length` is the distance travelled in ONE full loop.
export type Route = {
	name: string,
	-- CollectionService tag of the surface this route runs on ("Sidewalk" / "Road").
	tag: string,
	points: { Waypoint },
	length: number,
}

export type VehicleKind = "car" | "bus"

--- One vehicle: which route table it belongs to, which loop, which lane, where it starts.
export type VehicleSpot = {
	-- Index into LifePlan.carRoutes() when routeSet is "car", LifePlan.busRoutes() when "bus",
	-- LifePlan.avenueCarRoutes() when "avenue".
	routeIndex: number,
	routeSet: string,
	kind: VehicleKind,
	-- Perpendicular offset from the route centreline in studs (+3 = right-hand lane).
	laneOffset: number,
	-- Start position as a fraction of the route (0..1).
	startT: number,
	speedStudsPerSec: number,
}

--- One pedestrian: which ring, where it starts, how fast it walks, which way round, which shirt.
export type NpcSpot = {
	routeIndex: number,
	startT: number,
	speedStudsPerSec: number,
	-- 1-based spawn index; the engine picks shirt/hair colour from it.
	tintSeed: number,
	-- True when this walker traverses its ring backwards (both curb directions populated).
	reverse: boolean,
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

export type Counts = {
	sidewalks: number,
	pedRoutes: number,
	carRoutes: number,
	busRoutes: number,
	cars: number,
	buses: number,
	pedestrians: number,
}

--- City measurements this plan is built on, exported so the engine and the spec can read the
--- grid instead of re-deriving it.
export type Geometry = {
	blocksW: number,
	blocksH: number,
	blockPitch: number,
	spanX: number,
	spanZ: number,
	centerX: number,
	centerZ: number,
	roadHalf: number,
	roadStuds: number,
	roadLengthX: number,
	roadLengthZ: number,
	roadTopY: number,
	sidewalkOffset: number,
	sidewalkWidth: number,
	sidewalkHeight: number,
	sidewalkCenterY: number,
	sidewalkTopY: number,
	-- Ring sizes, so the engine/spec never hardcodes them.
	pedRingLength: number,
	carRingLength: number,
}

--- Hard ADR-009 caps.
export type Limits = { people: number, cars: number, buses: number }

--- Tunables the engine must be able to read (speed ranges, batch rate).
export type Tuning = {
	pedSpeedMin: number,
	pedSpeedMax: number,
	carSpeed: number,
	busSpeed: number,
	carLaneOffset: number,
	batchHz: number,
	quantStuds: number,
}

--- Options for npcSpawns / vehicleSpawns. `weights` is one demand weight per route (index
--- parallel); nil means "every route equally busy".
export type PedOptions = {
	people: number?,
	phase: string?,
	weights: { number }?,
}

export type VehicleOptions = {
	cars: number?,
	buses: number?,
	phase: string?,
	weights: { number }?,
	-- Share of cars sent to the avenue loops (park ring + perimeter) instead of quiet block
	-- rings. Default AVENUE_SHARE: the refs show traffic concentrated on the big streets.
	avenueShare: number?,
}

--- One actor in a batch tick. The engine mutates one such table per actor (no per-tick garbage).
export type ActorState = {
	id: number,
	-- "ped" | "car" | "bus"
	kind: string,
	x: number,
	z: number,
	-- 0..15, 22.5 degrees per step, 0 = +x.
	facing: number,
}

export type BatchHeader = {
	version: number,
	count: number,
	phase: string,
	tick: number,
}

export type Batch = {
	header: BatchHeader,
	entries: { ActorState },
}

--- One roster row: everything a client needs to build the actor's model once.
export type RosterEntry = {
	id: number,
	kind: string,
	-- 1-based palette index (LifePlan.PALETTE) for peds/cars; 1 for buses.
	variant: number,
}

-- Grid copy of CityLogic (see the header). 8 blocks wide, 6 tall, 7 slabs of 8 per block.
local BLOCKS_W = 8
local BLOCKS_H = 6
local SLABS_PER_SIDE = 7
local SLAB_STUDS = 8
local ROAD_STUDS = 16

local BLOCK_PITCH = SLABS_PER_SIDE * SLAB_STUDS + ROAD_STUDS -- 72
local SPAN_X = BLOCKS_W * SLABS_PER_SIDE * SLAB_STUDS + (BLOCKS_W - 1) * ROAD_STUDS -- 560
local SPAN_Z = BLOCKS_H * SLABS_PER_SIDE * SLAB_STUDS + (BLOCKS_H - 1) * ROAD_STUDS -- 416
local CENTER_X = SPAN_X / 2 -- 280
local CENTER_Z = SPAN_Z / 2 -- 208
local ROAD_HALF = ROAD_STUDS / 2 -- 8

-- Roads overhang the city by half a strip on every edge (WorldGenPlan does the same), so they
-- are one road-strip longer than the span on their own axis.
local ROAD_LENGTH_X = SPAN_X + ROAD_STUDS -- 576
local ROAD_LENGTH_Z = SPAN_Z + ROAD_STUDS -- 432
local ROAD_COUNT_H = BLOCKS_H + 1 -- 7 east-west strips (row 0..6)
local ROAD_COUNT_V = BLOCKS_W + 1 -- 9 north-south strips (col 0..8)

-- Sidewalk ledges: 2 studs wide, sitting 9 studs off the road centreline (half road + 1 curb).
local SIDEWALK_WIDTH = 2
local SIDEWALK_OFFSET = ROAD_HALF + 1 -- 9
-- 0.9 tall with its centre at 0.6: the top face lands on 1.05, one kerb-width above the road
-- surface (0.75) and a hair above the slabs (1.0), so the ledge reads as a raised curb.
local SIDEWALK_HEIGHT = 0.9
local SIDEWALK_CENTER_Y = 0.6
local SIDEWALK_TOP_Y = SIDEWALK_CENTER_Y + SIDEWALK_HEIGHT / 2 -- 1.05
-- Road strips are 0.75 tall, centred at 0.375 (WorldGenPlan), so vehicles ride on 0.75.
local ROAD_TOP_Y = 0.75

-- Light concrete (#C8BFAF) — deliberately duller than the cream buildings so the city reads.
local SIDEWALK_COLOR: Rgb = { r = 200, g = 191, b = 175 }

local SIDEWALK_TAG = "Sidewalk"
local ROAD_TAG = "Road"

-- Traffic. Right-hand lanes: a vehicle offset +3 sits on the right of its direction of travel,
-- which on a clockwise block ring is the lane nearest the block it is circling.
local CAR_LANE_OFFSET = 3
local BUS_LANE_OFFSET = 3
local CAR_SPEED = 13
local BUS_SPEED = 8
local AVENUE_SPEED = 10
local AVENUE_SHARE = 0.6

-- Pedestrians stroll at 1.6-2.2 studs/sec, jittered per spawn (GAME_SPEC §7 street life).
local PED_SPEED_MIN = 1.6
local PED_SPEED_MAX = 2.2
-- Cosmetic-only pauses for traffic: 1-2 s stops, every 25-70 s.
local PAUSE_MIN_SECONDS = 1
local PAUSE_MAX_SECONDS = 2
local PAUSE_GAP_MIN = 25
local PAUSE_GAP_MAX = 70

-- ADR-009 hard caps.
local LIMITS: Limits = { people = 400, cars = 120, buses = 6 }
-- Daytime pool the server asks for by default (headroom under the caps for demand growth).
local PEAK_PEOPLE_DAY = 320
local PEAK_CARS_DAY = 120
-- Night keeps ~30% of the crowd (ADR-009 "fewer people at night"). The 00:00-09:00 "closed"
-- window keeps the same late-night city instead of emptying it: a tycoon street at 03:00 still
-- has to look inhabited, it just is not the lunchtime rush.
local PHASE_PEOPLE: { [string]: number } = { day = 1, night = 0.3, closed = 0.3 }
local PHASE_CARS: { [string]: number } = { day = 1, night = 0.45, closed = 0.45 }
local PHASE_BUSES: { [string]: number } = { day = 1, night = 0.5, closed = 0.5 }
local PHASE_CODE: { [string]: number } = { day = 0, night = 1, closed = 2 }
local PHASE_NAME: { string } = { "day", "night", "closed" }

local BUS_LOOP_COUNT = 3

-- Cosmetic palettes (GAME_SPEC §7 / ADR-014). Shared so a client renderer can reproduce exactly
-- what the server draws.
local PALETTE: { Rgb } = {
	{ r = 181, g = 72, b = 47 }, -- brick #B5482F
	{ r = 46, g = 139, b = 139 }, -- canal teal #2E8B8B
	{ r = 217, g = 164, b = 65 }, -- brass #D9A441
	{ r = 74, g = 85, b = 104 }, -- slate #4A5568
	{ r = 90, g = 143, b = 76 }, -- park green #5A8F4C
	{ r = 242, g = 232, b = 213 }, -- cream #F2E8D5
	{ r = 139, g = 75, b = 139 }, -- plum #8B4B8B
	{ r = 196, g = 106, b = 47 }, -- rust #C46A2F
	{ r = 58, g = 63, b = 70 }, -- asphalt #3A3F46
	{ r = 233, g = 226, b = 227 }, -- off-white shirt
}

local SKIN_TONES: { Rgb } = {
	{ r = 224, g = 176, b = 141 }, -- #E0B08D
	{ r = 196, g = 142, b = 105 },
	{ r = 143, g = 96, b = 68 },
	{ r = 107, g = 71, b = 51 },
}

local HAIR_COLORS: { Rgb } = {
	{ r = 46, g = 32, b = 24 }, -- dark brown
	{ r = 96, g = 60, b = 34 }, -- chestnut
	{ r = 208, g = 183, b = 120 }, -- blond
	{ r = 90, g = 90, b = 92 }, -- grey
	{ r = 122, g = 46, b = 32 }, -- auburn
}

--- Seed for the only randomness in the plan. Fixed on purpose: the city has to look the same on
--- every server and in every replay.
local SEED = 20261201

local TWO16 = 65536
local TWO32 = 4294967296

-- Batch wire format. 8-byte header + 7-byte entries, see packBatch.
local BATCH_MAGIC = 76 -- 'L'
local BATCH_VERSION = 1
local BATCH_HEADER_BYTES = 8
local BATCH_ENTRY_BYTES = 7
-- id occupies the low 12 bits of the id+kind word, kind the high 4.
local BATCH_ID_MASK = 4095
local BATCH_KIND_SHIFT = 4096
-- Coordinates are quantized to 0.1 studs after a +32 stud bias, so the range is -32..6523.5.
local QUANT_STUDS = 10
local QUANT_BIAS = 32
local QUANT_MAX = 65535
-- 16 compass steps for actor facing.
local FACING_STEPS = 16
local TAU = math.pi * 2

local KIND_PED = "ped"
local KIND_CAR = "car"
local KIND_BUS = "bus"
local KIND_CODE: { [string]: number } = { ped = 0, car = 1, bus = 2 }
local CODE_KIND: { string } = { KIND_PED, KIND_CAR, KIND_BUS }

local LifePlan = {}

LifePlan.SEED = SEED

LifePlan.LIMITS = LIMITS :: Limits

LifePlan.TUNING = {
	pedSpeedMin = PED_SPEED_MIN,
	pedSpeedMax = PED_SPEED_MAX,
	carSpeed = CAR_SPEED,
	busSpeed = BUS_SPEED,
	carLaneOffset = CAR_LANE_OFFSET,
	batchHz = 10,
	quantStuds = 0.1,
} :: Tuning

LifePlan.ROUTE_KINDS = {
	ped = SIDEWALK_TAG,
	car = ROAD_TAG,
}

LifePlan.PALETTE = PALETTE
LifePlan.SKIN_TONES = SKIN_TONES
LifePlan.HAIR_COLORS = HAIR_COLORS

LifePlan.BATCH = {
	magic = BATCH_MAGIC,
	version = BATCH_VERSION,
	headerBytes = BATCH_HEADER_BYTES,
	entryBytes = BATCH_ENTRY_BYTES,
	quantStuds = 0.1,
	hz = 10,
	-- Worse case at the ADR-009 caps, for the bandwidth note above.
	maxActors = LIMITS.people + LIMITS.cars + LIMITS.buses,
}

LifePlan.PEAK_PEOPLE_DAY = PEAK_PEOPLE_DAY
LifePlan.PEAK_CARS_DAY = PEAK_CARS_DAY

LifePlan.COUNTS = {
	sidewalks = ROAD_COUNT_H * 2 + ROAD_COUNT_V * 2,
	pedRoutes = BLOCKS_W * BLOCKS_H,
	carRoutes = BLOCKS_W * BLOCKS_H,
	busRoutes = BUS_LOOP_COUNT,
	cars = PEAK_CARS_DAY,
	buses = LIMITS.buses,
	pedestrians = PEAK_PEOPLE_DAY,
} :: Counts

LifePlan.GEOMETRY = {
	blocksW = BLOCKS_W,
	blocksH = BLOCKS_H,
	blockPitch = BLOCK_PITCH,
	spanX = SPAN_X,
	spanZ = SPAN_Z,
	centerX = CENTER_X,
	centerZ = CENTER_Z,
	roadHalf = ROAD_HALF,
	roadStuds = ROAD_STUDS,
	roadLengthX = ROAD_LENGTH_X,
	roadLengthZ = ROAD_LENGTH_Z,
	roadTopY = ROAD_TOP_Y,
	sidewalkOffset = SIDEWALK_OFFSET,
	sidewalkWidth = SIDEWALK_WIDTH,
	sidewalkHeight = SIDEWALK_HEIGHT,
	sidewalkCenterY = SIDEWALK_CENTER_Y,
	sidewalkTopY = SIDEWALK_TOP_Y,
	pedRingLength = 4 * (BLOCK_PITCH - 2 * SIDEWALK_OFFSET), -- 216
	carRingLength = 4 * BLOCK_PITCH, -- 288
} :: Geometry

--- Wrap a number into the unsigned 32-bit range (bit32 inputs/outputs are unsigned anyway).
local function u32(value: number): number
	return value % TWO32
end

--- Exact 32-bit multiply (the double-precision equivalent of JS Math.imul). a * b alone can
--- reach 2^64 and lose low bits, so the halves are multiplied separately.
local function imul(a: number, b: number): number
	local aLow = a % TWO16
	local bLow = b % TWO16
	local aHigh = (a - aLow) / TWO16
	local bHigh = (b - bLow) / TWO16
	local low = aLow * bLow
	local mid = (aHigh * bLow + aLow * bHigh) % TWO16
	return (mid * TWO16 + low) % TWO32
end

--- mulberry32: 8-line seeded PRNG (the JS reference algorithm), uniform in [0, 1).
--- Returns a generator so a caller can draw a stream without touching global state.
function LifePlan.mulberry32(seed: number): () -> number
	local state = u32(seed)
	return function(): number
		state = u32(state + 0x6D2B79F5)
		local t = state
		t = imul(bit32.bxor(t, bit32.rshift(t, 15)), bit32.bor(t, 1))
		t = bit32.bxor(u32(t + imul(bit32.bxor(t, bit32.rshift(t, 7)), bit32.bor(t, 61))), t)
		return bit32.bxor(t, bit32.rshift(t, 14)) / TWO32
	end
end

--- One 2-stud ledge per road strip per side, 32 in total. `side` 0 is the -offset side
--- (west/north of the centreline), `side` 1 the +offset one.
function LifePlan.sidewalks(): { PartSpec }
	local specs: { PartSpec } = table.create(LifePlan.COUNTS.sidewalks)

	for row = 0, BLOCKS_H do
		local roadZ = row * BLOCK_PITCH - ROAD_HALF
		for side = 0, 1 do
			local sign = if side == 0 then -1 else 1
			table.insert(specs, {
				name = `SidewalkH_{row}_side{side}`,
				x = CENTER_X,
				y = SIDEWALK_CENTER_Y,
				z = roadZ + sign * SIDEWALK_OFFSET,
				sx = ROAD_LENGTH_X,
				sy = SIDEWALK_HEIGHT,
				sz = SIDEWALK_WIDTH,
				color = SIDEWALK_COLOR,
				material = "Concrete",
				tags = { SIDEWALK_TAG },
			})
		end
	end

	for col = 0, BLOCKS_W do
		local roadX = col * BLOCK_PITCH - ROAD_HALF
		for side = 0, 1 do
			local sign = if side == 0 then -1 else 1
			table.insert(specs, {
				name = `SidewalkV_{col}_side{side}`,
				x = roadX + sign * SIDEWALK_OFFSET,
				y = SIDEWALK_CENTER_Y,
				z = CENTER_Z,
				sx = SIDEWALK_WIDTH,
				sy = SIDEWALK_HEIGHT,
				sz = ROAD_LENGTH_Z,
				color = SIDEWALK_COLOR,
				material = "Concrete",
				tags = { SIDEWALK_TAG },
			})
		end
	end

	return specs
end

--- Distance walked when a route loops back to its first waypoint.
local function loopLength(points: { Waypoint }): number
	local count = #points
	if count < 2 then
		return 0
	end
	local total = 0
	for index = 1, count do
		local from = points[index]
		local to = points[index % count + 1]
		local dx = to.x - from.x
		local dz = to.z - from.z
		total += math.sqrt(dx * dx + dz * dz)
	end
	return total
end

--- Low/high world coordinate of the curb or road line bounding block (row, col).
--- `inset` is measured from each bounding road CENTRELINE towards the block interior: 9 puts the
--- line on the curb, 0 puts it on the asphalt centre (the traffic circuits).
local function ringBounds(row: number, col: number, inset: number): (number, number, number, number)
	local x0 = (col - 1) * BLOCK_PITCH - ROAD_HALF + inset
	local x1 = col * BLOCK_PITCH - ROAD_HALF - inset
	local z0 = (row - 1) * BLOCK_PITCH - ROAD_HALF + inset
	local z1 = row * BLOCK_PITCH - ROAD_HALF - inset
	return x0, x1, z0, z1
end

--- 48 walking rings, one per block, in grid order (row-major: row 1 col 1..8, then row 2...).
--- Each ring traces the four curbs that bound its block: +x along the near curb, +z up the east
--- curb, -x along the far curb, -z down the west curb. Two adjacent rings therefore walk the
--- same road's two curbs in opposite directions, which is the two-way foot traffic the refs show.
function LifePlan.pedRoutes(): { Route }
	local routes: { Route } = table.create(BLOCKS_W * BLOCKS_H)
	for row = 1, BLOCKS_H do
		for col = 1, BLOCKS_W do
			local x0, x1, z0, z1 = ringBounds(row, col, SIDEWALK_OFFSET)
			local points: { Waypoint } = {
				{ x = x0, z = z0 },
				{ x = x1, z = z0 },
				{ x = x1, z = z1 },
				{ x = x0, z = z1 },
			}
			table.insert(routes, {
				name = `Ped_{row}_{col}`,
				tag = SIDEWALK_TAG,
				points = points,
				length = loopLength(points),
			})
		end
	end
	return routes
end

--- 48 driving circuits, one per block, on the ROAD CENTRELINES (inset 0). The +3 lane offset is applied by
--- the caller, so one circuit serves its whole lane; four intersections per lap is the "turn at
--- intersections" behaviour, and neighbouring circuits produce opposite lanes on a shared road.
function LifePlan.carRoutes(): { Route }
	local routes: { Route } = table.create(BLOCKS_W * BLOCKS_H)
	for row = 1, BLOCKS_H do
		for col = 1, BLOCKS_W do
			local x0, x1, z0, z1 = ringBounds(row, col, 0)
			local points: { Waypoint } = {
				{ x = x0, z = z0 },
				{ x = x1, z = z0 },
				{ x = x1, z = z1 },
				{ x = x0, z = z1 },
			}
			table.insert(routes, {
				name = `Car_{row}_{col}`,
				tag = ROAD_TAG,
				points = points,
				length = loopLength(points),
			})
		end
	end
	return routes
end

--- A ring route inset `amount` studs toward its own interior. On a block ring the right-hand
--- lane is exactly this: because the ring is traversed in one rotational direction, "3 studs to
--- the right of travel" is the same side on all four sides, so the lane is a concentric ring
--- (this is why cars hug the block they circle and never snap sideways at a corner). Neighbouring
--- blocks share a road and inset away from each other, which is right-hand traffic for free.
function LifePlan.insetRing(route: Route, amount: number): Route
	local points = route.points
	if #points == 0 or amount == 0 then
		return route
	end

	local minX, maxX = math.huge, -math.huge
	local minZ, maxZ = math.huge, -math.huge
	for _, point in points do
		minX = math.min(minX, point.x)
		maxX = math.max(maxX, point.x)
		minZ = math.min(minZ, point.z)
		maxZ = math.max(maxZ, point.z)
	end

	-- Insetting more than half a side would turn the ring inside out; clamp instead of folding.
	local limit = math.abs(math.min(maxX - minX, maxZ - minZ)) / 2 - 0.5
	local inset = math.clamp(amount, -limit, limit)

	local inner: { Waypoint } = table.create(#points)
	for _, point in points do
		local x = point.x
		if math.abs(x - minX) < 1e-6 then
			x = minX + inset
		elseif math.abs(x - maxX) < 1e-6 then
			x = maxX - inset
		end
		local z = point.z
		if math.abs(z - minZ) < 1e-6 then
			z = minZ + inset
		elseif math.abs(z - maxZ) < 1e-6 then
			z = maxZ - inset
		end
		table.insert(inner, { x = x, z = z })
	end

	return {
		name = `{route.name}_lane`,
		tag = route.tag,
		points = inner,
		length = loopLength(inner),
	}
end

--- Three long concentric bus loops on road centrelines (outer ring, mid ring, plaza ring):
--- 2016 / 1440 / 864 studs. Buses only ever run these — fixed, long and readable from above.
function LifePlan.busRoutes(): { Route }
	local layouts: { { x0: number, x1: number, z0: number, z1: number } } = {
		{ x0 = -8, x1 = SPAN_X + 8, z0 = -8, z1 = SPAN_Z + 8 },
		{
			x0 = BLOCK_PITCH - 8,
			x1 = 7 * BLOCK_PITCH - 8,
			z0 = BLOCK_PITCH - 8,
			z1 = 5 * BLOCK_PITCH - 8,
		},
		{
			x0 = 2 * BLOCK_PITCH - 8,
			x1 = 6 * BLOCK_PITCH - 8,
			z0 = 2 * BLOCK_PITCH - 8,
			z1 = 4 * BLOCK_PITCH - 8,
		},
	}

	local routes: { Route } = table.create(#layouts)
	for index, box in layouts do
		local points: { Waypoint } = {
			{ x = box.x0, z = box.z0 },
			{ x = box.x1, z = box.z0 },
			{ x = box.x1, z = box.z1 },
			{ x = box.x0, z = box.z1 },
		}
		table.insert(routes, {
			name = `BusLoop_{index}`,
			tag = ROAD_TAG,
			points = points,
			length = loopLength(points),
		})
	end
	return routes
end

--- The two avenue loops the refs' traffic runs on: the ring around the central park (the
--- "Grand Parade") and the city perimeter. Both sit on road centrelines, so the same insetRing
--- lane offset gives right-hand lanes exactly like the block rings.
function LifePlan.avenueCarRoutes(): { Route }
	local boxes: { { x0: number, x1: number, z0: number, z1: number } } = {
		-- Grand Parade: the ring bounding the central 2x2 park (rows 3-4, cols 4-5).
		{
			x0 = 3 * BLOCK_PITCH - 8,
			x1 = 5 * BLOCK_PITCH - 8,
			z0 = 2 * BLOCK_PITCH - 8,
			z1 = 4 * BLOCK_PITCH - 8,
		},
		-- City perimeter (the outer road ring, half off the city edge like the outer block rings).
		{ x0 = -8, x1 = SPAN_X + 8, z0 = -8, z1 = SPAN_Z + 8 },
	}
	local routes: { Route } = table.create(#boxes)
	for index, box in boxes do
		local points: { Waypoint } = {
			{ x = box.x0, z = box.z0 },
			{ x = box.x1, z = box.z0 },
			{ x = box.x1, z = box.z1 },
			{ x = box.x0, z = box.z1 },
		}
		table.insert(routes, {
			name = if index == 1 then "Car_Ave_ParkRing" else "Car_Ave_Perimeter",
			tag = ROAD_TAG,
			points = points,
			length = loopLength(points),
		})
	end
	return routes
end

LifePlan.AVENUE_SPEED = AVENUE_SPEED
LifePlan.AVENUE_SHARE = AVENUE_SHARE

--- Share of the daytime crowd that is out in `phase`. Unknown phases count as day.
function LifePlan.peopleFactor(phase: string?): number
	if phase == nil then
		return 1
	end
	return PHASE_PEOPLE[phase] or 1
end

--- Share of the daytime traffic still driving in `phase`.
function LifePlan.carFactor(phase: string?): number
	if phase == nil then
		return 1
	end
	return PHASE_CARS[phase] or 1
end

--- How many buses run in `phase`: the full 6 by day, never zero.
function LifePlan.busPool(phase: string?): number
	local factor = if phase ~= nil then (PHASE_BUSES[phase] or 1) else 1
	return math.clamp(math.round(LIMITS.buses * factor), 1, LIMITS.buses)
end

--- Crowd size: `peak` people scaled by the phase, hard-clamped to the ADR-009 cap.
function LifePlan.peoplePool(peak: number?, phase: string?): number
	local base = math.max(0, math.floor(peak or PEAK_PEOPLE_DAY))
	return math.clamp(math.round(base * LifePlan.peopleFactor(phase)), 0, LIMITS.people)
end

--- Car count: `peak` cars scaled by the phase, hard-clamped to the ADR-009 cap.
function LifePlan.carPool(peak: number?, phase: string?): number
	local base = math.max(0, math.floor(peak or PEAK_CARS_DAY))
	return math.clamp(math.round(base * LifePlan.carFactor(phase)), 0, LIMITS.cars)
end

--- Weight table for `count` routes: every route starts at 1, and `boosts[index]` adds to it
--- (demand from open shops and the central plaza). Missing/negative boosts count as 0.
function LifePlan.routeWeights(count: number, boosts: { number }?): { number }
	local weights = table.create(count, 1)
	if boosts == nil then
		return weights
	end
	for index = 1, count do
		local boost = boosts[index]
		if boost ~= nil and boost > 0 then
			weights[index] = 1 + boost
		end
	end
	return weights
end

--- Split `total` over `weights` with the largest-remainder method: the floor share is handed out
--- first, then the leftover units go to the biggest fractional remainders (ties to the lower
--- index). Deterministic, and the result always sums to exactly `total`.
function LifePlan.allocate(total: number, weights: { number }): { number }
	local count = #weights
	local counts = table.create(count, 0)
	if count == 0 or total <= 0 then
		return counts
	end

	local sum = 0
	for _, weight in weights do
		sum += math.max(0, weight)
	end
	if sum <= 0 then
		-- Degenerate weight table: fall back to an even split instead of dividing by zero.
		for index = 1, count do
			weights[index] = 1
		end
		sum = count
	end

	local remainders: { { index: number, fraction: number } } = table.create(count)
	local assigned = 0
	for index = 1, count do
		local share = total * math.max(0, weights[index]) / sum
		local floorShare = math.floor(share)
		counts[index] = floorShare
		assigned += floorShare
		table.insert(remainders, { index = index, fraction = share - floorShare })
	end

	table.sort(remainders, function(a, b): boolean
		if a.fraction == b.fraction then
			return a.index < b.index
		end
		return a.fraction > b.fraction
	end)

	local extra = total - assigned
	local cursor = 1
	while extra > 0 and #remainders > 0 do
		local slot = remainders[cursor]
		counts[slot.index] += 1
		extra -= 1
		cursor = cursor % #remainders + 1
	end

	return counts
end

--- `count` pedestrians on `route`, spread over its ring by even slots with a seeded jitter inside
--- each slot so the spacing never looks like a grid. `offsetSeed` numbers the slots globally.
local function addPedRoute(
	routeIndex: number,
	count: number,
	rng: () -> number,
	spots: { NpcSpot },
	tintStart: number
): ()
	local slotSize = 1 / count
	for slot = 1, count do
		local jitter = (rng() - 0.5) * slotSize * 0.6
		local startT = ((slot - 1) * slotSize + slotSize / 2 + jitter) % 1
		table.insert(spots, {
			routeIndex = routeIndex,
			startT = startT,
			speedStudsPerSec = PED_SPEED_MIN + rng() * (PED_SPEED_MAX - PED_SPEED_MIN),
			tintSeed = tintStart + slot,
			reverse = rng() < 0.5,
		})
	end
end

--- The pedestrian roster: `people` walkers (default: the daytime pool) spread over the block
--- rings in proportion to `weights` (default: equal). Deterministic in (seed, phase, weights).
function LifePlan.npcSpawns(routes: { Route }, seed: number?, opts: PedOptions?): { NpcSpot }
	local routeCount = #routes
	if routeCount == 0 then
		return {}
	end

	local options: PedOptions = opts or {}
	local total = LifePlan.peoplePool(options.people, options.phase)
	local weights: { number }
	local given = options.weights
	if given == nil or #given ~= routeCount then
		weights = LifePlan.routeWeights(routeCount, nil)
	else
		weights = given
	end

	local counts = LifePlan.allocate(total, weights)
	local rng = LifePlan.mulberry32(seed or SEED)
	local spots: { NpcSpot } = table.create(total)
	local tint = 0

	for index = 1, routeCount do
		local count = counts[index]
		if count > 0 then
			addPedRoute(index, count, rng, spots, tint)
			tint += count
		end
	end

	return spots
end

--- Cars on the 48 block circuits plus buses on the 3 long loops, spread by the same weight table
--- (so demand-dense districts get more traffic). Deterministic in (seed, phase, weights).
function LifePlan.vehicleSpawns(seed: number?, opts: VehicleOptions?): { VehicleSpot }
	local options: VehicleOptions = opts or {}
	local spots: { VehicleSpot } = {}

	local busRoutes = LifePlan.busRoutes()
	local busCount = math.clamp(
		math.floor(if options.buses ~= nil then options.buses else LifePlan.busPool(options.phase)),
		0,
		LIMITS.buses
	)
	local rng = LifePlan.mulberry32(u32((seed or SEED) + 7919))

	if busCount > 0 and #busRoutes > 0 then
		local perLoop = math.ceil(busCount / #busRoutes)
		for index = 1, busCount do
			local loopIndex = (index - 1) % #busRoutes + 1
			local slot = math.floor((index - 1) / #busRoutes)
			table.insert(spots, {
				routeIndex = loopIndex,
				routeSet = "bus",
				kind = "bus",
				laneOffset = BUS_LANE_OFFSET,
				startT = ((slot + 0.5) / perLoop + (rng() - 0.5) * 0.05) % 1,
				speedStudsPerSec = BUS_SPEED,
			})
		end
	end

	local carRoutes = LifePlan.carRoutes()
	local avenueRoutes = LifePlan.avenueCarRoutes()
	local carCount = LifePlan.carPool(options.cars, options.phase)
	if carCount > 0 then
		local givenShare = options.avenueShare
		local share: number = if type(givenShare) == "number"
				and givenShare == givenShare
				and givenShare >= 0
				and givenShare <= 1
			then givenShare
			else AVENUE_SHARE
		local avenueCount = if #avenueRoutes > 0 then math.floor(carCount * share + 0.5) else 0
		local ringCount = carCount - avenueCount

		-- Avenue cars: spread evenly along the big loops, a touch slower than ring racers.
		if avenueCount > 0 then
			for index = 1, avenueCount do
				local routeIndex = (index - 1) % #avenueRoutes + 1
				table.insert(spots, {
					routeIndex = routeIndex,
					routeSet = "avenue",
					kind = "car",
					laneOffset = CAR_LANE_OFFSET,
					startT = ((index - 0.5) / avenueCount + (rng() - 0.5) * 0.02) % 1,
					speedStudsPerSec = AVENUE_SPEED,
				})
			end
		end

		if ringCount > 0 and #carRoutes > 0 then
			local weights: { number }
			local given = options.weights
			if given == nil or #given ~= #carRoutes then
				weights = LifePlan.routeWeights(#carRoutes, nil)
			else
				weights = given
			end
			local counts = LifePlan.allocate(ringCount, weights)

			for routeIndex = 1, #carRoutes do
				local count = counts[routeIndex]
				local slotSize = if count > 0 then 1 / count else 0
				for slot = 1, count do
					local jitter = (rng() - 0.5) * slotSize * 0.4
					table.insert(spots, {
						routeIndex = routeIndex,
						routeSet = "car",
						kind = "car",
						laneOffset = CAR_LANE_OFFSET,
						startT = ((slot - 1) * slotSize + slotSize / 2 + jitter) % 1,
						speedStudsPerSec = CAR_SPEED,
					})
				end
			end
		end
	end

	return spots
end

--- Cosmetic-only pause schedule for one vehicle: `count` (startAfter, duration) pairs, recycled by
--- the engine as the vehicle drives. Durations are 1-2 s, gaps 25-70 s — long enough to read as
--- "stopped at the corner", short enough never to look stuck.
function LifePlan.vehiclePauses(
	seed: number,
	count: number
): { { after: number, duration: number } }
	local rng = LifePlan.mulberry32(u32(seed))
	local pauses = table.create(count)
	for _ = 1, count do
		table.insert(pauses, {
			duration = PAUSE_MIN_SECONDS + rng() * (PAUSE_MAX_SECONDS - PAUSE_MIN_SECONDS),
			after = PAUSE_GAP_MIN + rng() * (PAUSE_GAP_MAX - PAUSE_GAP_MIN),
		})
	end
	return pauses
end

--- (x, z) of the point `t` (0..1) along a route, interpolated between waypoints and wrapping
--- back to the first one at t = 1. t may be negative or > 1 (callers just add to it forever).
function LifePlan.pointAt(route: Route, t: number): (number, number)
	local points = route.points
	local count = #points
	if count == 0 or route.length <= 0 then
		error(`LifePlan.pointAt: route "{route.name}" has no geometry`)
	end

	local first = points[1]
	if count == 1 then
		return first.x, first.z
	end

	local travelled = (t % 1) * route.length
	if travelled < 0 then
		travelled += route.length
	end

	local fromX = first.x
	local fromZ = first.z
	for index = 2, count + 1 do
		local to = points[if index > count then 1 else index]
		local dx = to.x - fromX
		local dz = to.z - fromZ
		local segment = math.sqrt(dx * dx + dz * dz)
		if travelled <= segment or index == count + 1 then
			if segment <= 0 then
				return fromX, fromZ
			end
			local alpha = math.clamp(travelled / segment, 0, 1)
			return fromX + dx * alpha, fromZ + dz * alpha
		end
		travelled -= segment
		fromX = to.x
		fromZ = to.z
	end

	return fromX, fromZ
end

-- Long enough to clear floating point noise, short enough that a heading still reads as the
-- segment it is on (fraction of a route, ~0.5 studs on the shortest ring).
local HEADING_EPSILON = 0.0005

--- Unit (dx, dz) of travel at `t`. Zero-length routes and standstill jitter fall back to +z.
function LifePlan.headingAt(route: Route, t: number): (number, number)
	local x0, z0 = LifePlan.pointAt(route, t)
	local x1, z1 = LifePlan.pointAt(route, t + HEADING_EPSILON)
	local dx = x1 - x0
	local dz = z1 - z0
	local length = math.sqrt(dx * dx + dz * dz)
	if length <= 1e-6 then
		return 0, 1
	end
	return dx / length, dz / length
end

--- 16-way facing index for a heading: 0 = +x (east), 4 = +z (south), 8 = -x, 12 = -z.
function LifePlan.facingIndex(dx: number, dz: number): number
	if dx * dx + dz * dz <= 1e-12 then
		return 0
	end
	local step = math.atan2(dz, dx) / TAU * FACING_STEPS
	return math.floor(step + 0.5) % FACING_STEPS
end

--- Unit heading of a facing index (the inverse of facingIndex).
function LifePlan.facingVector(index: number): (number, number)
	local angle = (index % FACING_STEPS) / FACING_STEPS * TAU
	return math.cos(angle), math.sin(angle)
end

--- World coordinate -> wire coordinate (0.1 stud steps after a +32 stud bias), clamped to u16.
function LifePlan.quantizeCoord(value: number): number
	if value ~= value then
		return QUANT_BIAS * QUANT_STUDS
	end
	return math.clamp(math.round((value + QUANT_BIAS) * QUANT_STUDS), 0, QUANT_MAX)
end

--- Wire coordinate -> world coordinate.
function LifePlan.dequantizeCoord(quantized: number): number
	return quantized / QUANT_STUDS - QUANT_BIAS
end

--- Phase -> wire code ("day" 0, "night" 1, "closed" 2; unknown folds to day).
function LifePlan.phaseCode(phase: string?): number
	if phase == nil then
		return 0
	end
	return PHASE_CODE[phase] or 0
end

--- Wire code -> phase name.
function LifePlan.phaseName(code: number): string
	return PHASE_NAME[code + 1] or "day"
end

--- Kind -> wire code (unknown kinds fold to "ped").
local function kindCode(kind: string): number
	return KIND_CODE[kind] or 0
end

--- Wire code -> kind, defaulting to "ped" so a corrupt byte can never crash a client loop.
local function codeKind(code: number): string
	return CODE_KIND[code + 1] or KIND_PED
end

--- Encode one tick of every actor as a single compact string:
---   header: magic(1) version(1) count(2) phase(1) reserved(1) tick(2)
---   entry : idKind(2) x(2) z(2) facing(1)   -- 7 bytes, little endian
--- idKind = id + kind * 4096 (ids 1..4095), x/z quantized to 0.1 studs, facing 0..15.
--- One RemoteEvent argument per tick, ~3.7 KB at the ADR-009 caps.
function LifePlan.packBatch(entries: { ActorState }, phase: string?, tick: number?): string
	local count = #entries
	local bufferLength = BATCH_HEADER_BYTES + count * BATCH_ENTRY_BYTES
	local data = buffer.create(bufferLength)

	buffer.writeu8(data, 0, BATCH_MAGIC)
	buffer.writeu8(data, 1, BATCH_VERSION)
	buffer.writeu16(data, 2, math.clamp(count, 0, 65535))
	buffer.writeu8(data, 4, LifePlan.phaseCode(phase))
	buffer.writeu8(data, 5, 0)
	buffer.writeu16(data, 6, if tick ~= nil then tick % 65536 else 0)

	local offset = BATCH_HEADER_BYTES
	for index = 1, count do
		local entry = entries[index]
		local id = math.clamp(math.floor(entry.id), 0, BATCH_ID_MASK)
		local packedId = id + kindCode(entry.kind) * BATCH_KIND_SHIFT
		buffer.writeu16(data, offset, packedId)
		buffer.writeu16(data, offset + 2, LifePlan.quantizeCoord(entry.x))
		buffer.writeu16(data, offset + 4, LifePlan.quantizeCoord(entry.z))
		buffer.writeu8(data, offset + 6, math.clamp(math.floor(entry.facing), 0, FACING_STEPS - 1))
		offset += BATCH_ENTRY_BYTES
	end

	return buffer.tostring(data)
end

--- Decode one packBatch payload (a string, or a buffer for callers that keep it as bytes).
--- A truncated tail is ignored rather than throwing: a client that misses bytes should keep
--- rendering the actors it did get, not stop the world.
function LifePlan.unpackBatch(payload: string | buffer): Batch
	local data = if type(payload) == "string" then buffer.fromstring(payload) else payload
	local size = buffer.len(data)
	if size < BATCH_HEADER_BYTES then
		error(`LifePlan.unpackBatch: payload is {size} bytes, header needs {BATCH_HEADER_BYTES}`)
	end

	local magic = buffer.readu8(data, 0)
	if magic ~= BATCH_MAGIC then
		error(`LifePlan.unpackBatch: bad magic {magic}, expected {BATCH_MAGIC}`)
	end

	local version = buffer.readu8(data, 1)
	local declared = buffer.readu16(data, 2)
	local phase = LifePlan.phaseName(buffer.readu8(data, 4))
	local tick = buffer.readu16(data, 6)

	local available = (size - BATCH_HEADER_BYTES) // BATCH_ENTRY_BYTES
	local count = math.min(declared, available)
	local entries: { ActorState } = table.create(count)

	local offset = BATCH_HEADER_BYTES
	for _ = 1, count do
		local packedId = buffer.readu16(data, offset)
		local id = packedId % BATCH_KIND_SHIFT
		local kind = codeKind((packedId - id) // BATCH_KIND_SHIFT)
		table.insert(entries, {
			id = id,
			kind = kind,
			x = LifePlan.dequantizeCoord(buffer.readu16(data, offset + 2)),
			z = LifePlan.dequantizeCoord(buffer.readu16(data, offset + 4)),
			facing = buffer.readu8(data, offset + 6) % FACING_STEPS,
		})
		offset += BATCH_ENTRY_BYTES
	end

	return {
		header = { version = version, count = count, phase = phase, tick = tick },
		entries = entries,
	}
end

--- 1-based palette index for a tint seed (shirt colour, car paint).
function LifePlan.variantOf(tintSeed: number): number
	return (math.max(1, math.floor(tintSeed)) - 1) % #PALETTE + 1
end

--- Colour of a 1-based palette index.
function LifePlan.variantColor(variant: number): Rgb
	return PALETTE[(math.floor(variant) - 1) % #PALETTE + 1]
end

return LifePlan
