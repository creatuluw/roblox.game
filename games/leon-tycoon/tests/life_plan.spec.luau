--!strict
-- tests/life_plan.spec.luau
-- Contract for src/shared/LifePlan.luau: the deterministic living-city plan (sidewalks,
-- pedestrian loops, car lanes, vehicle and citizen spawns). Pins the counts the engine budgets
-- for (32 ledges, 16 walking loops, 16 car routes, 24 cars, 4 buses, 120 citizens), the
-- sidewalk/lane geometry against the CityLogic road grid, the seeded PRNG, and determinism.
--
-- Runs headless via `lune run tools/test.luau leon-tycoon`. CityLife (the part-creating engine
-- half) has no spec on purpose: it needs Instances, so it is a Studio playtest.

type Rgb = { r: number, g: number, b: number }

type PartSpec = {
	name: string,
	x: number,
	y: number,
	z: number,
	sx: number,
	sy: number,
	sz: number,
	color: Rgb,
	material: string,
	tags: { string },
}

type Waypoint = { x: number, z: number }

type Route = {
	name: string,
	tag: string,
	points: { Waypoint },
	length: number,
}

type VehicleSpot = {
	routeIndex: number,
	kind: string,
	laneOffset: number,
	startT: number,
	speedStudsPerSec: number,
}

type NpcSpot = {
	routeIndex: number,
	startT: number,
	speedStudsPerSec: number,
	tintSeed: number,
}

local EPSILON = 1e-6

return function(t, m)
	local CityLogic = m["game/CityLogic"]
	local LifePlan = m["game/LifePlan"]

	local blockPitch = CityLogic.SLABS_PER_SIDE * CityLogic.SLAB_STUDS + CityLogic.ROAD_STUDS
	local sidewalks: { PartSpec } = LifePlan.sidewalks()
	local pedRoutes: { Route } = LifePlan.pedRoutes()
	local carRoutes: { Route } = LifePlan.carRoutes()
	local vehicleSpots: { VehicleSpot } = LifePlan.vehicleSpawns()
	local npcSpots: { NpcSpot } = LifePlan.npcSpawns(pedRoutes)

	local function near(a: number, b: number): boolean
		return math.abs(a - b) <= EPSILON
	end

	local function hasTag(part: PartSpec, tag: string): boolean
		for _, value in part.tags do
			if value == tag then
				return true
			end
		end
		return false
	end

	local function isRgb(color: Rgb, r: number, g: number, b: number): boolean
		return color.r == r and color.g == g and color.b == b
	end

	-- Group spawns per route so "spread out" and "no duplicates" can be checked per route.
	local function groupByRoute(spots: { any }): { [number]: { any } }
		local groups: { [number]: { any } } = {}
		for _, spot in spots do
			local group = groups[spot.routeIndex]
			if group == nil then
				group = {}
				groups[spot.routeIndex] = group
			end
			table.insert(group, spot)
		end
		return groups
	end

	t:test(
		"the plan's grid matches CityLogic: pitch 72, span 560 x 416, centre (280, 208)",
		function()
			local geometry = LifePlan.GEOMETRY
			assert(
				geometry.blockPitch == blockPitch,
				`pitch is {geometry.blockPitch}, CityLogic gives {blockPitch}`
			)
			local spanX = CityLogic.BLOCKS_W * CityLogic.SLABS_PER_SIDE * CityLogic.SLAB_STUDS
				+ (CityLogic.BLOCKS_W - 1) * CityLogic.ROAD_STUDS
			local spanZ = CityLogic.BLOCKS_H * CityLogic.SLABS_PER_SIDE * CityLogic.SLAB_STUDS
				+ (CityLogic.BLOCKS_H - 1) * CityLogic.ROAD_STUDS
			assert(geometry.spanX == spanX, `spanX is {geometry.spanX}, expected {spanX}`)
			assert(geometry.spanZ == spanZ, `spanZ is {geometry.spanZ}, expected {spanZ}`)
			assert(
				geometry.centerX == spanX / 2 and geometry.centerZ == spanZ / 2,
				"the city centre drifted from the span"
			)
			assert(
				geometry.roadStuds == CityLogic.ROAD_STUDS and geometry.roadHalf == 8,
				"road width drifted from CityLogic"
			)
		end
	)

	t:test("32 sidewalk ledges: one curb per road strip per side, 2 studs wide at y 0.6", function()
		assert(#sidewalks == 32, `{#sidewalks} sidewalk parts, expected 32`)
		assert(LifePlan.COUNTS.sidewalks == 32, `COUNTS.sidewalks is {LifePlan.COUNTS.sidewalks}`)

		local seen: { [string]: boolean } = {}
		local horizontal = 0
		local vertical = 0
		for _, part in sidewalks do
			assert(part.y == 0.6, `"{part.name}" sits at y {part.y}, expected 0.6`)
			assert(hasTag(part, "Sidewalk"), `"{part.name}" is not tagged Sidewalk`)
			assert(
				part.material == "Concrete",
				`"{part.name}" is {part.material}, expected Concrete`
			)
			assert(
				isRgb(part.color, 200, 191, 175),
				`"{part.name}" is ({part.color.r}, {part.color.g}, {part.color.b}), expected #C8BFAF`
			)
			assert(not seen[part.name], `"{part.name}" is duplicated`)
			seen[part.name] = true

			if string.sub(part.name, 1, 9) == "SidewalkH" then
				horizontal += 1
				assert(
					part.sx == 576 and part.sz == 2,
					`"{part.name}" is {part.sx}x{part.sz}, expected 576x2`
				)
			else
				vertical += 1
				assert(
					string.sub(part.name, 1, 9) == "SidewalkV",
					`"{part.name}" is neither a horizontal nor a vertical sidewalk`
				)
				assert(
					part.sx == 2 and part.sz == 432,
					`"{part.name}" is {part.sx}x{part.sz}, expected 2x432`
				)
			end
		end
		assert(horizontal == 14, `{horizontal} horizontal ledges, expected 14 (7 strips x 2)`)
		assert(vertical == 18, `{vertical} vertical ledges, expected 18 (9 strips x 2)`)
	end)

	t:test("every curb sits 9 studs off its road centre, one per side", function()
		local offsets: { [string]: { number } } = {}
		local strips = 0

		for _, part in sidewalks do
			local isHorizontal = string.sub(part.name, 1, 9) == "SidewalkH"
			-- "SidewalkH_3_side1" -> strip 3, side 1.
			local strip, side = string.match(part.name, "^Sidewalk%a_(%d+)_side(%d)$")
			assert(strip ~= nil and side ~= nil, `"{part.name}" does not name its strip and side`)
			local index = tonumber(strip) :: number

			local key = `{isHorizontal}:{index}`
			local list = offsets[key]
			if list == nil then
				list = {}
				offsets[key] = list
				strips += 1
			end

			if isHorizontal then
				local roadZ = index * blockPitch - 8
				table.insert(list, part.z - roadZ)
				assert(part.x == 280, `"{part.name}" is not centred on the city, x is {part.x}`)
			else
				local roadX = index * blockPitch - 8
				table.insert(list, part.x - roadX)
				assert(part.z == 208, `"{part.name}" is not centred on the city, z is {part.z}`)
			end
		end

		assert(strips == 16, `{strips} road strips have sidewalks, expected 16`)
		for _, list in offsets do
			assert(#list == 2, `a strip has {#list} ledges, expected 2`)
			table.sort(list)
			assert(
				near(list[1], -9) and near(list[2], 9),
				`strip offsets are {list[1]} / {list[2]}, expected -9 / +9`
			)
		end
	end)

	t:test("16 walking loops, one per road strip, hugging both curbs", function()
		assert(#pedRoutes == 16, `{#pedRoutes} pedestrian routes, expected 16`)
		assert(LifePlan.COUNTS.pedRoutes == 16, `COUNTS.pedRoutes is {LifePlan.COUNTS.pedRoutes}`)

		for index, route in pedRoutes do
			assert(#route.points >= 2, `"{route.name}" has {#route.points} points, expected >= 2`)
			assert(route.tag == LifePlan.ROUTE_KINDS.ped, `"{route.name}" is tagged {route.tag}`)
			assert(route.tag == "Sidewalk", `"{route.name}" is tagged {route.tag}`)
			assert(route.length > 0, `"{route.name}" has no length`)

			-- 7 east-west loops first (index 1..7), then the 9 north-south ones.
			local isHorizontal = index <= 7
			local stripIndex = if isHorizontal then index - 1 else index - 8
			local centre = stripIndex * blockPitch - 8
			local curbs: { [number]: boolean } = {}

			for _, point in route.points do
				local across = if isHorizontal then point.z else point.x
				local offset = across - centre
				assert(
					near(offset, -9) or near(offset, 9),
					`"{route.name}" walks {offset} studs off its road, expected +/-9`
				)
				curbs[math.floor(offset + 0.5)] = true

				if isHorizontal then
					assert(
						near(point.x, -8) or near(point.x, 568),
						`"{route.name}" point x {point.x} is outside the strip ends`
					)
				else
					assert(
						near(point.z, -8) or near(point.z, 424),
						`"{route.name}" point z {point.z} is outside the strip ends`
					)
				end
			end

			assert(
				curbs[-9] == true and curbs[9] == true,
				`"{route.name}" does not walk both curbs of its strip`
			)
			if isHorizontal then
				-- 2 * 576 down the strip plus 2 * 18 across the ends.
				assert(near(route.length, 1188), `"{route.name}" length is {route.length}, 1188`)
			else
				-- 2 * 432 down the strip plus 2 * 18 across the ends.
				assert(near(route.length, 900), `"{route.name}" length is {route.length}, 900`)
			end
		end
	end)

	t:test("16 car routes on the road centrelines, ping-ponging 576 / 432 studs", function()
		assert(#carRoutes == 16, `{#carRoutes} car routes, expected 16`)
		assert(LifePlan.COUNTS.carRoutes == 16, `COUNTS.carRoutes is {LifePlan.COUNTS.carRoutes}`)

		for index, route in carRoutes do
			assert(#route.points == 2, `"{route.name}" has {#route.points} points, expected 2`)
			assert(route.tag == "Road", `"{route.name}" is tagged {route.tag}, expected Road`)
			assert(route.tag == LifePlan.ROUTE_KINDS.car, `"{route.name}" tag drifted`)
			if index <= 7 then
				local roadZ = (index - 1) * blockPitch - 8
				for _, point in route.points do
					assert(
						near(point.z, roadZ),
						`"{route.name}" is off centre z {point.z} vs {roadZ}`
					)
				end
				-- Out and back: 2 * 576.
				assert(near(route.length, 1152), `"{route.name}" length is {route.length}, 1152`)
			else
				local roadX = (index - 8) * blockPitch - 8
				for _, point in route.points do
					assert(
						near(point.x, roadX),
						`"{route.name}" is off centre x {point.x} vs {roadX}`
					)
				end
				assert(near(route.length, 864), `"{route.name}" length is {route.length}, 864`)
			end
		end
	end)

	t:test("vehicles: 24 cars + 4 buses, buses on routes 2, 7, 11 and 14", function()
		assert(#vehicleSpots == 28, `{#vehicleSpots} vehicle spots, expected 28`)
		assert(LifePlan.COUNTS.cars == 24 and LifePlan.COUNTS.buses == 4, "COUNTS drifted")

		local cars = 0
		local buses = 0
		local busRoutes: { number } = {}
		for _, spot in vehicleSpots do
			assert(
				spot.routeIndex >= 1 and spot.routeIndex <= #carRoutes,
				`spot route {spot.routeIndex} is outside the 16 car routes`
			)
			if spot.kind == "bus" then
				buses += 1
				table.insert(busRoutes, spot.routeIndex)
				assert(spot.laneOffset == 3, `bus lanes are +3, got {spot.laneOffset}`)
				assert(spot.speedStudsPerSec == 9, `buses cruise at 9, got {spot.speedStudsPerSec}`)
			else
				cars += 1
				assert(spot.kind == "car", `unknown vehicle kind "{spot.kind}"`)
				assert(
					spot.laneOffset == 3 or spot.laneOffset == -3,
					`car lane offset is {spot.laneOffset}, expected +/-3`
				)
				assert(
					spot.speedStudsPerSec == 14,
					`cars cruise at 14, got {spot.speedStudsPerSec}`
				)
			end
			assert(spot.startT >= 0 and spot.startT < 1, `startT {spot.startT} is outside [0, 1)`)
		end

		assert(cars == 24, `{cars} cars, expected 24`)
		assert(buses == 4, `{buses} buses, expected 4`)
		table.sort(busRoutes)
		local expected: { number } = { 2, 7, 11, 14 }
		assert(#busRoutes == #expected, `{#busRoutes} bus routes, expected 4`)
		for index = 1, #expected do
			assert(
				busRoutes[index] == expected[index],
				`bus route {index} is {busRoutes[index]}, expected {expected[index]}`
			)
		end

		-- Every route's vehicles start at a different point along it (no stacked traffic).
		for routeIndex, group in groupByRoute(vehicleSpots) do
			local seen: { [string]: boolean } = {}
			for _, spot in group do
				local key = tostring(math.floor(spot.startT * 1000 + 0.5))
				assert(not seen[key], `route {routeIndex} stacks two vehicles at T {spot.startT}`)
				seen[key] = true
			end
		end
	end)

	t:test("120 citizens spread 7-8 per loop, walking 2.5-4 studs/sec", function()
		assert(#npcSpots == 120, `{#npcSpots} citizen spawns, expected 120`)
		assert(
			LifePlan.COUNTS.pedestrians == 120,
			`COUNTS.pedestrians is {LifePlan.COUNTS.pedestrians}`
		)

		local groups = groupByRoute(npcSpots)
		local routes = 0
		for _, group in groups do
			routes += 1
			assert(#group == 7 or #group == 8, `a route carries {#group} citizens, expected 7-8`)
			for _, spot in group do
				assert(
					spot.speedStudsPerSec >= 2.5 and spot.speedStudsPerSec <= 4,
					`walk speed {spot.speedStudsPerSec} is outside [2.5, 4]`
				)
				assert(
					spot.startT >= 0 and spot.startT < 1,
					`startT {spot.startT} is outside [0, 1)`
				)
			end
		end
		assert(routes == 16, `{routes} routes carry citizens, expected 16`)

		-- tintSeed is the 1-based spawn index: it drives the shirt colour engine-side.
		for index, spot in npcSpots do
			assert(spot.tintSeed == index, `spawn {index} has tintSeed {spot.tintSeed}`)
		end
	end)

	t:test("the plan is deterministic: same seed, identical spawns", function()
		local vehiclesAgain: { VehicleSpot } = LifePlan.vehicleSpawns()
		assert(#vehiclesAgain == #vehicleSpots, "vehicle spawn count differs between calls")
		for index = 1, #vehicleSpots do
			local a = vehicleSpots[index]
			local b = vehiclesAgain[index]
			assert(
				a.routeIndex == b.routeIndex
					and a.kind == b.kind
					and a.laneOffset == b.laneOffset
					and a.startT == b.startT
					and a.speedStudsPerSec == b.speedStudsPerSec,
				`vehicle spot {index} differs between calls`
			)
		end

		local npcsAgain: { NpcSpot } = LifePlan.npcSpawns(LifePlan.pedRoutes(), LifePlan.SEED)
		local npcsDefault: { NpcSpot } = LifePlan.npcSpawns(LifePlan.pedRoutes())
		assert(#npcsAgain == #npcSpots, "citizen spawn count differs between calls")
		for index = 1, #npcSpots do
			local a = npcSpots[index]
			local b = npcsAgain[index]
			local c = npcsDefault[index]
			assert(
				a.routeIndex == b.routeIndex
					and a.startT == b.startT
					and a.speedStudsPerSec == b.speedStudsPerSec
					and a.tintSeed == b.tintSeed,
				`citizen spawn {index} differs between calls`
			)
			assert(
				c.speedStudsPerSec == a.speedStudsPerSec,
				`citizen spawn {index} ignores the default seed`
			)
		end

		local otherSeed: { NpcSpot } = LifePlan.npcSpawns(LifePlan.pedRoutes(), LifePlan.SEED + 1)
		local differs = false
		for index = 1, #npcSpots do
			if otherSeed[index].speedStudsPerSec ~= npcSpots[index].speedStudsPerSec then
				differs = true
				break
			end
		end
		assert(differs, "a different seed produced the same citizen speeds")
	end)

	t:test(
		"mulberry32 is the JS reference algorithm: seed 1 starts at 0.62707394058816135",
		function()
			local rng = LifePlan.mulberry32(1)
			local first: number = rng()
			local second: number = rng()
			assert(
				first == 0.62707394058816135,
				`first draw is {first}, expected 0.62707394058816135`
			)
			assert(
				second == 0.0027357211802154779,
				`second draw is {second}, expected 0.0027357211802154779`
			)

			local repeated = LifePlan.mulberry32(1)
			assert(repeated() == first, "the same seed did not reproduce the same stream")
			assert(first >= 0 and first < 1, `first draw {first} is outside [0, 1)`)

			local spread = LifePlan.mulberry32(7)
			for _ = 1, 64 do
				local value: number = spread()
				assert(value >= 0 and value < 1, `draw {value} is outside [0, 1)`)
			end
		end
	)

	t:test("pointAt wraps the loop and headingAt follows the first segment", function()
		local route = carRoutes[1]
		local startX, startZ = LifePlan.pointAt(route, 0)
		assert(
			near(startX, -8) and near(startZ, -8),
			`t=0 is ({startX}, {startZ}), expected (-8, -8)`
		)

		local wrapX, wrapZ = LifePlan.pointAt(route, 1)
		assert(near(wrapX, startX) and near(wrapZ, startZ), "t=1 does not wrap to the start")

		local midX, midZ = LifePlan.pointAt(route, 0.25)
		assert(
			near(midX, 280) and near(midZ, -8),
			`a quarter round trip is ({midX}, {midZ}), expected (280, -8)`
		)

		local backX, backZ = LifePlan.pointAt(route, 0.75)
		assert(
			near(backX, 280) and near(backZ, -8),
			`the return leg at ({backX}, {backZ}) is off the centreline`
		)

		local dx, dz = LifePlan.headingAt(route, 0)
		assert(near(dx, 1) and near(dz, 0), `heading at t=0 is ({dx}, {dz}), expected (1, 0)`)

		local backDx, backDz = LifePlan.headingAt(route, 0.6)
		assert(
			near(backDx, -1) and near(backDz, 0),
			`the return heading is ({backDx}, {backDz}), expected (-1, 0)`
		)

		local loopRoute = pedRoutes[1]
		local loopX, loopZ = LifePlan.pointAt(loopRoute, 0)
		assert(
			near(loopX, -8) and near(loopZ, -17),
			`the first loop starts at ({loopX}, {loopZ}), expected (-8, -17)`
		)

		-- Negative T is the same as one loop back.
		local negX, negZ = LifePlan.pointAt(loopRoute, -0.5)
		local posX, posZ = LifePlan.pointAt(loopRoute, 0.5)
		assert(near(negX, posX) and near(negZ, posZ), "negative T does not wrap forward")
	end)
end
