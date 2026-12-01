--!strict
-- src/server/systems/CityLife.luau
-- Engine half of the living-city layer: builds the sidewalk ledges, the walking citizens and the
-- traffic, then drives all of them from ONE 10 Hz task.spawn loop.
--
-- Split of work: LifePlan (shared, pure) decides WHAT exists, WHERE it walks and how fast; this
-- module only creates Instances and moves them. Nothing here is random or player-driven, so
-- every server shows the same city and a re-init is a no-op.
--
-- What it builds, under Workspace.City.Life (or Workspace.Life when WorldGen has not run):
--   Sidewalks/  32 anchored ledges, tagged "Sidewalk" (CollectionService)
--   Citizens/   120 Models, each Body + Head (2 parts), tagged "Citizen"
--   Vehicles/    24 cars (body + cabin + 4 wheels = 6 parts) and 4 buses (body + cabin +
--                6 wheels + roof sign = 9 parts), tagged "Vehicle"
--
-- Cost: 420 moving anchored parts updated at 10 Hz (~4.2k CFrame writes/sec), one Model:PivotTo
-- per actor — a whole humanoid-free crowd for the price of a handful of humanoids. No Humanoids,
-- no PathfindingService: citizens are cosmetic anchored parts, so physics stays asleep.
-- Parts are CanCollide/CanTouch/CanQuery false so the life layer cannot block player movement,
-- plot raycasts or door prompts.
--
-- Idempotence: `inited` is the guard. A Life folder found before this system ever ran is a
-- leftover from an older or partial build, so it is destroyed and rebuilt from the plan (the
-- plan is authoritative) — the same self-healing rule WorldGen uses for Workspace.City.
--
-- QA hooks: CityLife.stats() reports what was actually built (used by e2e/QACommands), and
-- every model carries a "kind" attribute next to its tag for anything that needs to scan.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local LifePlan = require(Game:WaitForChild("LifePlan"))

local CITY_FOLDER_NAME = "City"
local LIFE_FOLDER_NAME = "Life"
local SIDEWALK_FOLDER_NAME = "Sidewalks"
local CITIZEN_FOLDER_NAME = "Citizens"
local VEHICLE_FOLDER_NAME = "Vehicles"

local CITIZEN_TAG = "Citizen"
local VEHICLE_TAG = "Vehicle"

-- One tick per 100 ms: a walking citizen moves 0.25-0.4 studs per tick, a car 1.4, so the
-- motion reads as continuous at Monopoly-Tycoon camera height without touching Heartbeat.
local TICK_HZ = 10
local TICK_SECONDS = 1 / TICK_HZ
-- A hitch (server save, GC pause) must not teleport the traffic: cap the step at 250 ms.
local MAX_DELTA = 0.25

-- Citizen body: a 1x2x1 trunk on the curb with a 0.8 head above it.
local PED_BODY_HEIGHT = 2
local PED_BODY_SIZE = Vector3.new(1, PED_BODY_HEIGHT, 1)
local PED_HEAD_SIZE = Vector3.new(0.8, 0.8, 0.8)
local PED_BODY_Y = LifePlan.GEOMETRY.sidewalkTopY + PED_BODY_HEIGHT / 2
local PED_HEAD_Y = LifePlan.GEOMETRY.sidewalkTopY + PED_BODY_HEIGHT + PED_HEAD_SIZE.Y / 2

-- Cars are 4.5 long on Z (Roblox forward is -Z, which is what CFrame.lookAt aims), 2.2 wide,
-- 1.2 tall on the body, with a glass cabin and four 0.9 wheel blocks.
local CAR_LENGTH = 4.5
local CAR_WIDTH = 2.2
local CAR_BODY_HEIGHT = 1.2
local CAR_BODY_Y = 1.9
local CAR_CABIN_SIZE = Vector3.new(1.8, 0.9, 2.5)
local CAR_CABIN_Y = 0.85
local CAR_CABIN_Z = 0.2
local CAR_WHEEL_SIZE = Vector3.new(0.9, 0.9, 0.9)
local CAR_WHEEL_X = 1
local CAR_WHEEL_Y = -0.7
local CAR_WHEEL_Z = 1.5

-- Buses are canal teal, 9 long, 2.4 wide, and carry a roof sign so they read as buses.
local BUS_LENGTH = 9
local BUS_WIDTH = 2.4
local BUS_BODY_HEIGHT = 2.2
local BUS_BODY_Y = 2.15
local BUS_CABIN_SIZE = Vector3.new(2.2, 1, 1.6)
local BUS_CABIN_Y = 0.45
local BUS_CABIN_Z = -3.4
local BUS_WHEEL_X = 1
local BUS_WHEEL_Y = -0.95
local BUS_WHEEL_Z: { number } = { -3.2, 0, 3.2 }
local BUS_SIGN_SIZE = Vector3.new(2.5, 0.3, 2)

-- GAME_SPEC §7 / ADR-014 palette: 8 city colours, cycled by citizen tintSeed and car index.
local CITY_PALETTE: { Color3 } = {
	Color3.fromRGB(181, 72, 47), -- brick #B5482F
	Color3.fromRGB(46, 139, 139), -- canal teal #2E8B8B
	Color3.fromRGB(217, 164, 65), -- brass #D9A441
	Color3.fromRGB(74, 85, 104), -- slate #4A5568
	Color3.fromRGB(90, 143, 76), -- park green #5A8F4C
	Color3.fromRGB(242, 232, 213), -- cream #F2E8D5
	Color3.fromRGB(139, 75, 139), -- plum #8B4B8B
	Color3.fromRGB(196, 106, 47), -- rust #C46A2F
}

local SKIN_COLOR = Color3.fromRGB(224, 176, 141) -- #E0B08D
local CAR_WINDOW_COLOR = Color3.fromRGB(38, 46, 56)
local WHEEL_COLOR = Color3.fromRGB(32, 34, 38)
local BUS_BODY_COLOR = Color3.fromRGB(46, 139, 139) -- canal teal #2E8B8B

-- Plan material names (strings — the plan stays engine-free) mapped to real materials. An
-- unknown name falls back to Plastic rather than failing the whole layer.
local MATERIALS: { [string]: Enum.Material } = {
	Concrete = Enum.Material.Concrete,
	Slate = Enum.Material.Slate,
	Grass = Enum.Material.Grass,
	Plastic = Enum.Material.Plastic,
	SmoothPlastic = Enum.Material.SmoothPlastic,
	Glass = Enum.Material.Glass,
	Metal = Enum.Material.Metal,
}

export type LifeStats = {
	npcs: number,
	cars: number,
	buses: number,
}

export type CityLifeModule = {
	init: () -> (),
	-- What was actually built: 120 citizens, 24 cars, 4 buses once init() has run.
	stats: () -> LifeStats,
	-- The folder the layer lives in (nil before init()).
	folder: () -> Folder?,
}

type PedActor = {
	model: Model,
	route: LifePlan.Route,
	length: number,
	speed: number,
	t: number,
	lastX: number,
	lastZ: number,
}

type VehicleActor = {
	model: Model,
	route: LifePlan.Route,
	length: number,
	speed: number,
	laneOffset: number,
	pivotY: number,
	t: number,
}

local CityLife = {} :: CityLifeModule

local inited = false
local lifeFolder: Folder? = nil
local loopThread: thread? = nil

local pedActors: { PedActor } = {}
local carActors: { VehicleActor } = {}
local busActors: { VehicleActor } = {}

local function materialFor(name: string): Enum.Material
	return MATERIALS[name] or Enum.Material.Plastic
end

--- A cosmetic, physics-free part: anchored, no collision/touch/query, smooth faces.
local function newPart(name: string, size: Vector3, color: Color3, material: Enum.Material): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Size = size
	part.Color = color
	part.Material = material
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

--- Sidewalks: one anchored ledge per plan spec, tagged for later lookups.
local function buildSidewalks(life: Folder): number
	local folder = Instance.new("Folder")
	folder.Name = SIDEWALK_FOLDER_NAME

	local count = 0
	for _, spec in LifePlan.sidewalks() do
		local part = newPart(
			spec.name,
			Vector3.new(spec.sx, spec.sy, spec.sz),
			Color3.fromRGB(spec.color.r, spec.color.g, spec.color.b),
			materialFor(spec.material)
		)
		part.CFrame = CFrame.new(Vector3.new(spec.x, spec.y, spec.z))
		for _, tag in spec.tags do
			CollectionService:AddTag(part, tag)
		end
		part.Parent = folder
		count += 1
	end

	folder.Parent = life
	return count
end

--- One citizen: a shirt-coloured trunk with a head, pivoted on the trunk so the engine can move
--- the pair with a single Model:PivotTo.
local function buildPed(spot: LifePlan.NpcSpot, route: LifePlan.Route): PedActor
	local model = Instance.new("Model")
	model.Name = `Ped_{spot.tintSeed}`

	local body = newPart(
		"Body",
		PED_BODY_SIZE,
		CITY_PALETTE[spot.tintSeed % #CITY_PALETTE + 1],
		Enum.Material.SmoothPlastic
	)
	body.CFrame = CFrame.new(Vector3.new(0, PED_BODY_Y, 0))
	body.Parent = model

	local head = newPart("Head", PED_HEAD_SIZE, SKIN_COLOR, Enum.Material.SmoothPlastic)
	head.CFrame = CFrame.new(Vector3.new(0, PED_HEAD_Y, 0))
	head.Parent = model

	model.PrimaryPart = body
	model:SetAttribute("kind", "pedestrian")
	model:SetAttribute("route", route.name)
	CollectionService:AddTag(model, CITIZEN_TAG)

	return {
		model = model,
		route = route,
		length = route.length,
		speed = spot.speedStudsPerSec,
		t = spot.startT,
		lastX = 0,
		lastZ = 0,
	}
end

--- A car body with a glass cabin and four wheels, pivoted on the body.
local function buildCar(name: string, color: Color3): (Model, number)
	local model = Instance.new("Model")
	model.Name = name

	local body = newPart(
		"Body",
		Vector3.new(CAR_WIDTH, CAR_BODY_HEIGHT, CAR_LENGTH),
		color,
		Enum.Material.SmoothPlastic
	)
	body.CFrame = CFrame.new(Vector3.new(0, CAR_BODY_Y, 0))
	body.Parent = model

	local cabin = newPart("Cabin", CAR_CABIN_SIZE, CAR_WINDOW_COLOR, Enum.Material.Glass)
	cabin.CFrame = CFrame.new(Vector3.new(0, CAR_BODY_Y + CAR_CABIN_Y, CAR_CABIN_Z))
	cabin.Parent = model

	for _, xSign in { -1, 1 } do
		for _, zSign in { -1, 1 } do
			local wheel = newPart("Wheel", CAR_WHEEL_SIZE, WHEEL_COLOR, Enum.Material.Plastic)
			wheel.CFrame = CFrame.new(
				Vector3.new(xSign * CAR_WHEEL_X, CAR_BODY_Y + CAR_WHEEL_Y, zSign * CAR_WHEEL_Z)
			)
			wheel.Parent = model
		end
	end

	model.PrimaryPart = body
	return model, CAR_BODY_Y
end

--- A teal bus: long body, front glass, six wheels and a roof sign (9 parts).
local function buildBus(name: string): (Model, number)
	local model = Instance.new("Model")
	model.Name = name

	local body = newPart(
		"Body",
		Vector3.new(BUS_WIDTH, BUS_BODY_HEIGHT, BUS_LENGTH),
		BUS_BODY_COLOR,
		Enum.Material.SmoothPlastic
	)
	body.CFrame = CFrame.new(Vector3.new(0, BUS_BODY_Y, 0))
	body.Parent = model

	local cabin = newPart("Cabin", BUS_CABIN_SIZE, CAR_WINDOW_COLOR, Enum.Material.Glass)
	cabin.CFrame = CFrame.new(Vector3.new(0, BUS_BODY_Y + BUS_CABIN_Y, BUS_CABIN_Z))
	cabin.Parent = model

	for _, xSign in { -1, 1 } do
		for _, z in BUS_WHEEL_Z do
			local wheel = newPart("Wheel", CAR_WHEEL_SIZE, WHEEL_COLOR, Enum.Material.Plastic)
			wheel.CFrame = CFrame.new(Vector3.new(xSign * BUS_WHEEL_X, BUS_BODY_Y + BUS_WHEEL_Y, z))
			wheel.Parent = model
		end
	end

	local sign = newPart("Sign", BUS_SIGN_SIZE, CITY_PALETTE[6], Enum.Material.SmoothPlastic)
	sign.CFrame = CFrame.new(Vector3.new(0, BUS_BODY_Y + BUS_BODY_HEIGHT / 2 + 0.15, 0))
	sign.Parent = model

	model.PrimaryPart = body
	return model, BUS_BODY_Y
end

--- Where a vehicle sits right now: the route point pushed `laneOffset` studs to the right of the
--- direction of travel (right-hand traffic, +3 = right lane), aimed down the road.
local function vehicleCFrame(actor: VehicleActor): CFrame
	local x, z = LifePlan.pointAt(actor.route, actor.t)
	local dx, dz = LifePlan.headingAt(actor.route, actor.t)
	-- right = forward x up, i.e. (-dz, 0, dx) for a flat forward (dx, 0, dz).
	local position = Vector3.new(x - dz * actor.laneOffset, actor.pivotY, z + dx * actor.laneOffset)
	return CFrame.lookAt(position, position + Vector3.new(dx, 0, dz))
end

local function buildCitizens(life: Folder): number
	local folder = Instance.new("Folder")
	folder.Name = CITIZEN_FOLDER_NAME

	local routes = LifePlan.pedRoutes()
	local count = 0
	for _, spot in LifePlan.npcSpawns(routes, LifePlan.SEED) do
		local route = routes[spot.routeIndex]
		if route == nil then
			continue
		end
		local actor = buildPed(spot, route)
		local x, z = LifePlan.pointAt(route, actor.t)
		actor.lastX = x
		actor.lastZ = z
		actor.model.Parent = folder
		actor.model:PivotTo(CFrame.new(Vector3.new(x, PED_BODY_Y, z)))
		table.insert(pedActors, actor)
		count += 1
	end

	folder.Parent = life
	return count
end

local function buildVehicles(life: Folder): (number, number)
	local folder = Instance.new("Folder")
	folder.Name = VEHICLE_FOLDER_NAME

	local routes = LifePlan.carRoutes()
	local carCount = 0
	local busCount = 0

	for _, spot in LifePlan.vehicleSpawns(LifePlan.SEED) do
		local route = routes[spot.routeIndex]
		if route == nil then
			continue
		end

		local actor: VehicleActor
		if spot.kind == "bus" then
			local name = `Bus_{spot.routeIndex}`
			local model, pivotY = buildBus(name)
			model:SetAttribute("kind", "bus")
			actor = {
				model = model,
				route = route,
				length = route.length,
				speed = spot.speedStudsPerSec,
				laneOffset = spot.laneOffset,
				pivotY = pivotY,
				t = spot.startT,
			}
			table.insert(busActors, actor)
			busCount += 1
		else
			local name = `Car_{spot.routeIndex}_{carCount + 1}`
			local colorIndex = carCount % #CITY_PALETTE + 1
			local model, pivotY = buildCar(name, CITY_PALETTE[colorIndex])
			model:SetAttribute("kind", "car")
			actor = {
				model = model,
				route = route,
				length = route.length,
				speed = spot.speedStudsPerSec,
				laneOffset = spot.laneOffset,
				pivotY = pivotY,
				t = spot.startT,
			}
			table.insert(carActors, actor)
			carCount += 1
		end

		actor.model:SetAttribute("route", route.name)
		CollectionService:AddTag(actor.model, VEHICLE_TAG)
		actor.model.Parent = folder
		actor.model:PivotTo(vehicleCFrame(actor))
	end

	folder.Parent = life
	return carCount, busCount
end

--- One 10 Hz tick for every actor. Citizens face the direction they just moved (derived from the
--- position delta, so no extra route sampling); vehicles aim down their lane.
local function step(delta: number): ()
	for _, actor in pedActors do
		actor.t = (actor.t + actor.speed * delta / actor.length) % 1
		local x, z = LifePlan.pointAt(actor.route, actor.t)
		local dx = x - actor.lastX
		local dz = z - actor.lastZ
		actor.lastX = x
		actor.lastZ = z
		local position = Vector3.new(x, PED_BODY_Y, z)
		if dx * dx + dz * dz > 1e-6 then
			actor.model:PivotTo(CFrame.lookAt(position, position + Vector3.new(dx, 0, dz)))
		else
			actor.model:PivotTo(CFrame.new(position))
		end
	end

	for _, actor in carActors do
		actor.t = (actor.t + actor.speed * delta / actor.length) % 1
		actor.model:PivotTo(vehicleCFrame(actor))
	end

	for _, actor in busActors do
		actor.t = (actor.t + actor.speed * delta / actor.length) % 1
		actor.model:PivotTo(vehicleCFrame(actor))
	end
end

--- The traffic clock. Runs until init() is retried from scratch (folder destroyed) and never
--- throws: one bad actor must not stop the city moving.
local function startLoop(life: Folder): ()
	if loopThread ~= nil then
		return
	end
	loopThread = task.spawn(function(): ()
		local last = os.clock()
		while inited and life.Parent ~= nil do
			task.wait(TICK_SECONDS)
			local now = os.clock()
			local delta = math.min(now - last, MAX_DELTA)
			last = now
			-- pcall(step, ...) narrows to (boolean) because step returns no values; the wrapper
			-- returns nil so the error message stays part of the typed result.
			local ok, err = pcall(function(): string?
				step(delta)
				return nil
			end)
			if not ok then
				warn(`[CityLife] step failed: {err}`)
			end
		end
		loopThread = nil
	end)
end

--- Workspace.City when WorldGen has run, otherwise Workspace itself (a life layer without a
--- city still builds, so a missing WorldGen never leaves the server empty).
local function lifeParent(): Instance
	local city = workspace:FindFirstChild(CITY_FOLDER_NAME)
	if city ~= nil and city:IsA("Folder") then
		return city
	end
	return workspace
end

--- Build and animate the living city (idempotent). Safe to call from init.server.luau at boot
--- and again from a command/debug path: the second call returns immediately.
function CityLife.init(): ()
	if inited then
		return
	end

	local parent = lifeParent()
	local stale = parent:FindFirstChild(LIFE_FOLDER_NAME)
	if stale ~= nil then
		-- Nothing of ours is live yet, so this is an older/partial build: the plan wins.
		stale:Destroy()
	end

	pedActors = {}
	carActors = {}
	busActors = {}

	local life = Instance.new("Folder")
	life.Name = LIFE_FOLDER_NAME
	buildSidewalks(life)
	buildCitizens(life)
	buildVehicles(life)
	life.Parent = parent

	lifeFolder = life
	inited = true
	startLoop(life)
end

function CityLife.stats(): LifeStats
	return {
		npcs = #pedActors,
		cars = #carActors,
		buses = #busActors,
	}
end

function CityLife.folder(): Folder?
	return lifeFolder
end

return CityLife
