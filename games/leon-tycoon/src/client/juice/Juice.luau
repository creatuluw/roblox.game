--!strict
-- src/client/juice/Juice.luau
-- LTY-28 engine half of the juice layer: the settlement toast, the floating sale cash pops and the
-- build-up moment. Every number, duration and colour comes from src/shared/JuicePlan.luau (the pure
-- half the headless spec pins); this file only turns those decisions into Instances and tweens.
--
-- THREE PIECES, THREE TRIGGERS (and none of them mutates state):
--   1. SETTLEMENT TOAST - `ReplicatedStorage.Remotes.SettlementToast`, fired by SettlementSystem
--      after a live 06:00 pass writes a day (NOT on join: the §11 join summary is the M2 digest
--      popup, and two cards for one settlement would be noise). A cream Theme card, brass stroke,
--      `Day N settled - net +$X` plus one row per business, auto-dismiss after 8 s, at most 3 at
--      once (a fourth toasts the oldest one out).
--   2. SALE POPS - `Remotes.SalePop`, a batch of `{slabId, amount}` the server schedules per open
--      business (BusinessSystem's sale tick). Each pop is a BillboardGui over the business's own
--      model with the mono font and a rise+fade tween; capped at 12 concurrent, nearest-first.
--      The pop is CLIENT-ONLY decoration: the money was never here to begin with.
--   3. BUILD-UP - `Remotes.BusinessPlaceReply` with ok=true. The server has already drawn the
--      building; this file pivots the client's copy up from -4 studs over 0.6 s (Back easing) and
--      puffs 6 small parts outward. A client-side offset on an anchored model, so nothing about it
--      can desync gameplay, and nothing here ever touches a server instance's properties.
--
-- MASTER TOGGLE (§5 `settings.juice`, default true): the server mirrors the profile flag onto the
-- player attribute "juice" (BusinessSystem) and repeats it in both payloads; with the flag off
-- every entry point returns before creating an Instance or a Tween. Existing pops/toasts finish.
--
-- WHY A SELF-STARTING SCRIPT: init.client.luau is a shared bootstrap file (several waves edit it),
-- so this layer boots from its own `juice/JuiceClient.client.luau` entry instead of a require line
-- there. It builds its own ScreenGui ("LeonTycoonJuice"), which also means the HUD's DisplayOrder
-- and layout stay exactly as CORE-08 left them.
--
-- STEADY-STATE CONSOLE: one boot line, then silence. Every wire payload is decoded by the healing
-- JuicePlan decoders, every handler is pcall-free but total (a junk payload becomes an empty
-- batch), so no event can throw and drop the client queue.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Game = ReplicatedStorage:WaitForChild("Game")
local JuicePlan = require(Game:WaitForChild("JuicePlan"))
local Net = require(Game:WaitForChild("Net"))
local Theme = require(script.Parent.Parent:WaitForChild("ui"):WaitForChild("Theme"))

local TOKENS = JuicePlan.Tokens
local TOAST_SECONDS = TOKENS.toastSeconds
-- The safety sweep: a tween that never completes (streamed-out model, torn-down GUI) must not leak a
-- record forever, so toasts and pops also expire on a clock.
local SWEEP_SECONDS = 0.5
-- How long a placement reply may take to become a streamed-in model before the build-up gives up.
local MODEL_WAIT_SECONDS = 3
local MODEL_POLL_SECONDS = 0.1

export type Options = {
	-- Parent for the toast card stack; a ScreenGui of our own is built when absent.
	parent: Instance?,
}

export type Stats = {
	enabled: boolean,
	toasts: number,
	suppressed: number,
	pops: number,
	buildUps: number,
	activePops: number,
	activeToasts: number,
}

export type Api = {
	start: (options: Options?) -> (),
	toast: (payload: unknown) -> (),
	pops: (payload: unknown) -> (),
	buildUp: (slabId: string) -> (),
	setEnabled: (value: boolean) -> (),
	isEnabled: () -> boolean,
	stats: () -> Stats,
	stop: () -> (),
}

type PopRecord = {
	gui: BillboardGui,
	adornee: BasePart,
	expiresAt: number,
}

type ToastRecord = {
	card: CanvasGroup,
	expiresAt: number,
}

-- ── state ─────────────────────────────────────────────────────────────────────────────────────

local started = false
local stopped = false
local enabledOverride: boolean? = nil
local wireJuice: boolean? = nil
local screenGui: ScreenGui? = nil
local toastHost: Frame? = nil
local popFolder: Folder? = nil
local modelCache: { [string]: Model? } = {}
local activePops: { PopRecord } = {}
local activeToasts: { ToastRecord } = {}
local connections: { RBXScriptConnection } = {}
local toastCounter = 0
local counts = { toasts = 0, suppressed = 0, pops = 0, buildUps = 0 }

-- The public surface, filled in further down. Declared here so the remote handlers below can call
-- back into it (a Luau closure only sees locals that were already in scope).
local api = {} :: Api

--- §7 colours, read field by field from the plan's hex tokens: Color3 is an engine datatype, which
--- is exactly why the hex strings live in the pure module. Built once, then cached.
local paletteCache: { [string]: Color3? } = {}

local HEX_FIELDS: { [string]: string } = {
	brick = TOKENS.hex.brick,
	cream = TOKENS.hex.cream,
	slate = TOKENS.hex.slate,
	canal = TOKENS.hex.canal,
	park = TOKENS.hex.park,
	brass = TOKENS.hex.brass,
	asphalt = TOKENS.hex.asphalt,
	ink = TOKENS.hex.ink,
}

local function color(name: string): Color3
	local cached = paletteCache[name]
	if cached ~= nil then
		return cached
	end
	local hex = HEX_FIELDS[name]
	if hex == nil then
		return Color3.new(1, 1, 1)
	end
	local built = Color3.fromHex(hex)
	paletteCache[name] = built
	return built
end

--- Whether the layer may draw right now. Priority: an explicit API override (QA/settings), then the
--- server-mirrored profile attribute, then the last flag a payload carried, then §5's default true.
local function enabledNow(): boolean
	local override = enabledOverride
	if override ~= nil then
		return override
	end
	local player = Players.LocalPlayer
	if player ~= nil then
		local attribute = player:GetAttribute("juice")
		if type(attribute) == "boolean" then
			return attribute
		end
	end
	local wire = wireJuice
	if wire ~= nil then
		return wire
	end
	return true
end

--- Remember the flag a payload carried, but never override the profile attribute with it.
local function noteWireJuice(flag: boolean): ()
	wireJuice = flag
end

-- ── audio (one Sound per moment, once per instance of it) ───────────────────────────────────

--- Play one juice sound under `parent` (so a pop's audio is positional and dies with the pop).
--- Silent when the slot is unset (the repo ships no audio assets yet) and routed through
--- AudioSystem's SFX group, which is what makes §5 `settings.sfx` mute it without extra bookkeeping.
local function playSound(slot: string, parent: Instance): ()
	local id = JuicePlan.soundId(slot)
	if id == nil then
		return
	end
	local sound = Instance.new("Sound")
	sound.Name = "JuiceSound"
	sound.SoundId = id
	sound.Volume = TOKENS.soundVolume
	sound.RollOffMaxDistance = 180
	local group = SoundService:FindFirstChild("SFX")
	if group ~= nil and group:IsA("SoundGroup") then
		sound.SoundGroup = group
	end
	sound.Parent = parent
	sound:Play()
end

-- ── model lookup ─────────────────────────────────────────────────────────────────────────────

--- The folder BuildingsSystem draws into: Workspace.City.Businesses, or Workspace.Businesses before
--- WorldGen has built the City folder (that system boots first, so both states exist in practice).
local function businessesFolder(): Instance?
	local city = Workspace:FindFirstChild("City")
	local parent: Instance = Workspace
	if city ~= nil and city:IsA("Folder") then
		parent = city
	end
	local folder = parent:FindFirstChild("Businesses")
	if folder == nil or not folder:IsA("Folder") then
		return nil
	end
	return folder
end

--- The model standing on that slab, cached by slab id (the folder holds up to 10 000 filler models
--- in a full city, so a linear scan is a fallback, not a per-pop cost).
local function findModel(slabId: string): Model?
	local cached = modelCache[slabId]
	if cached ~= nil then
		if cached.Parent ~= nil then
			return cached
		end
		modelCache[slabId] = nil
	end
	local folder = businessesFolder()
	if folder == nil then
		return nil
	end
	for _, child in folder:GetChildren() do
		if child:IsA("Model") and child:GetAttribute("slabId") == slabId then
			modelCache[slabId] = child
			return child
		end
	end
	return nil
end

--- Wait for a just-placed building to exist locally (StreamingEnabled means the model arrives with
--- the placement, but not in the same frame). Returns nil rather than blocking forever.
local function awaitModel(slabId: string, seconds: number): Model?
	local deadline = os.clock() + seconds
	while os.clock() <= deadline do
		local model = findModel(slabId)
		if model ~= nil then
			return model
		end
		task.wait(MODEL_POLL_SECONDS)
	end
	return nil
end

--- The part a pop hangs on, plus how far above that part the model's top is.
local function anchorOf(model: Model): (BasePart?, number)
	local anchor = model.PrimaryPart
	if anchor == nil then
		anchor = model:FindFirstChildWhichIsA("BasePart", false)
	end
	if anchor == nil then
		anchor = model:FindFirstChildWhichIsA("BasePart", true)
	end
	if anchor == nil then
		return nil, 0
	end
	local ok, box, size = pcall(function()
		local boxCFrame, boxSize = model:GetBoundingBox()
		return boxCFrame, boxSize
	end)
	if not ok then
		return anchor, 8
	end
	local top = box.Position.Y + size.Y / 2
	return anchor, math.max(2, top - anchor.Position.Y + 2.5)
end

-- ── build-up moment (client-side offset only) ────────────────────────────────────────────────

local dustFolder: Folder? = nil

local function dustHost(): Folder
	local existing = dustFolder
	if existing ~= nil and existing.Parent ~= nil then
		return existing
	end
	local created = Instance.new("Folder")
	created.Name = "JuiceLocal"
	created.Parent = Workspace
	dustFolder = created
	return created
end

--- Rise the model from `dropStuds` below its resting pivot, then settle exactly on the server's
--- pivot. A CFrameValue carries the tween because TweenService cannot drive Model:GetPivot directly;
--- the connection is dropped when the tween completes so a tween never outlives its model.
local function riseModel(model: Model, seconds: number, dropStuds: number): ()
	local final = model:GetPivot()
	local start = final - Vector3.new(0, dropStuds, 0)
	model:PivotTo(start)
	local carrier = Instance.new("CFrameValue")
	carrier.Value = start
	local changed = carrier:GetPropertyChangedSignal("Value"):Connect(function()
		model:PivotTo(carrier.Value)
	end)
	local info = TweenInfo.new(seconds, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	local tween = TweenService:Create(carrier, info, { Value = final })
	tween.Completed:Connect(function()
		changed:Disconnect()
		model:PivotTo(final)
		carrier:Destroy()
	end)
	tween:Play()
end

--- Six small transparent parts pushed outward from the model's base, expanding and fading over
--- `dustSeconds`. Pure geometry (JuicePlan.dustRing); the parts are client-local so they can neither
--- replicate nor collide with anything.
local function dustPuff(model: Model): ()
	local anchor = anchorOf(model)
	local part = anchor
	if part == nil then
		return
	end
	-- The ring belongs on the GROUND the building stands on, which is the model's bounding box
	-- bottom (a PrimaryPart can be a window on the third floor).
	local origin = part.Position - Vector3.new(0, part.Size.Y / 2, 0)
	local boxOk, boxCFrame, boxSize = pcall(function()
		local center, size = model:GetBoundingBox()
		return center, size
	end)
	if boxOk then
		origin = Vector3.new(
			boxCFrame.Position.X,
			boxCFrame.Position.Y - boxSize.Y / 2,
			boxCFrame.Position.Z
		)
	end
	local host = dustHost()
	local ring = JuicePlan.dustRing(TOKENS.dustParts)
	for index, offset in ring do
		local mote = Instance.new("Part")
		mote.Name = `JuiceDust{index}`
		mote.Shape = Enum.PartType.Ball
		mote.Material = Enum.Material.SmoothPlastic
		mote.Color = color("cream")
		mote.Transparency = TOKENS.dustStartTransparency
		mote.Size = Vector3.one * TOKENS.dustSizeStuds
		mote.Anchored = true
		mote.CanCollide = false
		mote.CanQuery = false
		mote.CanTouch = false
		mote.CastShadow = false
		local target = origin
			+ Vector3.new(offset.x * TOKENS.dustRadiusStuds, 1.2, offset.z * TOKENS.dustRadiusStuds)
		mote.CFrame = CFrame.new(origin)
		mote.Parent = host
		local info =
			TweenInfo.new(TOKENS.dustSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		local tween = TweenService:Create(mote, info, {
			CFrame = CFrame.new(target),
			Size = Vector3.one * (TOKENS.dustSizeStuds * 2.2),
			Transparency = 1,
		})
		tween.Completed:Connect(function()
			mote:Destroy()
		end)
		-- Belt and braces: a tween whose target is streamed away can stop without completing, and a
		-- stray dust part would sit in Workspace forever.
		task.delay(TOKENS.dustSeconds * 2, function()
			mote:Destroy()
		end)
		tween:Play()
	end
end

-- ── sale cash pops ─────────────────────────────────────────────────────────────────────────

local function dropPop(record: PopRecord): ()
	if record.gui.Parent ~= nil then
		record.gui:Destroy()
	end
end

--- Keep at most `popCap` pops alive, nearest-first to the camera: a busy street should keep the pops
--- around the player, not the ones behind three blocks of housing.
local function prunePops(): ()
	if #activePops <= TOKENS.popCap then
		return
	end
	local camera = Workspace.CurrentCamera
	local cameraX = 0
	local cameraZ = 0
	if camera ~= nil then
		local position = camera.CFrame.Position
		cameraX = position.X
		cameraZ = position.Z
	end
	local points: { { x: number, z: number } } = {}
	for _, record in activePops do
		local position = record.adornee.Position
		table.insert(points, { x = position.X, z = position.Z })
	end
	local order = JuicePlan.nearestFirst(points, cameraX, cameraZ)
	local keep: { [number]: boolean } = {}
	for index = 1, math.min(#order, TOKENS.popCap) do
		keep[order[index]] = true
	end
	local survivors: { PopRecord } = {}
	for index, record in activePops do
		if keep[index] == true then
			table.insert(survivors, record)
		else
			dropPop(record)
		end
	end
	activePops = survivors
end

--- One floating "+$n" over one shop's sign: mono font, brass, rise + fade over `popSeconds`.
local function spawnPop(slabId: string, amount: number): ()
	if not enabledNow() then
		counts.suppressed += 1
		return
	end
	local model = findModel(slabId)
	if model == nil then
		-- Streamed out (or not drawn yet): a pop with nowhere to hang is noise, not juice.
		counts.suppressed += 1
		return
	end
	local anchor, height = anchorOf(model)
	if anchor == nil then
		counts.suppressed += 1
		return
	end
	local host = popFolder
	if host == nil then
		return
	end

	local gui = Instance.new("BillboardGui")
	gui.Name = `JuicePop{slabId}`
	gui.Adornee = anchor
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.MaxDistance = TOKENS.popMaxDistance
	gui.Size = UDim2.fromOffset(96, 34)
	gui.StudsOffsetWorldSpace = Vector3.new(0, height, 0)

	local label = Instance.new("TextLabel")
	label.Name = "Amount"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.FontFace = Theme.fonts.mono(Enum.FontWeight.Bold)
	label.Text = JuicePlan.popText(amount)
	label.TextColor3 = color("brass")
	label.TextStrokeColor3 = color("ink")
	label.TextStrokeTransparency = 0.35
	label.TextScaled = false
	label.TextSize = TOKENS.popTextSize
	label.TextWrapped = false
	label.Parent = gui
	gui.Parent = host

	local info = TweenInfo.new(TOKENS.popSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local rise = TweenService:Create(gui, info, {
		StudsOffsetWorldSpace = Vector3.new(0, height + TOKENS.popRiseStuds, 0),
	})
	local fade = TweenService:Create(
		label,
		TweenInfo.new(TOKENS.popSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ TextTransparency = 1, TextStrokeTransparency = 1 }
	)
	local record: PopRecord = {
		gui = gui,
		adornee = anchor,
		expiresAt = os.clock() + TOKENS.popSeconds + 1,
	}
	table.insert(activePops, record)
	counts.pops += 1
	-- One sound per pop, positional (parented to the BillboardGui, so it dies with the label).
	playSound(TOKENS.sounds.pop, gui)
	rise:Play()
	fade:Play()
	rise.Completed:Connect(function()
		for index, kept in activePops do
			if kept.gui == gui then
				table.remove(activePops, index)
				break
			end
		end
		if gui.Parent ~= nil then
			gui:Destroy()
		end
	end)
	prunePops()
end

-- ── settlement toast ────────────────────────────────────────────────────────────────────────

--- Take a toast out of the stack and fade it away; `fast` skips the wait (queue overflow).
local function dismissToast(record: ToastRecord, fast: boolean): ()
	for index, kept in activeToasts do
		if kept.card == record.card then
			table.remove(activeToasts, index)
			break
		end
	end
	local card = record.card
	if card.Parent == nil then
		return
	end
	local info = TweenInfo.new(
		if fast then TOKENS.toastFadeSeconds * 0.5 else TOKENS.toastFadeSeconds,
		Enum.EasingStyle.Quad,
		Enum.EasingDirection.In
	)
	local fade = TweenService:Create(card, info, { GroupTransparency = 1 })
	fade.Completed:Connect(function()
		card:Destroy()
	end)
	fade:Play()
end

--- One row of the card: the business, its net and its ASCII verdict streak.
local function toastRow(parent: Instance, index: number, line: JuicePlan.ToastLine): ()
	local row = Instance.new("TextLabel")
	row.Name = `Row{index}`
	row.BackgroundTransparency = 1
	row.Size = UDim2.new(1, 0, 0, Theme.Text.chip + 4)
	row.FontFace = Theme.fonts.sans(Enum.FontWeight.Regular)
	row.Text = JuicePlan.rowText(line)
	row.TextColor3 = if line.net < 0 then color("brick") else color("ink")
	row.TextSize = Theme.Text.chip
	row.TextXAlignment = Enum.TextXAlignment.Left
	row.TextTruncate = Enum.TextTruncate.AtEnd
	row.Parent = parent
end

--- The settlement card: cream ground, brass stroke, the headline, up to four business rows and a
--- footer that says what happens next. Semi-transparent background so the street stays visible
--- behind it (a card that covers the shop it is talking about is not a reward).
local function showToast(toast: JuicePlan.Toast): ()
	local host = toastHost
	if host == nil then
		return
	end
	if not enabledNow() then
		counts.suppressed += 1
		return
	end
	while #activeToasts >= TOKENS.toastQueueMax do
		dismissToast(activeToasts[1], true)
	end
	toastCounter += 1
	-- The toast sound is anchored on the host card stack (a settlement is not a place).
	playSound(TOKENS.sounds.toast, host)

	local card = Instance.new("CanvasGroup")
	card.Name = `JuiceToast{toastCounter}`
	card.BackgroundColor3 = color("cream")
	card.BackgroundTransparency = 0.06
	card.BorderSizePixel = 0
	card.Size = UDim2.fromScale(1, 0)
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.LayoutOrder = toastCounter
	card.GroupTransparency = 1

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, Theme.Radius.card)
	corner.Parent = card

	local stroke = Instance.new("UIStroke")
	stroke.Color = color("brass")
	stroke.Thickness = 2
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = card

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, Theme.Space.md)
	padding.PaddingBottom = UDim.new(0, Theme.Space.md)
	padding.PaddingLeft = UDim.new(0, Theme.Space.lg)
	padding.PaddingRight = UDim.new(0, Theme.Space.lg)
	padding.Parent = card

	local layout = Instance.new("UIListLayout")
	local gap = UDim.new(0, Theme.Space.xs)
	layout.Padding = gap
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = card

	local headline = Instance.new("TextLabel")
	headline.Name = "Headline"
	headline.BackgroundTransparency = 1
	headline.Size = UDim2.new(1, 0, 0, Theme.Text.heading + 6)
	headline.FontFace = Theme.fonts.sans(Enum.FontWeight.Bold)
	headline.Text = toast.headline
	headline.TextColor3 = color("ink")
	headline.TextSize = Theme.Text.heading
	headline.TextXAlignment = Enum.TextXAlignment.Left
	headline.TextTruncate = Enum.TextTruncate.AtEnd
	headline.LayoutOrder = 0
	headline.Parent = card

	local rows = 1
	for index, line in toast.lines do
		toastRow(card, index, line)
		rows += 1
	end

	local footer = Instance.new("TextLabel")
	footer.Name = "Footer"
	footer.BackgroundTransparency = 1
	footer.Size = UDim2.new(1, 0, 0, Theme.Text.chip + 4)
	footer.FontFace = Theme.fonts.sans(Enum.FontWeight.Regular)
	footer.Text = if toast.lineCount > #toast.lines
		then `+{toast.lineCount - #toast.lines} more settled - next 06:00`
		else "Ledger written - next settlement 06:00"
	footer.TextColor3 = color("slate")
	footer.TextSize = Theme.Text.chip
	footer.TextXAlignment = Enum.TextXAlignment.Left
	footer.TextTruncate = Enum.TextTruncate.AtEnd
	footer.LayoutOrder = rows
	footer.Parent = card

	card.Parent = host
	counts.toasts += 1

	local record: ToastRecord = { card = card, expiresAt = os.clock() + TOAST_SECONDS }
	table.insert(activeToasts, record)

	-- Fade in: the card arrives in a third of a second and is fully legible from the first frame
	-- after that, so a player who looked away for the settlement can still read it.
	local intro = TweenService:Create(
		card,
		TweenInfo.new(TOKENS.toastSlideSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ GroupTransparency = 0 }
	)
	intro:Play()
	task.delay(TOAST_SECONDS, function()
		dismissToast(record, false)
	end)
end

-- ── wire + lifecycle ────────────────────────────────────────────────────────────────────────

local function onSettlementToast(payload: unknown): ()
	local toast = JuicePlan.describeSettlement(payload)
	if toast == nil then
		return
	end
	noteWireJuice(toast.juice)
	showToast(toast)
end

local function onSalePop(payload: unknown): ()
	local batch = JuicePlan.decodeSalePop(payload)
	noteWireJuice(batch.juice)
	for _, pop in batch.pops do
		spawnPop(pop.slabId, pop.amount)
	end
end

--- A placement the server accepted: the building is already drawn server-side, so this only plays
--- the client-side rise-in and the dust puff on the local copy.
local function onPlaceReply(payload: unknown): ()
	if type(payload) ~= "table" then
		return
	end
	local body = payload :: { [string]: unknown }
	if body.ok ~= true then
		return
	end
	local slabId = body.slabId
	if type(slabId) ~= "string" then
		return
	end
	api.buildUp(slabId :: string)
end

local function buildScreenGui(): ScreenGui
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	local gui = Instance.new("ScreenGui")
	gui.Name = "LeonTycoonJuice"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	-- Above the HUD (10) and its panels, so a settlement card is never buried under the tracker.
	gui.DisplayOrder = 20
	gui.Parent = playerGui
	return gui
end

local function buildToastHost(parent: Instance): Frame
	local host = Instance.new("Frame")
	host.Name = "Toasts"
	host.BackgroundTransparency = 1
	host.AnchorPoint = Vector2.new(0.5, 0)
	host.Position = UDim2.new(0.5, 0, 0, 96)
	host.Size = UDim2.fromOffset(TOKENS.toastWidth, 0)
	host.AutomaticSize = Enum.AutomaticSize.Y
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Padding = UDim.new(0, Theme.Space.sm)
	layout.Parent = host
	host.Parent = parent
	return host
end

-- One sweep loop per session, even across stop()/start() (a second loop would expire the same
-- records twice).
local sweepRunning = false

local function sweep(): ()
	if sweepRunning then
		return
	end
	sweepRunning = true
	while not stopped do
		task.wait(SWEEP_SECONDS)
		local now = os.clock()
		for index = #activePops, 1, -1 do
			local record = activePops[index]
			if record.expiresAt < now then
				table.remove(activePops, index)
				dropPop(record)
			end
		end
		for index = #activeToasts, 1, -1 do
			local record = activeToasts[index]
			if record.expiresAt + 2 < now then
				table.remove(activeToasts, index)
				if record.card.Parent ~= nil then
					record.card:Destroy()
				end
			end
		end
	end
	sweepRunning = false
end

--- Idempotent boot. Safe to call twice: the second call returns the same api.
function api.start(options: Options?): ()
	if started then
		return
	end
	started = true
	stopped = false

	local host: Instance
	local override = if options ~= nil then options.parent else nil
	if override ~= nil then
		host = override
	else
		local gui = buildScreenGui()
		screenGui = gui
		host = gui
	end
	toastHost = buildToastHost(host)

	local folder = Instance.new("Folder")
	folder.Name = "JuicePops"
	folder.Parent = Workspace
	popFolder = folder

	local player = Players.LocalPlayer
	table.insert(
		connections,
		Net.remote("SettlementToast").OnClientEvent:Connect(onSettlementToast)
	)
	table.insert(connections, Net.remote("SalePop").OnClientEvent:Connect(onSalePop))
	table.insert(connections, Net.remote("BusinessPlaceReply").OnClientEvent:Connect(onPlaceReply))
	table.insert(
		connections,
		player:GetAttributeChangedSignal("juice"):Connect(function()
			wireJuice = nil
		end)
	)
	task.spawn(sweep)
	print(
		`[Juice] ready (SettlementToast / SalePop / build-up, juice={if enabledNow()
			then "on"
			else "off"})`
	)
end

--- Run the build-up on one slab's model. Public so the FTUE controller can take over the moment
--- (§9 step 3): assign `controller.onBuildUp = Juice.buildUp`.
function api.buildUp(slabId: string): ()
	if not enabledNow() then
		counts.suppressed += 1
		return
	end
	task.spawn(function()
		local model = awaitModel(slabId, MODEL_WAIT_SECONDS)
		if model == nil then
			counts.suppressed += 1
			return
		end
		counts.buildUps += 1
		local anchor = anchorOf(model)
		if anchor ~= nil then
			playSound(TOKENS.sounds.buildUp, anchor)
		end
		riseModel(model, TOKENS.buildUpSeconds, TOKENS.buildUpDropStuds)
		dustPuff(model)
	end)
end

function api.toast(payload: unknown): ()
	onSettlementToast(payload)
end

function api.pops(payload: unknown): ()
	onSalePop(payload)
end

function api.setEnabled(value: boolean): ()
	enabledOverride = value
end

function api.isEnabled(): boolean
	return enabledNow()
end

function api.stats(): Stats
	return {
		enabled = enabledNow(),
		toasts = counts.toasts,
		suppressed = counts.suppressed,
		pops = counts.pops,
		buildUps = counts.buildUps,
		activePops = #activePops,
		activeToasts = #activeToasts,
	}
end

--- Tear everything down (QA/settings, and the honest way to stop drawing).
function api.stop(): ()
	stopped = true
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	for _, record in activePops do
		dropPop(record)
	end
	table.clear(activePops)
	for _, record in activeToasts do
		if record.card.Parent ~= nil then
			record.card:Destroy()
		end
	end
	table.clear(activeToasts)
	local gui = screenGui
	if gui ~= nil and gui.Parent ~= nil then
		gui:Destroy()
	end
	screenGui = nil
	toastHost = nil
	local folder = popFolder
	if folder ~= nil and folder.Parent ~= nil then
		folder:Destroy()
	end
	popFolder = nil
	local dust = dustFolder
	if dust ~= nil and dust.Parent ~= nil then
		dust:Destroy()
	end
	dustFolder = nil
	started = false
end

local Juice = {}

Juice.Tokens = TOKENS

--- Boot the layer once (idempotent) and hand back the api it drew through.
function Juice.start(options: Options?): Api
	api.start(options)
	return api
end

--- The same api without booting: `Juice.api().buildUp(slabId)` is the FTUE hook
--- (`controller.onBuildUp = Juice.api().buildUp`).
function Juice.api(): Api
	return api
end

return Juice
