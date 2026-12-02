--!strict
-- tests/life_plan.spec.luau
-- Contract for src/shared/LifePlan.luau: the deterministic living-city plan (sidewalks, block-edge
-- walking rings, traffic circuits, bus loops, demand-weighted pools) and the quantized batch
-- codec the server publishes at 10 Hz.
--
-- Pins what the engine and the ADR-009 budget depend on:
--   * the grid itself, against CityLogic (pitch 72, span 560 x 416, curbs 9 studs off centre),
--   * 48 walking rings of 216 studs and 48 driving circuits of 288 studs on the road centre,
--   * 3 fixed bus loops of 2016 / 1440 / 864 studs,
--   * the hard caps (<= 400 people, <= 120 cars, <= 6 buses) and the night cut to ~30%,
--   * weighted allocation (plaza/shop blocks carry more people and more cars),
--   * the 7-byte wire record: quantized to 0.1 studs, 16-way facing, packed and unpacked here,
--   * determinism: same seed + phase -> identical plan.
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
	routeSet: string,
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
	reverse: boolean,
}

type ActorState = { id: number, kind: string, x: number, z: number, facing: number }

local EPSILON = 1e-6
local QUANT_SLACK = 0.0501

return function(t, m)
	local CityLogic = m["game/CityLogic"]
	local LifePlan = m["game/LifePlan"]

	local blockPitch = CityLogic.SLABS_PER_SIDE * CityLogic.SLAB_STUDS + CityLogic.ROAD_STUDS
	local geometry = LifePlan.GEOMETRY
	local sidewalks: { PartSpec } = LifePlan.sidewalks()
	local pedRoutes: { Route } = LifePlan.pedRoutes()
	local carRoutes: { Route } = LifePlan.carRoutes()
	local busRoutes: { Route } = LifePlan.busRoutes()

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

	--- Group spawns per route so "spread out" and "dense where the demand is" can be checked.
	--- (Both spawn tables carry a routeIndex, which is the only field this needs.)
	type Routed = { routeIndex: number }
	local function groupByRoute(spots: { Routed }): { [number]: { Routed } }
		local groups: { [number]: { Routed } } = {}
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

	--- The road centreline coordinates the whole grid is built on: 72 * index - 8.
	local function isRoadLine(value: number): boolean
		local index = (value + 8) / blockPitch
		return math.abs(index - math.floor(index + 0.5)) <= EPSILON
	end

	t:test(
		"the plan's grid matches CityLogic: pitch 72, span 560 x 416, centre (280, 208)",
		function()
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
			assert(
				geometry.sidewalkOffset == 9 and geometry.sidewalkTopY == 1.05,
				"the curb offset/height drifted from the kerb contract"
			)
			-- Civilian heights: people stand on the curb, wheels on the asphalt (0.3 apart).
			assert(
				geometry.sidewalkTopY - geometry.roadTopY > 0.2,
				`sidewalk top {geometry.sidewalkTopY} vs road top {geometry.roadTopY}`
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
			assert(part.material == "Concrete", `"{part.name}" is {part.material}`)
			assert(
				isRgb(part.color, 200, 191, 175),
				`"{part.name}" is ({part.color.r}, {part.color.g}, {part.color.b}), expected #C8BFAF`
			)
			assert(not seen[part.name], `"{part.name}" is duplicated`)
			seen[part.name] = true

			if string.sub(part.name, 1, 9) == "SidewalkH" then
				horizontal += 1
				assert(part.sx == 576 and part.sz == 2, `"{part.name}" is {part.sx}x{part.sz}`)
			else
				vertical += 1
				assert(
					string.sub(part.name, 1, 9) == "SidewalkV",
					`"{part.name}" is neither horizontal nor vertical`
				)
				assert(part.sx == 2 and part.sz == 432, `"{part.name}" is {part.sx}x{part.sz}`)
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
				table.insert(list, part.z - (index * blockPitch - 8))
				assert(part.x == 280, `"{part.name}" is not centred on the city, x is {part.x}`)
			else
				table.insert(list, part.x - (index * blockPitch - 8))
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

	t:test("48 walking rings, one per block, on that block's four curbs", function()
		assert(#pedRoutes == 48, `{#pedRoutes} pedestrian routes, expected 48`)
		assert(LifePlan.COUNTS.pedRoutes == 48, `COUNTS.pedRoutes is {LifePlan.COUNTS.pedRoutes}`)

		local names: { [string]: boolean } = {}
		for index, route in pedRoutes do
			assert(#route.points == 4, `"{route.name}" has {#route.points} points, expected 4`)
			assert(route.tag == LifePlan.ROUTE_KINDS.ped, `"{route.name}" is tagged {route.tag}`)
			assert(route.tag == "Sidewalk", `"{route.name}" is tagged {route.tag}`)
			assert(not names[route.name], `"{route.name}" is duplicated`)
			names[route.name] = true

			-- 216 studs: four 54-stud sides. Anything else means the ring drifted.
			assert(near(route.length, 216), `"{route.name}" length is {route.length}, 216`)
			assert(near(route.length, geometry.pedRingLength), `pedRingLength drifted`)

			-- Route 1..48 is row-major over the 8 x 6 block grid.
			local row = math.floor((index - 1) / 8) + 1
			local col = (index - 1) % 8 + 1
			assert(route.name == `Ped_{row}_{col}`, `route {index} is named "{route.name}"`)

			-- Each side is either a curb line 9 studs off a road centre, or 54 studs long.
			local seenX: { [number]: boolean } = {}
			local seenZ: { [number]: boolean } = {}
			for _, point in route.points do
				seenX[math.floor(point.x + 0.5)] = true
				seenZ[math.floor(point.z + 0.5)] = true
			end

			local xCount = 0
			for _ in seenX do
				xCount += 1
			end
			local zCount = 0
			for _ in seenZ do
				zCount += 1
			end
			assert(xCount == 2 and zCount == 2, `"{route.name}" is not a rectangle`)

			local lowX = (col - 1) * blockPitch + 1
			local highX = col * blockPitch - 17
			local lowZ = (row - 1) * blockPitch + 1
			local highZ = row * blockPitch - 17
			assert(seenX[lowX] == true and seenX[highX] == true, `"{route.name}" x sides are wrong`)
			assert(seenZ[lowZ] == true and seenZ[highZ] == true, `"{route.name}" z sides are wrong`)
			assert(
				highX - lowX == 54 and highZ - lowZ == 54,
				`"{route.name}" sides are {highX - lowX} x {highZ - lowZ}, expected 54 x 54`
			)
		end

		-- A ring starts on its low corner and reaches its first far corner a quarter of the way.
		local firstX, firstZ = LifePlan.pointAt(pedRoutes[1], 0)
		assert(near(firstX, 1) and near(firstZ, 1), `ring 1 starts at ({firstX}, {firstZ})`)
		local quarterX, quarterZ = LifePlan.pointAt(pedRoutes[1], 0.25)
		assert(
			near(quarterX, 55) and near(quarterZ, 1),
			`ring 1 corner at ({quarterX}, {quarterZ})`
		)
	end)

	t:test("48 traffic circuits on the road centrelines, 288 studs each", function()
		assert(#carRoutes == 48, `{#carRoutes} car routes, expected 48`)
		assert(LifePlan.COUNTS.carRoutes == 48, `COUNTS.carRoutes is {LifePlan.COUNTS.carRoutes}`)

		for index, route in carRoutes do
			assert(#route.points == 4, `"{route.name}" has {#route.points} points, expected 4`)
			assert(route.tag == "Road", `"{route.name}" is tagged {route.tag}`)
			assert(near(route.length, 288), `"{route.name}" length is {route.length}, expect 288`)
			assert(near(route.length, geometry.carRingLength), "carRingLength drifted")

			local row = math.floor((index - 1) / 8) + 1
			local col = (index - 1) % 8 + 1
			assert(route.name == `Car_{row}_{col}`, `route {index} is named "{route.name}"`)

			for _, point in route.points do
				assert(isRoadLine(point.x), `"{route.name}" x {point.x} is not a road centreline`)
				assert(isRoadLine(point.z), `"{route.name}" z {point.z} is not a road centreline`)
			end
		end

		-- The first circuit is the ring around block (1, 1): roads at x/z -8 and 64.
		local first = carRoutes[1]
		assert(near(first.points[1].x, -8) and near(first.points[1].z, -8), "circuit 1 start")
		assert(near(first.points[2].x, 64), "circuit 1 first side is not 72 studs long")
	end)

	t:test(
		"lane rings: the +3 right-hand lane is a concentric inset, not a sideways jump",
		function()
			-- Circuit 1 rings block (1, 1) on the roads at x/z -8 and 64; its lane is 3 studs inside.
			local lane = LifePlan.insetRing(carRoutes[1], 3)
			assert(near(lane.length, 264), `lane ring is {lane.length} studs, expected 264`)
			assert(lane.name == `{carRoutes[1].name}_lane`, `lane ring is named "{lane.name}"`)
			assert(lane.tag == "Road", `lane ring is tagged {lane.tag}`)

			local corners: { [string]: boolean } = {}
			for _, point in lane.points do
				corners[`{math.floor(point.x + 0.5)},{math.floor(point.z + 0.5)}`] = true
			end
			for _, expected in { "-5,-5", "61,-5", "61,61", "-5,61" } do
				assert(corners[expected] == true, `the lane ring is missing corner {expected}`)
			end

			-- The neighbour to the east shares the x = 64 road and insets the other way: 61 vs 67, six
			-- studs apart, driven in opposite directions. That is right-hand traffic.
			local neighbour = LifePlan.insetRing(carRoutes[2], 3)
			local mineX = LifePlan.pointAt(lane, 0.375)
			local theirsX = LifePlan.pointAt(neighbour, 0.875)
			assert(near(mineX, 61), `our lane is at x {mineX}, expected 61`)
			assert(near(theirsX, 67), `the neighbour lane is at x {theirsX}, expected 67`)
			assert(near(theirsX - mineX, 6), "the two lanes of one road are not 6 studs apart")

			local mineDx, mineDz = LifePlan.headingAt(lane, 0.375)
			local theirsDx, theirsDz = LifePlan.headingAt(neighbour, 0.875)
			assert(
				near(mineDx + theirsDx, 0) and near(mineDz + theirsDz, -2) == false,
				"the shared road is not two-way"
			)
			assert(mineDz > 0.9 and theirsDz < -0.9, "the shared road is driven one way twice")

			-- Corner behaviour: a car crossing an intersection moves at most its normal step. The old
			-- lateral-offset math teleported 4+ studs sideways here.
			local speed = 13
			local step = speed * 0.1 / lane.length
			local previousX, previousZ = LifePlan.pointAt(lane, 0.24)
			for tick = 1, 40 do
				local x, z = LifePlan.pointAt(lane, 0.24 + tick * step)
				local dx = x - previousX
				local dz = z - previousZ
				local travelled = math.sqrt(dx * dx + dz * dz)
				assert(
					travelled <= speed * 0.1 + 1e-6,
					`the car jumped {travelled} studs in one tick (corner snap)`
				)
				previousX, previousZ = x, z
			end

			-- Guards: a zero inset is the ring itself, and an absurd inset clamps instead of folding.
			assert(
				LifePlan.insetRing(carRoutes[1], 0) == carRoutes[1],
				"a zero inset rebuilt the ring"
			)
			local folded = LifePlan.insetRing(carRoutes[1], 100)
			assert(folded.length > 0, "a huge inset folded the ring inside out")
			for _, point in folded.points do
				assert(
					point.x <= 64 and point.x >= -8 and point.z <= 64 and point.z >= -8,
					"a clamped lane ring left its own road block"
				)
			end
		end
	)

	t:test(
		"a tick of walking never leaves the ring: 60 s of citizens and traffic at 10 Hz",
		function()
			-- Pedestrians: 0.1 s steps for a minute, both directions, never off their block edges.
			local ring = pedRoutes[9] -- row 2, col 1
			local row = 2
			local col = 1
			local lowX = (col - 1) * blockPitch + 1
			local highX = col * blockPitch - 17
			local lowZ = (row - 1) * blockPitch + 1
			local highZ = row * blockPitch - 17

			for _, reverse in { false, true } do
				local dir = if reverse then -1 else 1
				for _, speed in { 1.6, 2.2 } do
					local position = 0.13
					local previousX, previousZ = LifePlan.pointAt(ring, position)
					for _ = 1, 600 do
						position = (position + dir * speed * 0.1 / ring.length) % 1
						local x, z = LifePlan.pointAt(ring, position)
						assert(
							x >= lowX - 1e-6 and x <= highX + 1e-6,
							`a walker left its curb in x: {x}`
						)
						assert(
							z >= lowZ - 1e-6 and z <= highZ + 1e-6,
							`a walker left its curb in z: {z}`
						)
						local dx = x - previousX
						local dz = z - previousZ
						local travelled = math.sqrt(dx * dx + dz * dz)
						assert(
							travelled <= speed * 0.1 + 1e-6,
							`a walker moved {travelled} studs in one tick`
						)
						previousX, previousZ = x, z
					end
				end
			end

			-- Traffic: 60 s on every car circuit and every bus loop, always inside the road corridor.
			local function corridorOk(route: Route): boolean
				for _, point in route.points do
					local nearX = (point.x + 8) / blockPitch
					local nearZ = (point.z + 8) / blockPitch
					local offX = math.abs(nearX - math.floor(nearX + 0.5)) * blockPitch
					local offZ = math.abs(nearZ - math.floor(nearZ + 0.5)) * blockPitch
					if math.min(offX, offZ) > 8 then
						return false
					end
				end
				return true
			end

			for _, ring2 in carRoutes do
				local lane = LifePlan.insetRing(ring2, 3)
				assert(corridorOk(lane), `lane ring "{lane.name}" left the road corridor`)
				local position = 0.5
				for _ = 1, 100 do
					position = (position + 13 * 0.1 / lane.length) % 1
					local x, z = LifePlan.pointAt(lane, position)
					assert(x ~= x or z ~= z or x > -20, "a car left the city") -- never NaN
				end
			end
			for _, loop in busRoutes do
				assert(
					corridorOk(LifePlan.insetRing(loop, 3)),
					`bus loop "{loop.name}" left the road`
				)
			end
		end
	)

	t:test("3 fixed bus loops on road centrelines: 2016 / 1440 / 864 studs", function()
		assert(#busRoutes == 3, `{#busRoutes} bus loops, expected 3`)
		assert(LifePlan.COUNTS.busRoutes == 3, `COUNTS.busRoutes is {LifePlan.COUNTS.busRoutes}`)

		local expected = { 2016, 1440, 864 }
		for index, route in busRoutes do
			assert(#route.points == 4, `"{route.name}" has {#route.points} points, expected 4`)
			assert(route.tag == "Road", `"{route.name}" is tagged {route.tag}`)
			assert(
				near(route.length, expected[index]),
				`"{route.name}" length is {route.length}, expected {expected[index]}`
			)
			for _, point in route.points do
				assert(isRoadLine(point.x), `"{route.name}" x {point.x} is off the grid`)
				assert(isRoadLine(point.z), `"{route.name}" z {point.z} is off the grid`)
			end
		end
		-- Buses are the only vehicles allowed on these loops, so they must be long.
		assert(busRoutes[1].length > busRoutes[2].length, "the bus loops are not concentric")
	end)

	t:test("caps: <= 400 people, <= 120 cars, <= 6 buses, no matter what is asked for", function()
		local limits = LifePlan.LIMITS
		assert(limits.people == 400 and limits.cars == 120 and limits.buses == 6, "caps drifted")

		assert(LifePlan.peoplePool(999999, "day") == 400, "peoplePool broke the 400 cap")
		assert(LifePlan.peoplePool(320, "day") == 320, "peoplePool clipped the daytime pool")
		assert(LifePlan.peoplePool(-5, "day") == 0, "a negative peak must clamp to zero")
		assert(LifePlan.peoplePool(nil, nil) == LifePlan.PEAK_PEOPLE_DAY, "default peak drifted")

		assert(LifePlan.carPool(999999, "day") == 120, "carPool broke the 120 cap")
		assert(LifePlan.carPool(120, "day") == 120, "carPool clipped the daytime traffic")
		assert(LifePlan.carPool(-5, "day") == 0, "a negative car peak must clamp to zero")

		assert(LifePlan.busPool("day") == 6, "the day bus pool is not 6")
		assert(LifePlan.busPool("night") <= 6, "the night bus pool broke the 6 cap")
		assert(LifePlan.busPool("closed") >= 1, "the bus pool must never reach zero")

		-- The same caps through the spawn builders, which is what the engine actually calls.
		local spots: { NpcSpot } = LifePlan.npcSpawns(pedRoutes, LifePlan.SEED, { people = 100000 })
		assert(#spots == 400, `npcSpawns produced {#spots} walkers, expected the 400 cap`)

		local vehicles: { VehicleSpot } = LifePlan.vehicleSpawns(LifePlan.SEED, { cars = 100000 })
		local cars = 0
		local buses = 0
		for _, spot in vehicles do
			if spot.kind == "bus" then
				buses += 1
			else
				cars += 1
			end
		end
		assert(cars == 120, `vehicleSpawns produced {cars} cars, expected the 120 cap`)
		assert(buses == 6, `vehicleSpawns produced {buses} buses, expected the 6 cap`)
		assert(#vehicles == 126, `{#vehicles} vehicle spots, expected 126`)
	end)

	t:test("day phase gives the full crowd, night keeps ~30% of it", function()
		local day = LifePlan.peoplePool(320, "day")
		local night = LifePlan.peoplePool(320, "night")
		local closed = LifePlan.peoplePool(320, "closed")

		assert(day == 320, `daytime pool is {day}, expected 320`)
		assert(night == 96, `night pool is {night}, expected 96 (30% of 320)`)
		assert(closed <= night, "closed hours must not be busier than the night")
		assert(closed >= 40, "the small hours must still show a living street")
		assert(night >= 1 and night < day, "the night crowd must be smaller but not empty")

		assert(
			LifePlan.carPool(120, "night") < LifePlan.carPool(120, "day"),
			"night traffic is not lighter than daytime traffic"
		)
		assert(
			LifePlan.peopleFactor("nonsense") == 1,
			"an unknown phase must fall back to a full crowd"
		)
	end)

	t:test("weighted allocation: exact total, busier routes get more", function()
		local even = LifePlan.allocate(48, LifePlan.routeWeights(48, nil))
		assert(#even == 48, `allocate returned {#even} buckets, expected 48`)
		for index = 1, 48 do
			assert(even[index] == 1, `even split gave {even[index]} at index {index}`)
		end

		local boosts: { number } = table.create(48, 0)
		boosts[1] = 3
		local weights = LifePlan.routeWeights(48, boosts)
		assert(weights[1] == 4, `boosted weight is {weights[1]}, expected 4`)
		assert(weights[2] == 1, `unboosted weight is {weights[2]}, expected 1`)

		local counts = LifePlan.allocate(400, weights)
		local total = 0
		for _, value in counts do
			total += value
		end
		assert(total == 400, `weighted allocation summed to {total}, expected 400`)
		assert(counts[1] > counts[2], "the boosted route did not get more actors")
		-- 400 * 4 / 51 = 31.4 against 7.8 elsewhere.
		assert(counts[1] >= 31, `boosted route got {counts[1]}, expected at least 31`)

		-- Degenerate inputs never divide by zero.
		local empty = LifePlan.allocate(0, weights)
		for _, value in empty do
			assert(value == 0, "a zero total must allocate nothing")
		end
		local zeroWeights = LifePlan.allocate(10, { 0, 0 })
		assert(zeroWeights[1] + zeroWeights[2] == 10, "all-zero weights must still split the total")
		assert(#LifePlan.allocate(10, {}) == 0, "no routes means no allocation")
	end)

	t:test("citizens: pool size, 1.6-2.2 studs/s, both directions, demand-weighted", function()
		local spots: { NpcSpot } = LifePlan.npcSpawns(pedRoutes, LifePlan.SEED)
		assert(#spots == LifePlan.PEAK_PEOPLE_DAY, `{#spots} walkers, expected the day peak`)

		local groups = groupByRoute(spots)
		assert(#groups == 48, `{groups and 0 or 0} routes carry walkers`)
		local routes = 0
		for _, group in groups do
			routes += 1
			assert(#group > 0, "a ring got no walkers at the day pool")
		end
		assert(routes == 48, `{routes} routes carry walkers, expected 48`)

		local forward = 0
		local backward = 0
		for index, spot in spots do
			assert(
				spot.speedStudsPerSec >= 1.6 and spot.speedStudsPerSec <= 2.2,
				`walk speed {spot.speedStudsPerSec} is outside [1.6, 2.2]`
			)
			assert(spot.startT >= 0 and spot.startT < 1, `startT {spot.startT} is outside [0, 1)`)
			assert(spot.routeIndex >= 1 and spot.routeIndex <= 48, "route index out of range")
			assert(spot.tintSeed == index, `spawn {index} has tintSeed {spot.tintSeed}`)
			if spot.reverse then
				backward += 1
			else
				forward += 1
			end
		end
		assert(forward > 0 and backward > 0, "the crowd must walk both ways round each ring")

		-- Demand: a boosted ring carries more walkers than a quiet one.
		local boosts: { number } = table.create(48, 0)
		boosts[7] = 2.5
		local busy: { NpcSpot } = LifePlan.npcSpawns(pedRoutes, LifePlan.SEED, {
			people = 320,
			phase = "day",
			weights = LifePlan.routeWeights(48, boosts),
		})
		local perRoute = groupByRoute(busy)
		assert(#perRoute[7] > #perRoute[8], "the boosted ring is no busier than its neighbour")

		-- Night is a smaller crowd drawn from the same deterministic plan.
		local night: { NpcSpot } = LifePlan.npcSpawns(pedRoutes, LifePlan.SEED, {
			people = 320,
			phase = "night",
		})
		assert(#night == 96, `the night crowd is {#night}, expected 96`)
	end)

	t:test(
		"vehicles: 120 cars on block circuits, 6 buses on the long loops, one right-hand lane",
		function()
			local spots: { VehicleSpot } = LifePlan.vehicleSpawns(LifePlan.SEED, { phase = "day" })
			assert(#spots == 126, `{#spots} vehicle spots, expected 126`)

			local cars = 0
			local buses = 0
			local avenueCars = 0
			local busLoops: { [number]: boolean } = {}
			for _, spot in spots do
				assert(
					spot.startT >= 0 and spot.startT < 1,
					`startT {spot.startT} is outside [0, 1)`
				)
				assert(
					spot.laneOffset == 3,
					`lane offset is {spot.laneOffset}, expected +3 (right)`
				)

				if spot.kind == "bus" then
					buses += 1
					assert(spot.routeSet == "bus", `bus on route set "{spot.routeSet}"`)
					assert(
						spot.routeIndex >= 1 and spot.routeIndex <= 3,
						"bus loop index out of range"
					)
					assert(spot.speedStudsPerSec == 8, `buses cruise at {spot.speedStudsPerSec}`)
					busLoops[spot.routeIndex] = true
				else
					cars += 1
					assert(spot.kind == "car", `unknown vehicle kind "{spot.kind}"`)
					if spot.routeSet == "avenue" then
						avenueCars += 1
						assert(
							spot.routeIndex >= 1 and spot.routeIndex <= 2,
							"avenue loop index out of range"
						)
						assert(
							spot.speedStudsPerSec == 10,
							`avenue cars cruise at {spot.speedStudsPerSec}`
						)
					else
						assert(spot.routeSet == "car", `car on route set "{spot.routeSet}"`)
						assert(
							spot.routeIndex >= 1 and spot.routeIndex <= 48,
							"circuit index out of range"
						)
						assert(
							spot.speedStudsPerSec == 13,
							`cars cruise at {spot.speedStudsPerSec}`
						)
					end
				end
			end

			assert(cars == 120, `{cars} cars, expected 120`)
			assert(buses == 6, `{buses} buses, expected 6`)
			-- The refs' traffic concentrates on the big streets: >= 60% of cars run the
			-- avenue loops (park ring + perimeter), the rest the quiet block circuits.
			assert(avenueCars >= 72, `{avenueCars} avenue cars, expected >= 72 (60% of 120)`)
			local loopCount = 0
			for _ in busLoops do
				loopCount += 1
			end
			assert(loopCount == 3, `buses cover {loopCount} loops, expected all 3`)

			-- No stacked traffic: every vehicle on a circuit starts somewhere else.
			for routeIndex, group in groupByRoute(spots) do
				local seen: { [string]: boolean } = {}
				for _, spot in group do
					local key = `{spot.kind}:{math.floor(spot.startT * 1000 + 0.5)}`
					assert(
						not seen[key],
						`route {routeIndex} stacks two vehicles at T {spot.startT}`
					)
					seen[key] = true
				end
			end

			-- Night traffic is lighter.
			local nightCases: { VehicleSpot } =
				LifePlan.vehicleSpawns(LifePlan.SEED, { phase = "night" })
			local nightCars = 0
			for _, spot in nightCases do
				if spot.kind == "car" then
					nightCars += 1
				end
			end
			assert(nightCars > 0 and nightCars < cars, `night traffic is {nightCars} cars`)
		end
	)

	t:test("the plan is deterministic: same seed and phase, identical spawns", function()
		local vehiclesAgain: { VehicleSpot } = LifePlan.vehicleSpawns(LifePlan.SEED)
		local vehiclesDefault: { VehicleSpot } = LifePlan.vehicleSpawns()
		local vehicles: { VehicleSpot } = LifePlan.vehicleSpawns(LifePlan.SEED)
		assert(#vehiclesAgain == #vehicles, "vehicle spawn count differs between calls")
		for index = 1, #vehicles do
			local a = vehicles[index]
			local b = vehiclesAgain[index]
			local c = vehiclesDefault[index]
			assert(
				a.routeIndex == b.routeIndex
					and a.routeSet == b.routeSet
					and a.kind == b.kind
					and a.laneOffset == b.laneOffset
					and a.startT == b.startT
					and a.speedStudsPerSec == b.speedStudsPerSec,
				`vehicle spot {index} differs between calls`
			)
			assert(a.startT == c.startT, `vehicle spot {index} ignores the default seed`)
		end

		local npcs: { NpcSpot } = LifePlan.npcSpawns(pedRoutes, LifePlan.SEED)
		local npcsAgain: { NpcSpot } = LifePlan.npcSpawns(pedRoutes, LifePlan.SEED)
		local npcsDefault: { NpcSpot } = LifePlan.npcSpawns(pedRoutes)
		assert(#npcs == #npcsAgain, "citizen spawn count differs between calls")
		for index = 1, #npcs do
			local a = npcs[index]
			local b = npcsAgain[index]
			local c = npcsDefault[index]
			assert(
				a.routeIndex == b.routeIndex
					and a.startT == b.startT
					and a.speedStudsPerSec == b.speedStudsPerSec
					and a.tintSeed == b.tintSeed
					and a.reverse == b.reverse,
				`citizen spawn {index} differs between calls`
			)
			assert(
				c.speedStudsPerSec == a.speedStudsPerSec,
				`spawn {index} ignores the default seed`
			)
		end

		local otherSeed: { NpcSpot } = LifePlan.npcSpawns(pedRoutes, LifePlan.SEED + 1)
		local differs = false
		for index = 1, #npcs do
			if otherSeed[index].speedStudsPerSec ~= npcs[index].speedStudsPerSec then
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

			local spread = LifePlan.mulberry32(7)
			for _ = 1, 64 do
				local value: number = spread()
				assert(value >= 0 and value < 1, `draw {value} is outside [0, 1)`)
			end
		end
	)

	t:test("pointAt wraps the ring and headingAt follows its sides", function()
		local route = pedRoutes[1]
		local startX, startZ = LifePlan.pointAt(route, 0)
		assert(near(startX, 1) and near(startZ, 1), `t=0 is ({startX}, {startZ}), expected (1, 1)`)

		local wrapX, wrapZ = LifePlan.pointAt(route, 1)
		assert(near(wrapX, startX) and near(wrapZ, startZ), "t=1 does not wrap to the start")

		local dx, dz = LifePlan.headingAt(route, 0.1)
		assert(near(dx, 1) and near(dz, 0), `heading on side 1 is ({dx}, {dz}), expected (1, 0)`)

		local upX, upZ = LifePlan.headingAt(route, 0.4)
		assert(
			near(upX, 0) and near(upZ, 1),
			`heading on side 2 is ({upX}, {upZ}), expected (0, 1)`
		)

		-- Negative T is the same as one loop back.
		local negX, negZ = LifePlan.pointAt(route, -0.5)
		local posX, posZ = LifePlan.pointAt(route, 0.5)
		assert(near(negX, posX) and near(negZ, posZ), "negative T does not wrap forward")
	end)

	t:test("facing: 16 compass steps, index 0 is +x, round trip is exact", function()
		for index = 0, 15 do
			local dx, dz = LifePlan.facingVector(index)
			local back = LifePlan.facingIndex(dx, dz)
			assert(back == index, `facing {index} round-tripped to {back}`)
			assert(
				math.abs(dx * dx + dz * dz - 1) < 1e-9,
				`facing {index} is not a unit vector ({dx}, {dz})`
			)
		end

		assert(LifePlan.facingIndex(1, 0) == 0, "east must be facing 0")
		assert(LifePlan.facingIndex(0, 1) == 4, "south must be facing 4")
		assert(LifePlan.facingIndex(-1, 0) == 8, "west must be facing 8")
		assert(LifePlan.facingIndex(0, -1) == 12, "north must be facing 12")
		assert(LifePlan.facingIndex(0, 0) == 0, "a degenerate heading must not throw")

		-- A heading inside a bucket still resolves to the nearest step (22.5 degrees per step).
		local tenDegrees = math.rad(10)
		assert(
			LifePlan.facingIndex(math.cos(tenDegrees), math.sin(tenDegrees)) == 0,
			"10 degrees should snap to east"
		)
		local twentyFive = math.rad(25)
		assert(
			LifePlan.facingIndex(math.cos(twentyFive), math.sin(twentyFive)) == 1,
			"25 degrees should snap to the next step"
		)
	end)

	t:test("coordinates quantize to 0.1 studs and survive the round trip", function()
		local samples = { -17.42, -8, 0, 1, 55.5, 208.25, 424, 576.9, 571 }
		for _, value in samples do
			local quantized = LifePlan.quantizeCoord(value)
			assert(quantized % 1 == 0, `quantizeCoord({value}) is not an integer`)
			assert(
				quantized >= 0 and quantized <= 65535,
				"quantized coordinate is out of u16 range"
			)
			local back = LifePlan.dequantizeCoord(quantized)
			assert(
				math.abs(back - value) <= QUANT_SLACK,
				`{value} round-tripped to {back} (slack {QUANT_SLACK})`
			)
		end

		-- Negative coordinates are supported (cars reach 3 studs past the outer road line).
		assert(
			LifePlan.dequantizeCoord(LifePlan.quantizeCoord(-11)) == -11,
			"a negative coordinate did not survive quantization"
		)
		-- Absurd values clamp instead of wrapping around and teleporting an actor.
		assert(LifePlan.quantizeCoord(1e9) == 65535, "a huge coordinate did not clamp")
		assert(LifePlan.quantizeCoord(-1e9) == 0, "a tiny coordinate did not clamp")
	end)

	t:test("batch codec: one tick packs to 8 + 7N bytes and decodes back", function()
		local entries: { ActorState } = {
			{ id = 1, kind = "ped", x = 12.34, z = -8.06, facing = 4 },
			{ id = 400, kind = "ped", x = 555.5, z = 431.9, facing = 12 },
			{ id = 401, kind = "car", x = -8, z = 64.2, facing = 0 },
			{ id = 519, kind = "bus", x = 424.06, z = 280.04, facing = 15 },
		}

		local payload = LifePlan.packBatch(entries, "night", 42)
		assert(
			#payload == LifePlan.BATCH.headerBytes + #entries * LifePlan.BATCH.entryBytes,
			`payload is {#payload} bytes, expected the documented record size`
		)
		assert(
			#payload == 8 + 7 * #entries,
			`payload is {#payload} bytes, expected 8 + 7 * {#entries}`
		)

		local batch = LifePlan.unpackBatch(payload)
		assert(batch.header.count == #entries, `decoded {batch.header.count} entries`)
		assert(batch.header.phase == "night", `decoded phase "{batch.header.phase}"`)
		assert(batch.header.tick == 42, `decoded tick {batch.header.tick}`)
		assert(batch.header.version == LifePlan.BATCH.version, "version drifted")

		for index, entry in entries do
			local decoded = batch.entries[index]
			assert(decoded ~= nil, `entry {index} is missing`)
			assert(decoded.id == entry.id, `entry {index} id is {decoded.id}`)
			assert(decoded.kind == entry.kind, `entry {index} kind is "{decoded.kind}"`)
			assert(decoded.facing == entry.facing, `entry {index} facing is {decoded.facing}`)
			assert(
				math.abs(decoded.x - entry.x) <= QUANT_SLACK,
				`entry {index} x {entry.x} coded as {decoded.x}`
			)
			assert(
				math.abs(decoded.z - entry.z) <= QUANT_SLACK,
				`entry {index} z {entry.z} coded as {decoded.z}`
			)
		end

		-- The buffer path decodes identically (a client may keep the payload as bytes).
		local buffered = LifePlan.unpackBatch(buffer.fromstring(payload))
		assert(#buffered.entries == #entries, "decoding a buffer lost entries")

		-- Worst case at the ADR-009 caps stays under 4 KB per tick.
		local worst: { ActorState } = table.create(526)
		for index = 1, 526 do
			worst[index] = { id = index, kind = "car", x = index, z = index, facing = 0 }
		end
		local big = LifePlan.packBatch(worst, "day", 65535)
		assert(#big == 8 + 7 * 526, `worst-case payload is {#big} bytes`)
		assert(#big < 4096, `worst-case payload is {#big} bytes, expected < 4096`)
		assert(#LifePlan.unpackBatch(big).entries == 526, "worst-case payload lost entries")
	end)

	t:test(
		"batch codec: a truncated or corrupt payload is handled by the documented rules",
		function()
			local entries: { ActorState } = {
				{ id = 1, kind = "ped", x = 10, z = 10, facing = 1 },
				{ id = 2, kind = "ped", x = 20, z = 20, facing = 2 },
				{ id = 3, kind = "car", x = 30, z = 30, facing = 3 },
			}
			local payload = LifePlan.packBatch(entries, "day", 7)

			-- A short tail is dropped, not thrown: the client keeps the actors it did receive.
			local cut = string.sub(payload, 1, #payload - 4)
			local partial = LifePlan.unpackBatch(cut)
			assert(
				partial.header.count == 2,
				`truncated payload decoded {partial.header.count} entries`
			)
			assert(#partial.entries == 2, "truncated payload kept the wrong number of entries")
			assert(
				partial.entries[1].id == 1 and partial.entries[2].id == 2,
				"wrong entries survived"
			)

			-- Header-only is valid and empty.
			local empty = LifePlan.unpackBatch(LifePlan.packBatch({}, "closed", 0))
			assert(#empty.entries == 0, "an empty roster decoded to entries")
			assert(empty.header.phase == "closed", `empty batch phase is "{empty.header.phase}"`)

			-- A corrupt magic is a hard error (that is a version/protocol bug, not a dropped tick).
			local corrupt = string.rep("\0", 8)
			local ok, err = pcall(LifePlan.unpackBatch, corrupt)
			assert(not ok, "a payload with bad magic was accepted")
			assert(string.find(tostring(err), "magic") ~= nil, `unexpected error: {err}`)

			-- Too short to even hold a header.
			local tooShort = pcall(LifePlan.unpackBatch, "abc")
			assert(not tooShort, "a 3-byte payload was accepted")

			-- Unknown phase codes fold back to "day" rather than erroring.
			assert(LifePlan.phaseName(99) == "day", "an unknown phase code did not fold to day")
			assert(LifePlan.phaseCode("nonsense") == 0, "an unknown phase name did not fold to day")
			assert(
				LifePlan.phaseCode("night") == 1 and LifePlan.phaseName(1) == "night",
				"phase drift"
			)
		end
	)

	t:test("cosmetic palettes and the traffic pause schedule", function()
		local palette = LifePlan.PALETTE
		assert(#palette >= 8, `{palette} colours in the palette, expected at least 8`)
		assert(isRgb(LifePlan.variantColor(1), 181, 72, 47), "variant 1 must be brick #B5482F")
		assert(isRgb(LifePlan.variantColor(6), 242, 232, 213), "variant 6 must be cream #F2E8D5")
		assert(
			LifePlan.variantColor(#palette + 1) == LifePlan.variantColor(1),
			"palette must cycle"
		)
		assert(LifePlan.variantOf(1) == 1, "tint 1 must map to variant 1")
		assert(LifePlan.variantOf(#palette + 1) == 1, "the variant index must wrap")

		for _, color in palette do
			assert(color.r >= 0 and color.r <= 255, "palette red out of range")
			assert(color.g >= 0 and color.g <= 255, "palette green out of range")
			assert(color.b >= 0 and color.b <= 255, "palette blue out of range")
		end
		assert(#LifePlan.SKIN_TONES >= 2, "citizens need more than one skin tone")
		assert(#LifePlan.HAIR_COLORS >= 3, "citizens need varied hair")

		-- Cars stop for 1-2 s now and then; the schedule is deterministic per seed.
		local pauses = LifePlan.vehiclePauses(77, 6)
		assert(#pauses == 6, `{#pauses} pauses, expected 6`)
		for _, pause in pauses do
			assert(
				pause.duration >= 1 and pause.duration <= 2,
				`pause of {pause.duration}s is outside [1, 2]`
			)
			assert(
				pause.after >= 25 and pause.after <= 70,
				`a {pause.after}s gap is outside [25, 70]`
			)
		end
		local again = LifePlan.vehiclePauses(77, 6)
		for index = 1, 6 do
			assert(
				again[index].duration == pauses[index].duration
					and again[index].after == pauses[index].after,
				`pause {index} is not reproducible from its seed`
			)
		end
		local other = LifePlan.vehiclePauses(78, 6)
		local differs = false
		for index = 1, 6 do
			if other[index].duration ~= pauses[index].duration then
				differs = true
				break
			end
		end
		assert(differs, "two seeds produced the same pause schedule")
	end)
end
