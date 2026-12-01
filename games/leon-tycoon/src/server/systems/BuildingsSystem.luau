--!strict
-- src/server/systems/BuildingsSystem.luau
-- Engine half of LTY-23 (GAME_SPEC §7): turns a placed business into a building you can walk up
-- to. BuildingKit (shared, pure) decides what a building looks like; this module only creates
-- Instances, parents them into Workspace.City.Businesses and puts a ProximityPrompt on the door.
--
-- Model contract (one Model per business, named "Biz_<slabId>"):
--   * name "Body"      the box BuildingKit sizes by archetype (the Model's PrimaryPart)
--   * name "Roof" / "Sign" / "Window1" / "Window2"   decorative parts
--   * name "Door"      carries the ProximityPrompt: ActionText "Manage <name>", ObjectText the
--                      slab id, HoldDuration 0, MaxActivationDistance 12
--   * every part is anchored, Smooth top/bottom, tagged "Building" (parts) — the Model is tagged
--     too, and carries attributes slabId / archetype, so any later system (night lighting,
--     auctions, stats) can find a building without parsing names.
--
-- Prompt -> UI flow: prompt.Triggered fires ManageOpen (a RemoteEvent) to the player who
-- triggered it with (slabId, archetypeId). The client opens the Manage panel for that slab;
-- nothing is mutated here, so a forged slab id can only open a panel whose config requests the
-- server re-validates per owner (BusinessSystem / StaffSystem).
--
-- Restore: init() rebuilds every model CityStore already indexes, so a server restart with
-- persistence on shows the city's buildings again. Placement (BusinessSystem) calls
-- placeBusiness directly, which is also why a missing boot-order entry is not fatal — only the
-- restore pass needs init().
--
-- Not wired here: init.server.luau's ORDER list is an integrator file; adding "BuildingsSystem"
-- to it makes the restore run at boot instead of on the first placement.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local Net = require(Game:WaitForChild("Net"))
local Catalog = require(Game:WaitForChild("Catalog"))
local CityLogic = require(Game:WaitForChild("CityLogic"))
local BuildingKit = require(Game:WaitForChild("BuildingKit"))

local DataSystem = require(script.Parent.DataSystem)
local CityStore = require(script.Parent.CityStore)

type BusinessRecord = DataSystem.BusinessRecord

local MANAGED_REMOTE = "ManageOpen"
local CITY_FOLDER_NAME = "City"
local BUSINESSES_FOLDER_NAME = "Businesses"
local MODEL_PREFIX = "Biz_"
local BODY_PART_NAME = "Body"
local DOOR_PART_NAME = "Door"
local BUILDING_TAG = "Building"

local PROMPT_ACTION_PREFIX = "Manage "
local PROMPT_HOLD_SECONDS = 0
local PROMPT_MAX_DISTANCE = 12

-- Plan material names (strings — the plan stays engine-free) mapped to real materials. An
-- unknown name falls back to Plastic rather than failing a placement over cosmetics.
local MATERIALS: { [string]: Enum.Material } = {
	Concrete = Enum.Material.Concrete,
	Slate = Enum.Material.Slate,
	Plastic = Enum.Material.Plastic,
	Glass = Enum.Material.Glass,
	Neon = Enum.Material.Neon,
	SmoothPlastic = Enum.Material.SmoothPlastic,
}

export type BuildingsSystemModule = {
	init: () -> (),
	-- Build (or rebuild) the model for one business. Returns nil when the archetype is unknown.
	placeBusiness: (slabId: string, record: BusinessRecord) -> Model?,
	-- Destroy the model on that slab. False when there was none.
	removeBusiness: (slabId: string) -> boolean,
	-- Folder the models live in (nil before the first placement).
	folder: () -> Folder?,
	-- The model name a slab's building gets, "Biz_<slabId>".
	modelName: (slabId: string) -> string,
}

-- Resolved at require time on purpose: the client calls Net.remote("ManageOpen") during its own
-- boot and waits 10 s for it, so the event has to exist as soon as the server has loaded this
-- module (BusinessSystem requires it, i.e. at boot). A failure here is a real wiring bug and
-- should fail loudly instead of silently leaving the prompts dead.
local manageRemote: RemoteEvent = Net.remote(MANAGED_REMOTE)

local inited = false
local folder: Folder? = nil

local function materialFor(name: string): Enum.Material
	return MATERIALS[name] or Enum.Material.Plastic
end

--- One Instance for one PartSpec: anchored, centred on the spec position, tagged per the plan.
local function createPart(spec: BuildingKit.PartSpec): BasePart
	local part = Instance.new("Part")
	part.Name = spec.name
	part.Anchored = true
	part.CanCollide = true
	part.CastShadow = true
	part.Size = Vector3.new(spec.sx, spec.sy, spec.sz)
	part.CFrame = CFrame.new(Vector3.new(spec.x, spec.y, spec.z))
	part.Color = Color3.fromRGB(spec.color.r, spec.color.g, spec.color.b)
	part.Material = materialFor(spec.material)
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth

	for _, tag in spec.tags do
		CollectionService:AddTag(part, tag)
	end

	return part
end

--- The parent "Businesses" hangs under the existing Workspace.City folder when WorldGen has
--- built it already, otherwise directly under Workspace.
local function containerFor(): Instance
	local city = workspace:FindFirstChild(CITY_FOLDER_NAME)
	if city ~= nil and city:IsA("Folder") then
		return city
	end
	return workspace
end

--- The shared folder the models live in, created on first use.
local function ensureFolder(): Folder
	BuildingKit.bind(CityLogic)

	local existing = folder
	if existing ~= nil and existing.Parent ~= nil then
		return existing
	end

	local parent = containerFor()
	local found = parent:FindFirstChild(BUSINESSES_FOLDER_NAME)
	if found ~= nil and found:IsA("Folder") then
		folder = found
		return found
	end

	local created = Instance.new("Folder")
	created.Name = BUSINESSES_FOLDER_NAME
	created.Parent = parent
	folder = created
	return created
end

--- District prestige of the slab's block (★1..★5). A malformed id is a caller bug, but a
--- building on it is still better than none: fall back to the cheapest palette.
local function starsFor(slabId: string): number
	local row, col = CityLogic.parseSlabId(slabId)
	if row == nil or col == nil then
		return 1
	end
	local data = CityLogic.districtData(CityLogic.districtForBlock(row, col))
	if data == nil then
		return 1
	end
	return data.stars
end

--- The manage prompt: the only interactive thing on a building. Zero hold so a tap/click on
--- mobile and a key press on desktop both open the panel immediately.
local function addPrompt(door: BasePart, slabId: string, archetypeName: string): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = PROMPT_ACTION_PREFIX .. archetypeName
	prompt.ObjectText = slabId
	prompt.HoldDuration = PROMPT_HOLD_SECONDS
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = PROMPT_MAX_DISTANCE
	prompt.Parent = door

	-- Only the triggering player is told to open their panel; the server authors the slab id, so
	-- the client never gets to pick which business it manages (and config mutations are
	-- re-validated against the caller's own profile anyway).
	prompt.Triggered:Connect(function(player: Player): ()
		manageRemote:FireClient(player, slabId, archetypeName)
	end)

	return prompt
end

local function modelName(slabId: string): string
	return MODEL_PREFIX .. slabId
end

local BuildingsSystem = {} :: BuildingsSystemModule

--- Build (or rebuild) the building for one business. Idempotent by model name: placing on the
--- same slab twice replaces the old model instead of stacking a second one.
function BuildingsSystem.placeBusiness(slabId: string, record: BusinessRecord): Model?
	local archetype = Catalog.get(record.archetype)
	if archetype == nil then
		warn(`[BuildingsSystem] {slabId}: unknown archetype "{record.archetype}"`)
		return nil
	end

	local plan = BuildingKit.plan(archetype, slabId, starsFor(slabId))
	local target = ensureFolder()
	local name = modelName(slabId)

	local stale = target:FindFirstChild(name)
	if stale ~= nil then
		stale:Destroy()
	end

	local model = Instance.new("Model")
	model.Name = name

	local body: BasePart? = nil
	local door: BasePart? = nil
	for _, spec in plan.parts do
		local part = createPart(spec)
		part.Parent = model
		if spec.name == BODY_PART_NAME then
			body = part
		elseif spec.name == DOOR_PART_NAME then
			door = part
		end
	end

	local bodyPart = body
	if bodyPart == nil then
		warn(`[BuildingsSystem] {slabId}: the plan produced no {BODY_PART_NAME} part`)
		model:Destroy()
		return nil
	end

	model.PrimaryPart = bodyPart
	model:SetAttribute("slabId", slabId)
	model:SetAttribute("archetype", record.archetype)
	model:SetAttribute("height", plan.meta.height)
	model.Parent = target
	CollectionService:AddTag(model, BUILDING_TAG)

	local doorPart = door
	if doorPart == nil then
		warn(`[BuildingsSystem] {slabId}: the plan produced no {DOOR_PART_NAME} part`)
	else
		addPrompt(doorPart, slabId, archetype.name)
	end

	return model
end

--- Remove the building on a slab (insolvency, forced loss, QA cleanup). The city index is not
--- touched here: the caller (SettlementSystem) owns the record and the ownership map.
function BuildingsSystem.removeBusiness(slabId: string): boolean
	local target = folder
	if target == nil or target.Parent == nil then
		return false
	end
	local existing = target:FindFirstChild(modelName(slabId))
	if existing == nil then
		return false
	end
	existing:Destroy()
	return true
end

--- The folder the models live in, or nil before the first placement.
function BuildingsSystem.folder(): Folder?
	return folder
end

function BuildingsSystem.modelName(slabId: string): string
	return modelName(slabId)
end

--- Rebuild every business the city already indexes (server restart with persistence on). Placing
--- twice is harmless — placeBusiness replaces the model — so this is safe to call any time.
function BuildingsSystem.init(): ()
	if inited then
		return
	end
	inited = true

	BuildingKit.bind(CityLogic)
	ensureFolder()
	-- Idempotent, and a restore needs the ownership registry loaded to know which slabs matter.
	CityStore.init()

	local restored = 0
	for _, entry in CityStore.allBusinesses() do
		if BuildingsSystem.placeBusiness(entry.slabId, entry.record) ~= nil then
			restored += 1
		end
	end

	print(`[BuildingsSystem] ready - {restored} businesses drawn, prompt via {MANAGED_REMOTE}`)
end

return BuildingsSystem
