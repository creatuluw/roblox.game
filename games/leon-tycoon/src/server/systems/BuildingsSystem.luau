--!strict
-- src/server/systems/BuildingsSystem.luau
-- Engine half of LTY-23 (GAME_SPEC §7): turns a placed business into a multi-part archetype
-- building you can walk up to. BuildingKit (shared, pure) decides what the building looks like;
-- this module only creates Instances, parents them under Workspace.City.Businesses, hangs the
-- ProximityPrompt on the door, paints the sign face and switches the windows to neon at night.
--
-- Model contract (one Model per business, named "Biz_<slabId>", tagged "BizModel" + "Building"):
--   * "Body"                 the LOWER 60% masonry plinth of the wall (PrimaryPart, the only
--                            collidable part — every decoration is CanCollide=false so a player never
--                            snags on a cornice, awning or sign). ROUND-04: the kit draws one flat
--                            Body; this drawer splits it into the §7 two-band elevation (see below)
--   * "WallUpper"            the upper 40% plaster storey, concentric with the plinth
--   * "WallSeam"             the brass string course at the ~60% joint (snapped clear of any
--                            window pane), 0.26 studs proud on every side so the band split reads as
--                            a shadow ledge, not a texture swap
--   * "Door"                 carries the ProximityPrompt: ActionText "Manage <name>", ObjectText the
--                            slab id, HoldDuration 0, MaxActivationDistance 12
--   * "Sign" + "SignFrame"   Neon board on a mounted frame; the archetype name is painted onto the
--                            board with a SurfaceGui (the shop reads as a bakery from the street)
--   * "FasciaBoard" (+ rails) the NAME board above the shopfront: cream capitals on a brick/brass
--                            board, >= 5.6 x 1.05 studs, readable from 15..25 studs down the street
--   * "BladeSign" (+ frame)    the cross-street board a corner shop hangs on its side wall; both
--                            faces carry the name. Only drawn on intersection-adjacent slabs
--   * "FasciaBand"           the archetype ACCENT stripe capping the name board: the constant colour
--                            cue a player learns (brick = oven trade, canal teal = goods, park green =
--                            fresh, brass = hospitality/night, slate = service/craft)
--   * "MarkerCore", "MarkerFrame" (+ bars/steps)  the archetype's signature mark in a brass plate,
--                            centered over the fascia: ring / cube / wedge / sphere / diamond /
--                            chevron. The plan carries shape + roll for them; this module turns a
--                            "Ball" into a Part.Shape and rolls the raked marks into the facade plane
--   * model attributes `identityMarker` / `identityAccent`: the constant identity, for QA and for any
--                            later system (cosmetics skins) that must not parse part names
--   * model attributes `yaw` / `bladeSign` / `doorOffset` mirror what the kit decided about the
--                            street read, so QA and later systems never parse part names
--   * oriented      the whole list is turned about the slab centre by the plan's facade yaw, so the
--                            shopfront, awning, fascia and sign face the street the slab is on
--   * tagged "Window"        shopfront panes, per-floor window rows, side windows, dormers, lobby
--                            doors — these glow at night (see below)
--   * tagged "Roof"/"Accent" the roof family parts and the brass trim
--   * attributes             slabId / archetype / height / roofShape / windowPattern / floors, so a
--                            later system (auctions, stats, cosmetics) never parses part names
--
-- TWO-BAND WALLS (round-04): the round-03b critic found zero buildings with two horizontal colour
-- bands — every wall was one flat colour from pavement to cornice. Every placed business now wears
-- WorldGenPlan.wallBandParts(...): a brick-tinted plinth (60%), a plaster-tinted upper storey (40%)
-- and a brass seam at the joint. It is the SAME recipe (and the same numbers) the ambience shopper
-- next door wears, so a player's shop never looks like it came from another game.
--
-- NIGHT WINDOWS (LTY-23 + LTY-25): every glass part remembers its day colour/material and the
-- warm lamp colour it should glow with (attributes dayColor / dayMaterial / nightColor). A 30 s
-- watcher reads LightingSystem.isNight() and, only while it is night, switches those parts to
-- Neon with the lamp colour; by day it restores exactly what the plan asked for. Night-trading
-- venues glow brighter than day shops (a closed bakery stays dim but never black). The watcher is
-- the only coupling to LightingSystem and it degrades to "always day" if that module is missing.
--
-- Prompt -> UI flow: prompt.Triggered fires ManageOpen (a RemoteEvent) to the player who triggered
-- it with (slabId, archetypeId). The client opens the Manage panel for that slab; nothing is
-- mutated here, so a forged slab id can only open a panel whose config requests the server
-- re-validates per owner (BusinessSystem / StaffSystem).
--
-- Restore: init() rebuilds every model CityStore already indexes, so a server restart with
-- persistence on shows the city's buildings again. Placement (BusinessSystem) calls placeBusiness
-- directly, which is also why a missing boot-order entry is not fatal — only the restore pass
-- needs init().

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local Net = require(Game:WaitForChild("Net"))
local Catalog = require(Game:WaitForChild("Catalog"))
local CityLogic = require(Game:WaitForChild("CityLogic"))
local BuildingKit = require(Game:WaitForChild("BuildingKit"))
-- Shared, engine-free: the two-band wall recipe and the signage font families live there, so a
-- placed shop and the ambience shop next door are built from the SAME numbers and the same type.
local WorldGenPlan = require(Game:WaitForChild("WorldGenPlan"))

local DataSystem = require(script.Parent.DataSystem)
local CityStore = require(script.Parent.CityStore)

type BusinessRecord = DataSystem.BusinessRecord

--- The only slice of LightingSystem this module needs. Kept structural so a LightingSystem that is
--- still a placeholder (or briefly broken while another piece lands) can never stop a placement.
type LightingView = {
	isNight: () -> boolean,
}

local MANAGED_REMOTE = "ManageOpen"
local CITY_FOLDER_NAME = "City"
local BUSINESSES_FOLDER_NAME = "Businesses"
local MODEL_PREFIX = "Biz_"
local BODY_PART_NAME = "Body"
-- Round-04 two-band elevation: the kit draws ONE flat-coloured Body, and this drawer splits it into
-- the §7 masonry plinth ("Body" stays the collidable PrimaryPart), the plaster upper storey and the
-- brass string course at the joint. Names are stable so QA can count the bands without parsing colors.
local WALL_UPPER_PART_NAME = "WallUpper"
local WALL_SEAM_PART_NAME = "WallSeam"
local DOOR_PART_NAME = "Door"
local SIGN_PART_NAME = "Sign"
local BUILDING_TAG = "Building"
local BIZ_MODEL_TAG = "BizModel"
local WINDOW_TAG = "Window"

local PROMPT_ACTION_PREFIX = "Manage "
local PROMPT_HOLD_SECONDS = 0
local PROMPT_MAX_DISTANCE = 12

-- Night window glow: how far each glass part is pulled toward the warm lamp colour.
local LAMP_COLOR =
	Color3.fromRGB(BuildingKit.LAMP_GLOW.r, BuildingKit.LAMP_GLOW.g, BuildingKit.LAMP_GLOW.b)
local GLOW_VENUE = 0.8
local GLOW_DAY_SHOP = 0.45
local NIGHT_POLL_SECONDS = 30

-- Attributes a glass part carries so the day/night switch is lossless.
local DAY_COLOR_ATTRIBUTE = "dayColor"
local DAY_MATERIAL_ATTRIBUTE = "dayMaterial"
local NIGHT_COLOR_ATTRIBUTE = "nightColor"

-- Plan material names (strings — the plan stays engine-free) mapped to real materials. An
-- unknown name falls back to Plastic rather than failing a placement over cosmetics.
local MATERIALS: { [string]: Enum.Material } = {
	Brick = Enum.Material.Brick,
	ClayRoofTiles = Enum.Material.ClayRoofTiles,
	Concrete = Enum.Material.Concrete,
	Fabric = Enum.Material.Fabric,
	Glass = Enum.Material.Glass,
	Metal = Enum.Material.Metal,
	Neon = Enum.Material.Neon,
	Plaster = Enum.Material.Plaster,
	Plastic = Enum.Material.Plastic,
	RoofShingles = Enum.Material.RoofShingles,
	Slate = Enum.Material.Slate,
	SmoothPlastic = Enum.Material.SmoothPlastic,
	WoodPlanks = Enum.Material.WoodPlanks,
}

-- Part shapes the plan can ask for. Only the identity marker asks (its sphere mark); an unknown or
-- absent name stays a Block, so a drawer that ignores the field still builds a building.
local SHAPES: { [string]: Enum.PartType } = {
	Ball = Enum.PartType.Ball,
	Block = Enum.PartType.Block,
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
	-- Re-apply the day/night window look to every building now (the watcher's tick, callable by QA).
	refreshNight: () -> (),
}

-- Resolved at require time on purpose: the client calls Net.remote("ManageOpen") during its own
-- boot and waits 10 s for it, so the event has to exist as soon as the server has loaded this
-- module (BusinessSystem requires it, i.e. at boot). A failure here is a real wiring bug and
-- should fail loudly instead of silently leaving the prompts dead.
local manageRemote: RemoteEvent = Net.remote(MANAGED_REMOTE)

local inited = false
local folder: Folder? = nil
local watching = false
local lastNight: boolean? = nil

local function materialFor(name: string): Enum.Material
	return MATERIALS[name] or Enum.Material.Plastic
end

--- The lighting module, or nil when it is missing or failed to load. Looked up lazily so a broken
--- LightingSystem can only cost us the night glow, never the buildings themselves.
local function lightingView(): LightingView?
	local moduleScript = script.Parent:FindFirstChild("LightingSystem")
	if moduleScript == nil or not moduleScript:IsA("ModuleScript") then
		return nil
	end
	local ok, result = pcall(require, moduleScript)
	if not ok then
		return nil
	end
	return result :: LightingView
end

--- True when the real server clock is in the evening/night window. False when LightingSystem is
--- unavailable — a building that stays day-lit is a cosmetic loss, a crash is not.
local function nightNow(): boolean
	local lighting = lightingView()
	if lighting == nil then
		return false
	end
	local ok, result = pcall(lighting.isNight)
	return ok and result == true
end

--- One Instance for one PartSpec: anchored, centred on the spec position, rotated by the plan's
--- facade yaw about the slab centre, tagged per the plan. Only the body collides: trims, awnings and
--- signs are decoration and must never trap a player.
---
--- The plan keeps its part offsets slab-local (so its 8x8 footprint invariant is checkable as
--- written) and carries the angle the whole facade has to turn by; the drawer applies it here — the
--- spec's CFrame is CFrame.new(slabCentre) * yaw * CFrame.new(offset relative to the slab centre),
--- which rotates the part's POSITION about the slab centre and turns the part itself. Without this
--- every street pose showed the back wall of the building (round-02 critic gap #1).
---
--- Two optional fields serve the identity layer (LTY-23 extension): `shape` (the marker's sphere) and
--- `roll` (the diamond and chevron marks are boxes raked in the facade plane — rolled about the part's
--- own Z axis AFTER the yaw, so the mark always faces the street the shop faces).
local function createPart(spec: BuildingKit.PartSpec, origin: Vector3): BasePart
	local part = Instance.new("Part")
	part.Name = spec.name
	part.Anchored = true
	part.CanCollide = spec.name == BODY_PART_NAME
	part.CastShadow = true
	part.Size = Vector3.new(spec.sx, spec.sy, spec.sz)
	local shapeName = spec.shape
	if shapeName ~= nil then
		part.Shape = SHAPES[shapeName] or Enum.PartType.Block
	end
	local rotation = CFrame.Angles(0, math.rad(spec.yaw or 0), 0)
	local cframe = CFrame.new(origin)
		* rotation
		* CFrame.new(spec.x - origin.X, spec.y, spec.z - origin.Z)
	local roll = spec.roll
	if roll ~= nil and roll ~= 0 then
		cframe = cframe * CFrame.Angles(0, 0, math.rad(roll))
	end
	part.CFrame = cframe
	part.Color = Color3.fromRGB(spec.color.r, spec.color.g, spec.color.b)
	part.Material = materialFor(spec.material)
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth

	for _, tag in spec.tags do
		CollectionService:AddTag(part, tag)
	end

	return part
end

--- ROUND-04 TWO-BAND WALLS: emit the §7 elevation for one placed business in place of the kit's
--- single flat Body — a 60% masonry plinth, a 40% plaster upper storey and a brass string course at
--- the joint (WorldGenPlan.wallBandParts, the same recipe every ambience shop wears; the joint
--- snaps off any pane so the brass never cuts a window). The three
--- boxes are concentric with the Body, so the shopfront, awning, fascia and windows stay exactly
--- where the kit put them; only the wall's colour reads in two bands, with a real seam ledge
--- between them. The lower band keeps the name "Body" (collidable, PrimaryPart); the plaster storey
--- and the seam are decoration, like a cornice.
local function addBandedWall(
	spec: BuildingKit.PartSpec,
	origin: Vector3,
	model: Model,
	gaps: { WorldGenPlan.WallGap }
): BasePart
	local baseY = spec.y - spec.sy / 2
	local split = WorldGenPlan.wallBandParts(spec.sx, spec.sz, baseY, spec.sy, spec.color, gaps)
	local boxes = {
		{ box = split.lower, name = BODY_PART_NAME },
		{ box = split.upper, name = WALL_UPPER_PART_NAME },
		{ box = split.seam, name = WALL_SEAM_PART_NAME },
	}
	local lower: BasePart? = nil
	for _, entry in boxes do
		local box = entry.box
		local part = createPart({
			name = entry.name,
			x = spec.x,
			y = box.y,
			z = spec.z,
			sx = box.sx,
			sy = box.sy,
			sz = box.sz,
			color = box.color,
			material = box.material,
			tags = spec.tags,
			yaw = spec.yaw,
		}, origin)
		part.Name = entry.name
		part.Parent = model
		if entry.name == BODY_PART_NAME then
			lower = part
		end
	end
	return lower :: BasePart
end

--- Remember what a glass part looked like by day and how it should glow at night. `glow` is how far
--- the pane is pulled toward the warm lamp colour: night venues read lit, day shops stay subtle.
local function rememberGlass(part: BasePart, glow: number): ()
	part:SetAttribute(DAY_COLOR_ATTRIBUTE, part.Color)
	part:SetAttribute(DAY_MATERIAL_ATTRIBUTE, part.Material.Name)
	part:SetAttribute(NIGHT_COLOR_ATTRIBUTE, part.Color:Lerp(LAMP_COLOR, glow))
end

--- Switch every glass part of one model between "day" and "night" without losing the plan's look.
local function applyNight(model: Model, night: boolean): ()
	for _, child in model:GetChildren() do
		if not child:IsA("BasePart") or not CollectionService:HasTag(child, WINDOW_TAG) then
			continue
		end
		local dayColor = child:GetAttribute(DAY_COLOR_ATTRIBUTE) :: Color3?
		local nightColor = child:GetAttribute(NIGHT_COLOR_ATTRIBUTE) :: Color3?
		if dayColor == nil or nightColor == nil then
			continue
		end
		if night then
			child.Color = nightColor
			child.Material = Enum.Material.Neon
		else
			child.Color = dayColor
			local dayMaterial = child:GetAttribute(DAY_MATERIAL_ATTRIBUTE) :: string?
			child.Material = materialFor(if dayMaterial ~= nil then dayMaterial else "Glass")
		end
	end
end

--- Which faces a plan label asks for. "Sides" is a blade board: its wide faces are ±X, so both of
--- them carry the text and the name reads from either direction of the cross street.
local LABEL_FACES: { [string]: { Enum.NormalId } } = {
	Back = { Enum.NormalId.Back },
	Front = { Enum.NormalId.Front },
	Both = { Enum.NormalId.Back, Enum.NormalId.Front },
	Top = { Enum.NormalId.Top },
	Sides = { Enum.NormalId.Right, Enum.NormalId.Left },
}

-- Cream shop ink (GAME_SPEC §7 #F2E8D5) and the board resolution.
-- ROUND-04 LEGIBILITY: 72 px/stud (was 50 — at 50 the fascia's 5.6 x 1.05 studs was only 280 x 52 px,
-- i.e. visibly soft at 25 studs) and the ink box fills 96% of the board instead of 82%, which lifts
-- the cap height from ~0.55 to ~0.63 studs on the same geometry. The family is BuilderSans Bold
-- (WorldGenPlan.SIGNAGE_FONTS.sans) — the same family the HUD and every street plate use.
local LABEL_INK = Color3.fromRGB(242, 232, 213)
local LABEL_PIXELS_PER_STUD = 72
local LABEL_MIN_PIXELS_PER_STUD = 64
local LABEL_FILL = Vector2.new(0.96, 0.92)
local LABEL_FONT = Font.new(WorldGenPlan.SIGNAGE_FONTS.sans, Enum.FontWeight.Bold)

--- One SurfaceGui with one centred TextLabel on one face of a board. This is the whole job of the
--- signage in the plan: BuildingKit only says WHERE the board is and WHAT it says.
local function paintFace(
	part: BasePart,
	face: Enum.NormalId,
	text: string,
	pixelsPerStud: number?,
	ink: Color3
): ()
	local surface = Instance.new("SurfaceGui")
	surface.Name = "ShopLabel"
	surface.Face = face
	surface.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	surface.PixelsPerStud = math.max(
		if pixelsPerStud ~= nil then pixelsPerStud else LABEL_PIXELS_PER_STUD,
		LABEL_MIN_PIXELS_PER_STUD
	)
	-- Mostly self-lit: cream lettering has to survive the dusk lighting without glowing like Neon.
	surface.LightInfluence = 0.15
	surface.AlwaysOnTop = false

	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.BackgroundTransparency = 1
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Size = UDim2.fromScale(LABEL_FILL.X, LABEL_FILL.Y)
	label.FontFace = LABEL_FONT
	-- Caps, one line, filling the board: a shop name is a SIGN, not a sentence.
	label.Text = string.upper(text)
	label.TextColor3 = ink
	label.TextScaled = true
	label.TextWrapped = false
	label.TextTruncate = Enum.TextTruncate.None
	label.TextStrokeTransparency = 0.4
	label.Parent = surface

	surface.Parent = part
end

--- Paint one plan label (the fascia board, the blade board) onto its board part. An unknown face name
--- falls back to the +Z street face rather than dropping the shop's name.
local function addBoardLabel(part: BasePart, label: BuildingKit.LabelSpec): ()
	local faces: { Enum.NormalId } = LABEL_FACES.Back
	local requested = label.face
	if requested ~= nil then
		local found = LABEL_FACES[requested]
		if found ~= nil then
			faces = found
		end
	end
	local ink = LABEL_INK
	local requestedInk = label.ink
	if requestedInk ~= nil then
		ink = Color3.fromRGB(requestedInk.r, requestedInk.g, requestedInk.b)
	end
	for _, face in faces do
		paintFace(part, face, label.text, label.pixelsPerStud, ink)
	end
end

-- ── ROUND-08 SIGNAGE: the name TAG ───────────────────────────────────────────────────────────
-- Same renderer switch as WorldGen's addBillboard, for the same reason: a BillboardGui's TextLabel
-- is rasterised at SCREEN resolution, so a placed business's name survives a compressed capture at
-- 15..40 studs — which the painted fascia board never did (four rounds of OCR + three VLMs read
-- zero names). BuildingKit carries the text and the stud extents; this drawer builds the Gui,
-- exactly as it builds the SurfaceGui the physical board still wears.
-- AlwaysOnTop stays FALSE (a name must not bleed through a building in front of it) and
-- LightInfluence = 0 stops it dimming at dusk.
local BILLBOARD_INK = Color3.fromRGB(255, 255, 255)
local BILLBOARD_BACKING = Color3.fromRGB(74, 85, 104) -- slate #4A5568
local BILLBOARD_BACKING_ALPHA = 0.2
local BILLBOARD_MAX_DISTANCE = 150
local BILLBOARD_MIN_STUDS = 0.5
local BILLBOARD_FILL = UDim2.fromScale(0.94, 0.88)
-- Tag names: the facade tag hangs over the sign board, the roof tag above the whole silhouette.
local BILLBOARD_NAME = "NameTag"
local ROOF_BILLBOARD_NAME = "RoofNameTag"

--- One name tag on one part: a `BuildingKit.BillboardSpec` in, a BillboardGui out.
local function addBillboard(part: BasePart, spec: BuildingKit.BillboardSpec, guiName: string): ()
	local gui = Instance.new("BillboardGui")
	gui.Name = guiName
	-- Scale components of a BillboardGui's Size ARE stud extents: the sign stays world-proportional
	-- while its text is still drawn at screen resolution whatever the distance.
	gui.Size = UDim2.fromScale(
		math.max(spec.sizeX, BILLBOARD_MIN_STUDS),
		math.max(spec.sizeY, BILLBOARD_MIN_STUDS)
	)
	gui.StudsOffset = Vector3.new(0, spec.offsetY, 0)
	gui.MaxDistance = if spec.maxDistance > 0 then spec.maxDistance else BILLBOARD_MAX_DISTANCE
	gui.AlwaysOnTop = false
	gui.LightInfluence = 0
	gui.ClipsDescendants = false

	local ink = spec.ink
	local backing = spec.backing
	local label = Instance.new("TextLabel")
	label.Name = "Name"
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Size = BILLBOARD_FILL
	label.BackgroundColor3 = if backing ~= nil
		then Color3.fromRGB(backing.r, backing.g, backing.b)
		else BILLBOARD_BACKING
	label.BackgroundTransparency = if spec.backingAlpha ~= nil
		then math.clamp(spec.backingAlpha, 0, 1)
		else BILLBOARD_BACKING_ALPHA
	label.BorderSizePixel = 0
	label.FontFace = LABEL_FONT
	-- Caps, one line, filling the plate: a shop name is a SIGN, not a sentence.
	label.Text = string.upper(spec.text)
	label.TextColor3 = if ink ~= nil then Color3.fromRGB(ink.r, ink.g, ink.b) else BILLBOARD_INK
	label.TextScaled = true
	label.TextWrapped = false
	label.TextTruncate = Enum.TextTruncate.None
	-- One pixel of drawn outline at screen resolution: keeps white caps readable over a bright wall.
	label.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
	label.TextStrokeTransparency = 0.35
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.Parent = gui

	gui.Parent = part
end

--- The parent "Businesses" hangs under the existing Workspace.City folder when WorldGen has built it
--- already, otherwise directly under Workspace (see ensureFolder for the re-home on late world gen).
local function containerFor(): Instance
	local city = workspace:FindFirstChild(CITY_FOLDER_NAME)
	if city ~= nil and city:IsA("Folder") then
		return city
	end
	return workspace
end

--- The shared folder the models live in, created on first use. BuildingsSystem boots BEFORE WorldGen
--- (init.server.luau ORDER), so the folder may be created under Workspace first; it is re-parented
--- into Workspace.City as soon as that exists.
local function ensureFolder(): Folder
	BuildingKit.bind(CityLogic)

	local parent = containerFor()
	local existing = folder
	if existing ~= nil and existing.Parent ~= nil then
		if existing.Parent ~= parent then
			existing.Parent = parent
		end
		return existing
	end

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

--- District prestige of the slab's block (★1..★5). A malformed id is a caller bug, but a building
--- on it is still better than none: fall back to the cheapest palette.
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

--- The manage prompt: the only interactive thing on a building. Zero hold so a tap/click on mobile
--- and a key press on desktop both open the panel immediately.
local function addPrompt(door: BasePart, slabId: string, archetypeName: string): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = PROMPT_ACTION_PREFIX .. archetypeName
	prompt.ObjectText = slabId
	prompt.HoldDuration = PROMPT_HOLD_SECONDS
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = PROMPT_MAX_DISTANCE
	prompt.Parent = door

	-- Only the triggering player is told to open their panel; the server authors the slab id, so the
	-- client never gets to pick which business it manages (and config mutations are re-validated
	-- against the caller's own profile anyway).
	prompt.Triggered:Connect(function(player: Player): ()
		manageRemote:FireClient(player, slabId, archetypeName)
	end)

	return prompt
end

local function modelName(slabId: string): string
	return MODEL_PREFIX .. slabId
end

--- "#RRGGBB" of a plan colour, for the model attributes QA reads (the plan itself stays numeric).
local function hexOf(color: BuildingKit.Rgb): string
	return string.format("#%02X%02X%02X", color.r, color.g, color.b)
end

local BuildingsSystem = {} :: BuildingsSystemModule

--- Re-apply the window look to every building. Cheap: it only touches models when the phase flips,
--- and it is a no-op while the clock stays on the same side of the day/night line.
function BuildingsSystem.refreshNight(): ()
	-- ensureFolder also re-parents the models into Workspace.City once WorldGen has built it: this
	-- system boots first (init.server.luau ORDER), so the folder may start out under Workspace.
	local target = ensureFolder()
	local night = nightNow()
	if night == lastNight then
		return
	end
	lastNight = night

	for _, child in target:GetChildren() do
		if child:IsA("Model") and CollectionService:HasTag(child, BIZ_MODEL_TAG) then
			applyNight(child, night)
		end
	end
end

--- Watch the real clock so the city lights up at dusk and dims at dawn, exactly once per flip.
local function startNightWatch(): ()
	if watching then
		return
	end
	watching = true
	task.spawn(function()
		while true do
			task.wait(NIGHT_POLL_SECONDS)
			local ok = pcall(BuildingsSystem.refreshNight)
			if not ok then
				-- The window look is cosmetic: warn once per tick and try again at the next poll.
				warn("[BuildingsSystem] night refresh failed - retrying at the next poll")
			end
		end
	end)
end

--- Build (or rebuild) the building for one business. Idempotent by model name: placing on the same
--- slab twice replaces the old model instead of stacking a second one.
function BuildingsSystem.placeBusiness(slabId: string, record: BusinessRecord): Model?
	local archetype = Catalog.get(record.archetype)
	if archetype == nil then
		warn(`[BuildingsSystem] {slabId}: unknown archetype "{record.archetype}"`)
		return nil
	end

	-- The engine half decides intersection adjacency (a corner slab touches two streets) and hands
	-- the decision to the kit, which then draws the cross-street blade board for it.
	local plan = BuildingKit.plan(archetype, slabId, starsFor(slabId), CityLogic, {
		bladeSign = BuildingKit.isIntersectionSlab(slabId, CityLogic),
	})
	local target = ensureFolder()
	local name = modelName(slabId)

	local stale = target:FindFirstChild(name)
	if stale ~= nil then
		stale:Destroy()
	end

	local model = Instance.new("Model")
	model.Name = name

	-- Night venues (and anything that trades after dark) glow brighter than a day-only shop.
	local glow = if archetype.window == "day" then GLOW_DAY_SHOP else GLOW_VENUE

	-- The slab centre the plan's part offsets are measured from: the facade yaw turns every part
	-- around it, so the shopfront faces the street instead of the back of the block.
	local centerX, centerZ = CityLogic.slabCenterWorld(slabId)
	local origin = Vector3.new(centerX, 0, centerZ)

	-- The shop's own panes, so the brass string course is placed where it cannot cut a window.
	local panes: { WorldGenPlan.PanePart } = {}
	for _, spec in plan.parts do
		table.insert(panes, { y = spec.y, sy = spec.sy, material = spec.material })
	end
	local gaps = WorldGenPlan.glassGaps(panes)

	local body: BasePart? = nil
	local door: BasePart? = nil
	local sign: BasePart? = nil
	for _, spec in plan.parts do
		-- The wall is the one part this drawer rebuilds rather than copies: see addBandedWall.
		if spec.name == BODY_PART_NAME then
			body = addBandedWall(spec, origin, model, gaps)
			continue
		end
		local part = createPart(spec, origin)
		if CollectionService:HasTag(part, WINDOW_TAG) then
			rememberGlass(part, glow)
		end
		-- Fascia / blade boards: the kit positions the board and describes the text, this drawer
		-- builds the SurfaceGui (a shop that reads "BAKERY" from 20 studs away is the point).
		local label = spec.label
		if label ~= nil then
			addBoardLabel(part, label)
		end
		-- ROUND-08: the two name tags over that board — one clear of the Neon sign, one clear of the
		-- whole building (see BuildingKit's BILLBOARD block for the geometry of both lifts).
		local billboard = spec.billboard
		if billboard ~= nil then
			addBillboard(part, billboard, BILLBOARD_NAME)
		end
		local roofTag = spec.roofTag
		if roofTag ~= nil then
			addBillboard(part, roofTag, ROOF_BILLBOARD_NAME)
		end
		part.Parent = model
		if spec.name == DOOR_PART_NAME then
			door = part
		elseif spec.name == SIGN_PART_NAME then
			sign = part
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
	model:SetAttribute("floors", plan.meta.floors)
	model:SetAttribute("roofShape", plan.meta.roofShape)
	model:SetAttribute("windowPattern", plan.meta.windowPattern)
	-- The street read: which way the facade is turned, and whether this corner shop hangs a blade
	-- board on its second street (later systems and QA read these instead of parsing part names).
	model:SetAttribute("yaw", plan.meta.yaw)
	model:SetAttribute("bladeSign", plan.meta.bladeSign)
	model:SetAttribute("doorOffset", plan.meta.doorOffset)
	-- The archetype's constant visual identity, readable without parsing part names: the signature mark
	-- (ring / cube / wedge / sphere / diamond / chevron) and the accent colour of the fascia band.
	model:SetAttribute("identityMarker", plan.meta.marker)
	model:SetAttribute("identityAccent", hexOf(plan.meta.identityAccent))
	model.Parent = target
	CollectionService:AddTag(model, BUILDING_TAG)
	CollectionService:AddTag(model, BIZ_MODEL_TAG)

	-- The Neon board carries the shop name from the PLAN (BuildingKit names it, D19), so nothing is
	-- painted here any more: two SurfaceGuis on one face would z-fight. The part is stamped instead,
	-- so a QA pass can still find the named sign without parsing part names.
	local signPart = sign
	if signPart ~= nil then
		signPart:SetAttribute("shopName", archetype.name)
	end

	local doorPart = door
	if doorPart == nil then
		warn(`[BuildingsSystem] {slabId}: the plan produced no {DOOR_PART_NAME} part`)
	else
		addPrompt(doorPart, slabId, archetype.name)
	end

	-- Brand-new building: apply the current phase now (a shop bought at 20:00 lights up at once).
	local night = nightNow()
	lastNight = night
	applyNight(model, night)

	startNightWatch()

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
