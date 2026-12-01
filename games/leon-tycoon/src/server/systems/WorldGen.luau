--!strict
-- src/server/systems/WorldGen.luau
-- Applies the deterministic city blockout (CORE-06, GAME_SPEC §7): turns WorldGenPlan's
-- PartSpecs into anchored Parts under Workspace.City, then sets the scene lighting once.
--
-- Split of work: WorldGenPlan (shared, pure) decides WHAT exists and WHERE; this module only
-- creates Instances. Nothing here is random or time-dependent, so every server builds the
-- same city and a re-init is a no-op.
--
-- Idempotence: Workspace.City is the marker. If it already holds exactly plan.meta.total
-- parts the city is left untouched; if it holds anything else (a stale or partial build from
-- an older plan) it is destroyed and rebuilt, so a layout change self-heals on boot instead
-- of leaving half a city behind.
--
-- Cost: 6,733 anchored parts (2,352 slabs + 16 roads + canal/bridges/plaza + 4,312 filler
-- parts + 48 block outlines), created once at server start, then never touched. Physics is idle
-- (anchored; the transparent outlines are CanCollide=false) and StreamingEnabled lets clients
-- stream the city in.
--
-- Not wired here: init.server.luau calls WorldGen.init() at boot (an integrator owns that
-- file). Nothing else in the server reads WorldGen yet.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local CityLogic = require(Game:WaitForChild("CityLogic"))
local WorldGenPlan = require(Game:WaitForChild("WorldGenPlan"))

local CITY_FOLDER_NAME = "City"
-- The one plan part that must be a SpawnLocation rather than a plain Part.
local SPAWN_PART_NAME = "SpawnLocation"

-- Plan material names (strings — the plan stays engine-free) mapped to real materials.
-- Anything unknown falls back to Plastic rather than failing the whole build.
local MATERIALS: { [string]: Enum.Material } = {
	Concrete = Enum.Material.Concrete,
	Slate = Enum.Material.Slate,
	Grass = Enum.Material.Grass,
	Plastic = Enum.Material.Plastic,
	Glass = Enum.Material.Glass,
	-- Block outlines: unlit, so the district colour stays readable from the zoomed-out camera.
	Neon = Enum.Material.Neon,
}

-- Scene look per GAME_SPEC §7 / ADR-014: bright mid-afternoon, warm latitude, neutral
-- exposure. The day/night cycle is driven by the real server clock (a later system) — this is
-- only the fallback the city starts with. Lighting.Technology is not runtime-changeable, so
-- Future lighting stays a Studio setting.
local LIGHTING_BRIGHTNESS = 3
local LIGHTING_CLOCK_TIME = 14
local LIGHTING_LATITUDE = 20
local LIGHTING_EXPOSURE = 0

export type WorldGenModule = {
	-- True once the city exists in Workspace (set even when a matching city was already there).
	applied: boolean,
	init: () -> (),
}

local WorldGen = {} :: WorldGenModule

local inited = false

WorldGen.applied = false

local function materialFor(name: string): Enum.Material
	return MATERIALS[name] or Enum.Material.Plastic
end

--- One Instance for one PartSpec: anchored, centred on the spec position, tagged for the
--- systems that look parts up later (Slab, Road, Canal, Bridge, PlazaSpawn, Filler,
--- BlockOutline).
local function createPart(spec: WorldGenPlan.PartSpec): BasePart
	local part: BasePart
	if spec.name == SPAWN_PART_NAME then
		local spawn = Instance.new("SpawnLocation")
		spawn.Neutral = true
		spawn.Duration = 0
		spawn.AllowTeamChangeOnTouch = false
		part = spawn
	else
		local plain = Instance.new("Part")
		plain.CastShadow = true
		part = plain
	end

	local transparency = spec.transparency or 0
	part.Name = spec.name
	part.Anchored = true
	part.Size = Vector3.new(spec.sx, spec.sy, spec.sz)
	part.CFrame = CFrame.new(Vector3.new(spec.x, spec.y, spec.z))
	part.Color = Color3.fromRGB(spec.color.r, spec.color.g, spec.color.b)
	part.Material = materialFor(spec.material)
	part.Transparency = transparency
	-- A see-through plan part is decoration (the block outlines): it must never block citizens,
	-- characters or raycasts on the street below it.
	part.CanCollide = transparency == 0
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth

	for _, tag in spec.tags do
		CollectionService:AddTag(part, tag)
	end

	return part
end

--- The city folder holding one part per plan spec, parented last so clients never stream in
--- a half-built city.
local function buildCity(plan: WorldGenPlan.Plan): Folder
	local city = Instance.new("Folder")
	city.Name = CITY_FOLDER_NAME
	for _, spec in plan.parts do
		local part = createPart(spec)
		part.Parent = city
	end
	city.Parent = workspace
	return city
end

local function applyLighting(): ()
	Lighting.Brightness = LIGHTING_BRIGHTNESS
	Lighting.ClockTime = LIGHTING_CLOCK_TIME
	Lighting.GeographicLatitude = LIGHTING_LATITUDE
	Lighting.ExposureCompensation = LIGHTING_EXPOSURE
end

--- StreamingEnabled is best-effort: the property can be locked once the server is running
--- (a place that saves it as false keeps it false), and a blockout must not fail over it.
local function applyStreaming(): boolean
	local ok = pcall(function(): ()
		workspace.StreamingEnabled = true
	end)
	return ok
end

--- Build the city once (idempotent). Safe to call from init.server.luau at boot and again
--- from a command/debug path. `inited` flips only after the city exists, so a failed build
--- leaves the system retryable instead of silently empty.
function WorldGen.init(): ()
	if inited then
		return
	end

	applyLighting()
	applyStreaming()

	WorldGenPlan.bind(CityLogic)
	local plan = WorldGenPlan.plan()

	local existing = workspace:FindFirstChild(CITY_FOLDER_NAME)
	if existing ~= nil then
		if existing:IsA("Folder") and #existing:GetChildren() == plan.meta.total then
			inited = true
			WorldGen.applied = true
			return
		end
		-- A partial or outdated build: the plan is authoritative, so start over.
		existing:Destroy()
	end

	buildCity(plan)
	inited = true
	WorldGen.applied = true
end

return WorldGen
