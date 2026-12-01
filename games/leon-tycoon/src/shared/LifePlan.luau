--!strict
-- src/shared/LifePlan.luau
-- Deterministic plan for the living-city layer: sidewalk ledges, pedestrian walking loops, car
-- lanes and the pedestrian/vehicle spawn tables. The pure half of the city-life system
-- (src/server/systems/CityLife.luau): plain numbers, no Instances, no engine calls, so
-- tests/life_plan.spec.luau runs it headlessly through Lune.
--
-- Geometry mirrors CityLogic / WorldGenPlan exactly (block pitch = 7 slabs * 8 + 16 road = 72;
-- city span 560 x 416, centre (280, 208); 7 east-west roads at z = row * 72 - 8 and 9
-- north-south roads at x = col * 72 - 8, each 16 studs wide). Every road strip carries two
-- sidewalk ledges 9 studs off its centreline (road half 8 + 1 curb), and that centreline is
-- where pedestrians walk — peds never share a car lane, and cars keep a +/-3 lane offset off
-- the road centre. WorldGenPlan's road strips are the single source of truth for that grid;
-- the constants below are a copy (this module stays require-free so Lune can load it), and
-- the spec pins them against CityLogic so the two cannot drift silently.
--
-- Determinism: everything is a closed-form function of the grid except the pedestrian speed
-- jitter, which comes from mulberry32 seeded by LifePlan.SEED. Same seed -> identical plan.
--
-- Part budget (why the counts are what they are):
--   * sidewalks   32 parts, static (7 + 9 road strips x 2 sides)
--   * pedestrians 120 actors x 2 parts = 240 moving parts, updated at 10 Hz
--   * cars         24 actors x 6 parts = 144 moving parts
--   * buses         4 actors x 9 parts =  36 moving parts
--   -> 420 moving anchored parts per 10 Hz tick, one task.spawn loop (CityLife.step).

export type Rgb = { r: number, g: number, b: number }

--- One point on a route. Routes are flat (x, z) — the engine picks the height (curb, road).
export type Waypoint = { x: number, z: number }

--- A walking/driving loop. `length` is the distance travelled in ONE full loop, so the 2-point
--- car routes are double their out-and-back span (they ping-pong).
export type Route = {
	name: string,
	-- CollectionService tag of the surface this route runs on ("Sidewalk" / "Road").
	tag: string,
	points: { Waypoint },
	length: number,
}

export type VehicleKind = "car" | "bus"

--- One vehicle: which route, which lane, where it starts, how fast it cruises.
export type VehicleSpot = {
	routeIndex: number,
	kind: VehicleKind,
	-- Perpendicular offset from the route centreline in studs (+3 = right lane).
	laneOffset: number,
	-- Start position as a fraction of the route (0..1).
	startT: number,
	speedStudsPerSec: number,
}

--- One pedestrian: which loop, where it starts, how fast it walks, which shirt it wears.
export type NpcSpot = {
	routeIndex: number,
	startT: number,
	speedStudsPerSec: number,
	-- 1-based spawn index; the engine picks shirt colour from it.
	tintSeed: number,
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
	sidewalkOffset: number,
	sidewalkWidth: number,
	sidewalkHeight: number,
	sidewalkCenterY: number,
	sidewalkTopY: number,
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

-- Light concrete (#C8BFAF) — deliberately duller than the cream buildings so the city reads.
local SIDEWALK_COLOR: Rgb = { r = 200, g = 191, b = 175 }

local SIDEWALK_TAG = "Sidewalk"
local ROAD_TAG = "Road"

-- Traffic. Right-hand lanes: a car offset +3 drives on the right of its direction of travel.
local CAR_LANE_OFFSET = 3
local BUS_LANE_OFFSET = 3
local CAR_SPEED = 14
local BUS_SPEED = 9
local CARS_PER_ROUTE = 2

-- Pedestrians walk at a strolling pace (studs/sec), jittered across the range per spawn.
local PED_SPEED_MIN = 2.5
local PED_SPEED_MAX = 4

-- Which car routes get a bus instead of cars (1-based, deterministic — "occasional" buses).
local BUS_ROUTE_INDICES: { number } = { 2, 7, 11, 14 }

local PEDESTRIAN_COUNT = 120
local CAR_COUNT = 24
local BUS_COUNT = 4

--- Seed for the only randomness in the plan (pedestrian speed jitter). Fixed on purpose: the
--- city has to look the same on every server and in every replay.
local SEED = 20261201

local TWO16 = 65536
local TWO32 = 4294967296

local LifePlan = {}

LifePlan.SEED = SEED

LifePlan.COUNTS = {
	sidewalks = ROAD_COUNT_H * 2 + ROAD_COUNT_V * 2,
	pedRoutes = ROAD_COUNT_H + ROAD_COUNT_V,
	carRoutes = ROAD_COUNT_H + ROAD_COUNT_V,
	cars = CAR_COUNT,
	buses = BUS_COUNT,
	pedestrians = PEDESTRIAN_COUNT,
} :: Counts

LifePlan.ROUTE_KINDS = {
	ped = SIDEWALK_TAG,
	car = ROAD_TAG,
}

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
	sidewalkOffset = SIDEWALK_OFFSET,
	sidewalkWidth = SIDEWALK_WIDTH,
	sidewalkHeight = SIDEWALK_HEIGHT,
	sidewalkCenterY = SIDEWALK_CENTER_Y,
	sidewalkTopY = SIDEWALK_TOP_Y,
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

--- 16 walking loops, one per road strip, in grid order: 7 east-west loops then 9 north-south.
--- Each loop is the rectangle a pedestrian traces around one strip: down the -offset curb,
--- across the end, back up the +offset curb, across the start end.
function LifePlan.pedRoutes(): { Route }
	local routes: { Route } = table.create(ROAD_COUNT_H + ROAD_COUNT_V)
	local startX = CENTER_X - ROAD_LENGTH_X / 2 -- -8
	local endX = CENTER_X + ROAD_LENGTH_X / 2 -- 568
	local startZ = CENTER_Z - ROAD_LENGTH_Z / 2 -- -8
	local endZ = CENTER_Z + ROAD_LENGTH_Z / 2 -- 424

	for row = 0, BLOCKS_H do
		local roadZ = row * BLOCK_PITCH - ROAD_HALF
		local nearZ = roadZ - SIDEWALK_OFFSET
		local farZ = roadZ + SIDEWALK_OFFSET
		local points: { Waypoint } = {
			{ x = startX, z = nearZ },
			{ x = endX, z = nearZ },
			{ x = endX, z = farZ },
			{ x = startX, z = farZ },
		}
		table.insert(routes, {
			name = `PedH_{row}`,
			tag = SIDEWALK_TAG,
			points = points,
			length = loopLength(points),
		})
	end

	for col = 0, BLOCKS_W do
		local roadX = col * BLOCK_PITCH - ROAD_HALF
		local nearX = roadX - SIDEWALK_OFFSET
		local farX = roadX + SIDEWALK_OFFSET
		local points: { Waypoint } = {
			{ x = nearX, z = startZ },
			{ x = nearX, z = endZ },
			{ x = farX, z = endZ },
			{ x = farX, z = startZ },
		}
		table.insert(routes, {
			name = `PedV_{col}`,
			tag = SIDEWALK_TAG,
			points = points,
			length = loopLength(points),
		})
	end

	return routes
end

--- 16 driving paths along the road CENTRELINES (the +/-3 lane offset is applied by the caller,
--- so one route serves both directions). Two waypoints each: the car cruises to the far end and
--- ping-pongs back, which is how Monopoly Tycoon traffic mostly reads at this camera height.
function LifePlan.carRoutes(): { Route }
	local routes: { Route } = table.create(ROAD_COUNT_H + ROAD_COUNT_V)
	local startX = CENTER_X - ROAD_LENGTH_X / 2
	local endX = CENTER_X + ROAD_LENGTH_X / 2
	local startZ = CENTER_Z - ROAD_LENGTH_Z / 2
	local endZ = CENTER_Z + ROAD_LENGTH_Z / 2

	for row = 0, BLOCKS_H do
		local points: { Waypoint } = {
			{ x = startX, z = row * BLOCK_PITCH - ROAD_HALF },
			{ x = endX, z = row * BLOCK_PITCH - ROAD_HALF },
		}
		table.insert(routes, {
			name = `CarH_{row}`,
			tag = ROAD_TAG,
			points = points,
			length = loopLength(points),
		})
	end

	for col = 0, BLOCKS_W do
		local points: { Waypoint } = {
			{ x = col * BLOCK_PITCH - ROAD_HALF, z = startZ },
			{ x = col * BLOCK_PITCH - ROAD_HALF, z = endZ },
		}
		table.insert(routes, {
			name = `CarV_{col}`,
			tag = ROAD_TAG,
			points = points,
			length = loopLength(points),
		})
	end

	return routes
end

local function isBusRoute(index: number): boolean
	for _, value in BUS_ROUTE_INDICES do
		if value == index then
			return true
		end
	end
	return false
end

--- 24 cars + 4 buses placed on the 16 car routes. Assignment is closed-form (no RNG): the four
--- bus routes are fixed, every other route carries two cars, the cars alternate lane and every
--- vehicle starts evenly spread along its own route. `seed` keeps the call shape uniform with
--- npcSpawns and is reserved for later dispatch tuning; it does not change the result.
function LifePlan.vehicleSpawns(seed: number?): { VehicleSpot }
	local _ = seed
	local spots: { VehicleSpot } = table.create(CAR_COUNT + BUS_COUNT)
	local routes = LifePlan.carRoutes()
	local carIndex = 0
	local busIndex = 0

	for routeIndex = 1, #routes do
		if isBusRoute(routeIndex) then
			table.insert(spots, {
				routeIndex = routeIndex,
				kind = "bus",
				laneOffset = BUS_LANE_OFFSET,
				startT = busIndex / BUS_COUNT,
				speedStudsPerSec = BUS_SPEED,
			})
			busIndex += 1
		else
			for slot = 1, CARS_PER_ROUTE do
				table.insert(spots, {
					routeIndex = routeIndex,
					kind = "car",
					laneOffset = if carIndex % 2 == 0 then CAR_LANE_OFFSET else -CAR_LANE_OFFSET,
					startT = (slot - 1) / CARS_PER_ROUTE,
					speedStudsPerSec = CAR_SPEED,
				})
				carIndex += 1
			end
		end
	end

	return spots
end

--- Pedestrians spread evenly over the walking loops: `bucket` of route `index` out of `total`
--- (floor differences), so 120 walkers on 16 loops give 8 routes 8 and 8 routes 7.
local function bucketSize(total: number, buckets: number, index: number): number
	return math.floor(index * total / buckets) - math.floor((index - 1) * total / buckets)
end

--- 120 walkers across the 16 pedestrian loops. Speeds jitter over [2.5, 4] from the seeded
--- PRNG; tintSeed is the 1-based spawn index (the engine maps it to a shirt colour).
function LifePlan.npcSpawns(pedRoutes: { Route }, seed: number?): { NpcSpot }
	local routeCount = #pedRoutes
	if routeCount == 0 then
		return {}
	end

	local rng = LifePlan.mulberry32(seed or SEED)
	local spots: { NpcSpot } = table.create(PEDESTRIAN_COUNT)
	local tint = 0

	for routeIndex = 1, routeCount do
		local count = bucketSize(PEDESTRIAN_COUNT, routeCount, routeIndex)
		for slot = 1, count do
			tint += 1
			table.insert(spots, {
				routeIndex = routeIndex,
				startT = (slot - 1) / count,
				speedStudsPerSec = PED_SPEED_MIN + rng() * (PED_SPEED_MAX - PED_SPEED_MIN),
				tintSeed = tint,
			})
		end
	end

	return spots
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

-- Long enough to clear floating point noise, short enough that a car's heading still reads as
-- the segment it is on (fraction of a route, ~0.5 studs on the longest loop).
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

return LifePlan
