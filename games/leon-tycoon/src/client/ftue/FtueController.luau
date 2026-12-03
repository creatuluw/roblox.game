--!strict
-- src/client/ftue/FtueController.luau
-- LTY-27: the FTUE's client half (GAME_SPEC §9, ADR-012). The thin shell around FtueModel.
--
-- What it draws, per §9 beat (everything is decided by the server's FtueSync payload — this file
-- never invents a step, a slab, a price or a balance):
--   0–5 s    one advisor line through the EXISTING Hud card (FtueModel.GREETING). No popup, no scrim,
--            no button: the first thing a player sees is the city.
--   5–20 s   the HUD-edge arrow: a chevron drawn from two rectangles (no font glyph — the round-05
--            tofu lesson) pinned to the inscribed screen edge, turned by FtueModel.edgeArrow toward
--            the reserved slab the SERVER reserved, with the studs-to-go readout under it. The teal
--            light column itself is a server part (only the server may parent into the world).
--   20–40 s  the starter card: Bakery or Grocer, both FREE, with the +200 signing bonus stated. One
--            tap fires FtueRequest("place", archetypeId); the placement itself is the server's, and
--            it answers with the SAME BusinessPlaceReply the paid path fires, so the HUD, the map,
--            the chips and the cash all update through the consumers init.client already wires.
--   40–70 s  the three-lever card: accept the suggested price / hire 2 staff / auto stock-order ON.
--            Each is ONE tap on a real remote (BusinessConfigRequest / StaffRequest — the same
--            remotes the manage panel fires), and each row ticks off from the SERVER's reply, never
--            from the tap. The budget check under them is FtueModel.budgetLine over the same
--            ManageViewModel day estimate the settlement uses ("your day costs ≈ 170; you hold 700").
--   < 2 min  the ledger explainer card (settlement 06:00 real time, 3 profitable days = next permit)
--            and its "Got it" acknowledgement, which is the one event that persists tutorialDone.
--   after    nothing at all: a returning player's sync says "done" and this controller stays asleep,
--            so the M2 settlement digest owns the return prompt (§9 step 7).
--
-- WHY THE REPLIES ARE CONSUMED HERE TOO: the FTUE card has to know what the SERVER thinks the record
-- is before it can tick a lever off or quote a day cost. It listens to the same four reply remotes
-- init.client listens to (BusinessPlace/Config, Staff, CitySync) and keeps a four-field view
-- (priceMult, staff, stockAuto, cash). It changes nothing on its own.
--
-- JUICE HOOK (forward compatibility): `api.onBuildUp(slabId, archetype)` is called the moment the
-- starter shop's reply lands. It defaults to a small brass banner pulse; the Juice wave replaces it
-- by assigning `api.onBuildUp = ...` (or by passing `buildUp` in the deps table) and needs no edit to
-- this file.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Game = ReplicatedStorage:WaitForChild("Game")
local Catalog = require(Game:WaitForChild("Catalog"))
local FtueModel = require(Game:WaitForChild("FtueModel"))
local ManageViewModel = require(Game:WaitForChild("ManageViewModel"))
local Net = require(Game:WaitForChild("Net"))

local Theme = require(script.Parent.Parent:WaitForChild("ui"):WaitForChild("Theme"))

export type HudLike = {
	-- The ONE card the HUD owns (bottom centre). The FTUE's greeting + walk lines ride on it; the
	-- coach card sits ABOVE it (bottom - 186 px) so the two never overlap.
	showAdvisor: (message: string, seconds: number) -> (),
}

export type Deps = {
	-- Usually the ScreenGui the HUD is parented to.
	parent: Instance,
	hud: HudLike,
	-- Optional: replace the default build-up pulse (the Juice wave owns this later).
	buildUp: ((slabId: string, archetype: string) -> ())?,
}

export type BuildUpHook = (slabId: string, archetype: string) -> ()

export type ControllerApi = {
	-- The mutable build-up hook: assign to hand the moment to a richer animation.
	onBuildUp: BuildUpHook,
	-- The last payload the server sent, healed (nil until the first sync).
	state: () -> FtueModel.SyncPayload?,
	-- The HUD-edge arrow root, for a QA/critic screenshot check (nil before a slab is known).
	arrow: () -> GuiObject?,
	-- One line: "step=levers slab=B32:S54 studs=118 levers=price,stock cash=700".
	describe: () -> string,
	destroy: () -> (),
}

local colours = Theme.palette()
local text = Theme.Text
local space = Theme.Space
local radius = Theme.Radius
local TAP = Theme.Touch
local fonts = Theme.fonts
local FONT_LABEL = fonts.sans(Enum.FontWeight.Medium)
local FONT_STRONG = fonts.sans(Enum.FontWeight.SemiBold)
local FONT_HEADING = fonts.sans(Enum.FontWeight.Bold)
local FONT_NUMBER = fonts.mono(Enum.FontWeight.SemiBold)

-- The chevron: two bars that meet at the top, so the arrow needs no font glyph at all.
local ARROW_SIZE = 40
local ARROW_BAR_W = 7
local ARROW_BAR_H = 26
local ARROW_ROTATION = 42
-- Screen-edge inset so the arrow never sits under a notch or off screen.
local ARROW_INSET = 64
-- The beacon column is 20 studs tall; the arrow aims at a readable point part-way up it.
local SLAB_ARROW_HEIGHT = 8
-- How often the studs-to-go readout is recomputed (the arrow itself follows every frame).
local DISTANCE_TICK_SECONDS = 0.2
-- Advisor card lifetimes for the FTUE's two lines (one line, then out of the way).
local GREETING_SECONDS = 5
local WALK_SECONDS = 9
-- Per-tap throttle: the same click floor the rest of the client UI uses.
local TAP_MIN_INTERVAL = 0.5
-- Ledger acknowledgement retries (the server admits it only once the §9 floor has elapsed).
local ACK_RETRIES = 10
local ACK_RETRY_SECONDS = 2

-- ── small instance helpers (same idioms as Hud/ManagePanel, no shared import) ────────────────

local function round(parent: Instance, pixels: number): ()
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, pixels)
	corner.Parent = parent
end

local function outline(parent: Instance, colour: Color3, thickness: number): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = colour
	stroke.Thickness = thickness
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = parent
	return stroke
end

local function label(
	parent: Instance,
	name: string,
	body: string,
	size: number,
	colour: Color3,
	font: Font,
	wrapped: boolean?
): TextLabel
	local created = Instance.new("TextLabel")
	created.Name = name
	created.BackgroundTransparency = 1
	created.BorderSizePixel = 0
	created.Text = body
	created.TextSize = size
	created.TextColor3 = colour
	created.FontFace = font
	created.TextWrapped = if wrapped == nil then true else wrapped
	created.TextXAlignment = Enum.TextXAlignment.Left
	created.Size = UDim2.fromScale(1, 0)
	created.AutomaticSize = Enum.AutomaticSize.Y
	created.ZIndex = 21
	created.Parent = parent
	return created
end

--- One 56 px one-tap row: the whole row is the hit area (§8 touch minimum), never a small icon.
local function tapRow(parent: Instance, name: string, body: string, order: number): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.Text = ""
	button.AutoButtonColor = true
	button.BackgroundColor3 = colours.cream
	button.BorderSizePixel = 0
	button.Size = UDim2.new(1, 0, 0, TAP + 10)
	button.LayoutOrder = order
	button.ZIndex = 21
	button.Selectable = true
	button.Parent = parent
	round(button, radius.chip)
	outline(button, colours.brass, 2)
	local row = label(button, "Text", body, text.body, colours.ink, FONT_STRONG, false)
	row.TextXAlignment = Enum.TextXAlignment.Left
	row.TextTruncate = Enum.TextTruncate.AtEnd
	row.AnchorPoint = Vector2.new(0, 0.5)
	row.Position = UDim2.new(0, space.md, 0.5, 0)
	row.Size = UDim2.new(1, -(space.md * 2 + 46), 0, text.body + 6)
	row.AutomaticSize = Enum.AutomaticSize.None
	row.ZIndex = 22
	return button
end

export type ControllerModule = {
	start: (deps: Deps) -> ControllerApi,
}

local FtueController: ControllerModule = {} :: ControllerModule

--- Start the FTUE client controller. One call; it owns its own layers, remotes and loop.
function FtueController.start(deps: Deps): ControllerApi
	local player = Players.LocalPlayer
	local hud = deps.hud

	-- The last payload the server sent (nil until FtueSync arrives: nothing is rendered from a guess).
	local state: FtueModel.SyncPayload? = nil
	-- The four fields the card needs from the server's own record (filled from replies only).
	local recordSlab: string? = nil
	local recordArchetype: string? = nil
	local recordPriceMult = 1
	local recordStockAuto = true
	local recordStaff = 0
	local cash = 0
	local lastTapAt = 0

	-- ── the arrow layer (§9 step 2) ──
	local arrowLayer = Instance.new("Frame")
	arrowLayer.Name = "FtueArrowLayer"
	arrowLayer.BackgroundTransparency = 1
	arrowLayer.BorderSizePixel = 0
	arrowLayer.Size = UDim2.fromScale(1, 1)
	arrowLayer.ZIndex = 20
	arrowLayer.Visible = false
	arrowLayer.Parent = deps.parent

	local arrowRoot = Instance.new("Frame")
	arrowRoot.Name = "FtueArrow"
	arrowRoot.BackgroundTransparency = 1
	arrowRoot.BorderSizePixel = 0
	arrowRoot.AnchorPoint = Vector2.new(0.5, 0.5)
	arrowRoot.Size = UDim2.fromOffset(ARROW_SIZE, ARROW_SIZE)
	arrowRoot.ZIndex = 21
	arrowRoot.Parent = arrowLayer

	local function bar(name: string, xScale: number, rotation: number): Frame
		local stroke = Instance.new("Frame")
		stroke.Name = name
		stroke.BackgroundColor3 = colours.canal
		stroke.BorderSizePixel = 0
		stroke.AnchorPoint = Vector2.new(0.5, 0.5)
		stroke.Position = UDim2.fromScale(xScale, 0.5)
		stroke.Size = UDim2.fromOffset(ARROW_BAR_W, ARROW_BAR_H)
		stroke.Rotation = rotation
		stroke.ZIndex = 22
		stroke.Parent = arrowRoot
		round(stroke, 3)
		outline(stroke, colours.cream, 1)
		return stroke
	end

	-- Two bars meet at the top: a chevron. No "▲" code point anywhere (§8 tofu lesson).
	bar("Left", 0.32, ARROW_ROTATION)
	bar("Right", 0.68, -ARROW_ROTATION)

	local arrowLabel = Instance.new("TextLabel")
	arrowLabel.Name = "FtueArrowDistance"
	arrowLabel.BackgroundTransparency = 1
	arrowLabel.BorderSizePixel = 0
	arrowLabel.AnchorPoint = Vector2.new(0.5, 0)
	arrowLabel.Size = UDim2.fromOffset(160, 24)
	arrowLabel.Text = ""
	arrowLabel.TextSize = text.chip
	arrowLabel.FontFace = FONT_NUMBER
	arrowLabel.TextColor3 = colours.cream
	arrowLabel.TextStrokeColor3 = colours.asphalt
	arrowLabel.TextStrokeTransparency = 0.2
	arrowLabel.ZIndex = 21
	arrowLabel.Parent = arrowLayer

	-- ── the coach card (§9 steps 3-5) ──
	local coachLayer = Instance.new("Frame")
	coachLayer.Name = "FtueCoachLayer"
	coachLayer.BackgroundTransparency = 1
	coachLayer.BorderSizePixel = 0
	coachLayer.Size = UDim2.fromScale(1, 1)
	coachLayer.ZIndex = 18
	coachLayer.Parent = deps.parent

	local coachCard = Instance.new("Frame")
	coachCard.Name = "FtueCoachCard"
	coachCard.BackgroundColor3 = colours.cream
	coachCard.BorderSizePixel = 0
	-- A BOTTOM SHEET, not a floating dialog: anchored 12 px above the bottom edge and growing
	-- upwards, so the tallest card (the three levers, ~300 px) still fits a 390 px-tall landscape
	-- phone without clipping its first row off the top of the screen (§8 mobile-first, LTY-27-AC2).
	-- It paints over the HUD's advisor card while it is up (ZIndex 19 vs the HUD's 8), which is
	-- intentional: the coach card carries the same budget line in its own frame.
	coachCard.AnchorPoint = Vector2.new(0.5, 1)
	coachCard.Position = UDim2.new(0.5, 0, 1, -12)
	coachCard.Size = UDim2.new(1, -32, 0, 0)
	coachCard.AutomaticSize = Enum.AutomaticSize.Y
	coachCard.Visible = false
	coachCard.ZIndex = 19
	coachCard.Parent = coachLayer
	round(coachCard, radius.card)
	-- The colour cue is a STROKE, not a stripe child: coachCard carries a UIListLayout, and a layout
	-- row-ifies every GuiObject child — an absolutely positioned stripe would be pushed into the
	-- column. Teal marks the starter beats, brick marks the ledger lesson.
	local cardStroke = outline(coachCard, colours.canal, 3)

	local widthCap = Instance.new("UISizeConstraint")
	widthCap.Name = "MaxWidth"
	widthCap.MaxSize = Vector2.new(360, 100000)
	widthCap.Parent = coachCard

	local cardPadding = Instance.new("UIPadding")
	cardPadding.PaddingTop = UDim.new(0, space.lg)
	cardPadding.PaddingBottom = UDim.new(0, space.lg)
	cardPadding.PaddingLeft = UDim.new(0, space.lg)
	cardPadding.PaddingRight = UDim.new(0, space.lg)
	cardPadding.Parent = coachCard

	local cardList = Instance.new("UIListLayout")
	cardList.Name = "Rows"
	cardList.FillDirection = Enum.FillDirection.Vertical
	cardList.SortOrder = Enum.SortOrder.LayoutOrder
	cardList.Padding = UDim.new(0, space.sm)
	cardList.Parent = coachCard

	--- Lever row tags, so a reply can tick a lever off WITHOUT rebuilding the card under a finger.
	local leverTags: { [string]: TextLabel } = {}
	-- Forward declarations: the renderers call each other, and the reply consumers call the API
	-- table that is assembled at the end of this function.
	local hideCards: () -> ()
	local api: ControllerApi

	local function clearCard(): ()
		leverTags = {}
		for _, child in coachCard:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
	end

	-- ── what the server says the record is (never a local guess) ──

	--- The archetype row for the placed business, or nil before the placement reply lands.
	local function archetypeRow(): Catalog.Archetype?
		local id = recordArchetype
		if id == nil then
			return nil
		end
		return Catalog.get(id)
	end

	local function leversNow(): FtueModel.Levers
		local archetype = archetypeRow()
		return FtueModel.leversSatisfied({
			priceMult = recordPriceMult,
			staff = recordStaff,
			stockAuto = recordStockAuto,
			staffSlots = if archetype ~= nil then archetype.staffSlots else nil,
		})
	end

	--- The full-stock day cost, computed with the SAME estimate the manage panel and the advisor use
	--- (stock + wages + utilities — rent is a share of revenue, not a fixed bill).
	local function dayCost(): number
		local archetype = archetypeRow()
		if archetype == nil then
			return 0
		end
		local estimate = ManageViewModel.estimateDay(archetype, {
			slabId = if recordSlab ~= nil then recordSlab else "",
			archetype = if recordArchetype ~= nil then recordArchetype else archetype.id,
			priceMult = recordPriceMult,
			stockAuto = recordStockAuto,
			quality = 1,
			staff = recordStaff,
			manager = false,
		})
		if estimate == nil then
			return 0
		end
		return estimate.stock + estimate.wages + estimate.utilities
	end

	-- ── the coach card renderers ──

	local function heading(body: string, order: number): TextLabel
		local created = label(coachCard, "Heading", body, text.heading, colours.ink, FONT_HEADING)
		created.LayoutOrder = order
		return created
	end

	local function line(body: string, colour: Color3, size: number, order: number): TextLabel
		local created = label(coachCard, "Line", body, size, colour, FONT_LABEL)
		created.LayoutOrder = order
		return created
	end

	--- §9 step 3: the starter card. Two 56 px choices, the bonus stated, nothing else.
	local function showStarterCard(payload: FtueModel.SyncPayload): ()
		clearCard()
		cardStroke.Color = colours.canal
		coachCard.Visible = true
		heading("Pick your first shop", 1)
		line(
			`Free to build, plus a {FtueModel.money(payload.bonus)} signing bonus on top`,
			colours.brass,
			text.chip,
			2
		)
		local order = 3
		for _, card in FtueModel.STARTER_CARDS do
			local archetype = Catalog.get(card.id)
			local title = if archetype ~= nil then archetype.name else card.id
			local row = tapRow(coachCard, `Starter{card.id}`, `${title} - {card.blurb}`, order)
			row.Activated:Connect(function()
				if os.clock() - lastTapAt < TAP_MIN_INTERVAL then
					return
				end
				lastTapAt = os.clock()
				-- One tap, the real request. The server validates the card, the slab and the wallet.
				Net.remote("FtueRequest"):FireServer(FtueModel.REQUEST.place, card.id)
				hideCards()
				hud.showAdvisor(`Building your {title}...`, WALK_SECONDS)
				print(`[FTUE] starter card tapped: {card.id}`)
			end)
			order += 1
		end
	end

	--- §9 step 4: the three levers, one tap each, ticked off from the SERVER's replies.
	local function showLeverCard(payload: FtueModel.SyncPayload): ()
		clearCard()
		cardStroke.Color = colours.canal
		coachCard.Visible = true
		heading("Three one-tap levers", 1)
		local levers = leversNow()
		local lines = FtueModel.leverLines(levers, payload.staffTarget)
		local order = 2
		for _, row in lines do
			local button = tapRow(coachCard, `Lever{row.id}`, row.text, order)
			local tag = label(button, "Tag", "OK", text.chip, colours.park, FONT_NUMBER, false)
			tag.AnchorPoint = Vector2.new(1, 0.5)
			tag.Position = UDim2.new(1, -space.md, 0.5, 0)
			tag.Size = UDim2.fromOffset(46, text.chip + 6)
			tag.TextXAlignment = Enum.TextXAlignment.Right
			tag.AutomaticSize = Enum.AutomaticSize.None
			tag.ZIndex = 22
			tag.Text = if row.done then "OK" else "TAP"
			tag.TextColor3 = if row.done then colours.park else colours.slate
			leverTags[row.id] = tag
			button.Activated:Connect(function()
				if os.clock() - lastTapAt < TAP_MIN_INTERVAL then
					return
				end
				lastTapAt = os.clock()
				local slabId = recordSlab or payload.slabId
				if slabId == nil then
					return
				end
				if row.id == "price" then
					-- The suggested price is multiplier 1 (the record's own default): one tap re-asserts
					-- it through the real config remote.
					Net.remote("BusinessConfigRequest"):FireServer(slabId, "priceMult", 1)
				elseif row.id == "staff" then
					Net.remote("StaffRequest"):FireServer(slabId, "hire", payload.staffTarget)
				else
					Net.remote("BusinessConfigRequest"):FireServer(slabId, "stockAuto", true)
				end
				print(`[FTUE] lever tapped: {row.id} on {slabId}`)
			end)
			order += 1
		end
		-- The cost check line: the §9 sentence, over the same estimate the settlement charges.
		local budget = line(FtueModel.budgetLine(dayCost(), cash), colours.brass, text.chip, order)
		budget.FontFace = FONT_NUMBER
	end

	--- §9 step 5: the ledger explainer. Its "Got it" is the one event that persists tutorialDone.
	local function ackDone(): ()
		local request = Net.remote("FtueRequest")
		task.spawn(function()
			for _ = 1, ACK_RETRIES do
				request:FireServer(FtueModel.REQUEST.step, "done")
				task.wait(ACK_RETRY_SECONDS)
				local current = state
				if current == nil or current.step == "done" then
					return
				end
			end
		end)
	end

	local function showLedgerCard(payload: FtueModel.SyncPayload): ()
		clearCard()
		cardStroke.Color = colours.brick
		coachCard.Visible = true
		local card = FtueModel.ledgerCard(payload.settlementHour, payload.permitDays)
		heading(card.title, 1)
		line(card.line1, colours.slate, text.chip, 2)
		line(card.line2, colours.brass, text.body, 3)
		local button = tapRow(coachCard, "LedgerGotIt", card.cta, 4)
		button.BackgroundColor3 = colours.brass
		button.Activated:Connect(function()
			print("[FTUE] ledger acknowledged")
			ackDone()
		end)
	end

	function hideCards(): ()
		coachCard.Visible = false
		clearCard()
	end

	-- ── the build-up hook (§9 step 3: "placed free with build-up animation") ─────────────────

	--- The default build-up: a brass banner that punches in and fades. Deliberately small and
	--- replaceable — the Juice wave owns the real celebration and only has to assign `api.onBuildUp`.
	local function defaultBuildUp(slabId: string, archetype: string): ()
		local row = Catalog.get(archetype)
		local name = if row ~= nil then row.name else archetype
		local banner = Instance.new("TextLabel")
		banner.Name = "FtueBuildUp"
		banner.BackgroundColor3 = colours.brass
		banner.BorderSizePixel = 0
		banner.AnchorPoint = Vector2.new(0.5, 0.5)
		banner.Position = UDim2.fromScale(0.5, 0.34)
		banner.Size = UDim2.fromOffset(260, 64)
		banner.Text = `{name} is open`
		banner.TextSize = text.heading
		banner.FontFace = FONT_HEADING
		banner.TextColor3 = colours.ink
		banner.TextTransparency = 1
		banner.BackgroundTransparency = 0.1
		banner.ZIndex = 30
		banner.Parent = coachLayer
		round(banner, radius.card)
		outline(banner, colours.ink, 2)
		local tweenService = game:GetService("TweenService")
		banner.Size = UDim2.fromOffset(80, 30)
		tweenService
			:Create(banner, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				Size = UDim2.fromOffset(260, 64),
				TextTransparency = 0,
			})
			:Play()
		task.delay(1.6, function()
			local fade = tweenService:Create(banner, TweenInfo.new(0.4), {
				TextTransparency = 1,
				BackgroundTransparency = 1,
			})
			fade:Play()
			fade.Completed:Wait()
			banner:Destroy()
		end)
		print(`[FTUE] build-up on {slabId} ({name}) - the Juice wave can take this over`)
	end

	-- ── the arrow loop (§9 step 2) ─────────────────────────────────────────────────────────

	--- The world point the arrow points at (the slab centre, at a readable height), or nil.
	local function targetPosition(): Vector3?
		local current = state
		if current == nil then
			return nil
		end
		local x = current.x
		local z = current.z
		if x == nil or z == nil then
			return nil
		end
		return Vector3.new(x, SLAB_ARROW_HEIGHT, z)
	end

	--- True while the beacon beat is live (the arrow is the walk + the card, then it is done).
	local function arrowStep(): boolean
		local current = state
		if current == nil then
			return false
		end
		return current.step == "walk" or current.step == "place"
	end

	local function updateArrow(): ()
		local current = state
		local target = targetPosition()
		local camera = Workspace.CurrentCamera
		if current == nil or target == nil or camera == nil or not arrowStep() then
			arrowLayer.Visible = false
			return
		end
		arrowLayer.Visible = true
		local viewport = camera.ViewportSize
		local centreX = viewport.X / 2
		local centreY = viewport.Y / 2
		local point = camera:WorldToViewportPoint(target)
		local dx = point.X - centreX
		local dy = point.Y - centreY
		if point.Z < 0 then
			-- Behind the camera: the projection mirrors, so point the player the long way round.
			dx = -dx
			dy = -dy
		end
		local arrow = FtueModel.edgeArrow(dx, dy, centreX, centreY, ARROW_INSET)
		arrowRoot.Position = UDim2.fromOffset(centreX + arrow.x, centreY + arrow.y)
		arrowRoot.Rotation = arrow.angle
		arrowLabel.Position =
			UDim2.fromOffset(centreX + arrow.x, centreY + arrow.y + ARROW_SIZE / 2 + 4)
	end

	--- Studs to go, from the player's own character (the server's number is the fallback).
	local function updateDistance(): ()
		local current = state
		if current == nil or current.x == nil or current.z == nil then
			arrowLabel.Text = ""
			return
		end
		local studs = current.walkStuds
		local character = player.Character
		local root = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
		if root ~= nil and root:IsA("BasePart") then
			local position = (root :: BasePart).Position
			studs =
				FtueModel.distance(position.X, position.Z, current.x :: number, current.z :: number)
		end
		arrowLabel.Text = `${FtueModel.money(math.floor(studs + 0.5))} studs`
	end

	-- ── the server's payload + the replies the card ticks off ─────────────────────────────────

	--- Repaint the lever tags from the record the SERVER last confirmed (no local optimism).
	local function paintLevers(): ()
		local levers = leversNow()
		local map: { [string]: boolean } = {
			price = levers.price,
			staff = levers.staff,
			stock = levers.stock,
		}
		for id, tag in leverTags do
			local done = map[id] == true
			tag.Text = if done then "OK" else "TAP"
			tag.TextColor3 = if done then colours.park else colours.slate
		end
	end

	--- Re-render the budget line in place (the day cost moves with every hire / config reply).
	local function paintBudget(): ()
		local current = state
		if current == nil or current.step ~= "levers" then
			return
		end
		for _, child in coachCard:GetChildren() do
			if child:IsA("TextLabel") and child.Name == "Line" then
				child.Text = FtueModel.budgetLine(dayCost(), cash)
			end
		end
	end

	--- One payload, one render. The step switch is the whole UI: nothing else decides what shows.
	local function apply(raw: unknown): ()
		local payload = FtueModel.decodeSync(raw)
		state = payload
		cash = payload.cash
		if payload.slabId ~= nil then
			recordSlab = payload.slabId
		end
		if payload.archetype ~= nil then
			recordArchetype = payload.archetype
		end
		if payload.reason ~= "" then
			print(`[FTUE] sync step={payload.step} reason={payload.reason}`)
		end
		if payload.step == "greet" then
			hideCards()
			hud.showAdvisor(FtueModel.GREETING, GREETING_SECONDS)
		elseif payload.step == "walk" then
			hideCards()
			hud.showAdvisor(FtueModel.walkLine(payload.walkStuds), WALK_SECONDS)
		elseif payload.step == "place" then
			showStarterCard(payload)
		elseif payload.step == "levers" then
			showLeverCard(payload)
		elseif payload.step == "ledger" then
			showLedgerCard(payload)
		else
			hideCards()
			if payload.tutorialDone then
				print("[FTUE] tutorial complete - the settlement digest owns the return prompt")
			end
		end
		updateArrow()
		updateDistance()
	end

	--- BusinessPlaceReply: the starter shop exists. The build-up hook fires here.
	local function onPlaceReply(raw: unknown): ()
		if type(raw) ~= "table" then
			return
		end
		local body = raw :: { [string]: unknown }
		if body.ok ~= true then
			return
		end
		local slabId = body.slabId
		local archetype = body.archetype
		local balance = body.cash
		if type(slabId) == "string" then
			recordSlab = slabId
		end
		if type(archetype) == "string" then
			recordArchetype = archetype
		end
		if type(balance) == "number" then
			cash = balance :: number
		end
		-- ADR-012 starter record: suggested price, auto stock-order ON, and the player alone behind
		-- the counter until §9's hire lever is tapped.
		recordPriceMult = 1
		recordStockAuto = true
		recordStaff = 0
		local placedSlab = recordSlab
		local placedArchetype = recordArchetype
		if placedSlab ~= nil and placedArchetype ~= nil then
			api.onBuildUp(placedSlab, placedArchetype)
		end
	end

	--- BusinessConfigReply: price / quality / auto-stock, and the balance.
	local function onConfigReply(raw: unknown): ()
		if type(raw) ~= "table" then
			return
		end
		local body = raw :: { [string]: unknown }
		if body.ok ~= true then
			return
		end
		local mult = body.priceMult
		local auto = body.stockAuto
		local balance = body.cash
		if type(mult) == "number" then
			recordPriceMult = mult :: number
		end
		if type(auto) == "boolean" then
			recordStockAuto = auto :: boolean
		end
		if type(balance) == "number" then
			cash = balance :: number
		end
		paintLevers()
		paintBudget()
	end

	--- StaffReply: the hire count (this payload carries no cash — the HUD's own gap, documented).
	local function onStaffReply(raw: unknown): ()
		if type(raw) ~= "table" then
			return
		end
		local body = raw :: { [string]: unknown }
		if body.ok ~= true then
			return
		end
		local staff = body.staff
		if type(staff) == "number" then
			recordStaff = staff :: number
		end
		paintLevers()
		paintBudget()
	end

	--- CitySync: the balance (and nothing else that concerns the FTUE).
	local function onCitySync(raw: unknown): ()
		if type(raw) ~= "table" then
			return
		end
		local body = raw :: { [string]: unknown }
		local balance = body.cash
		if type(balance) == "number" then
			cash = balance :: number
			paintBudget()
		end
	end

	-- The ONE remote this file owns, plus the four reply streams it READS (never writes) so the card
	-- can tick a lever off and quote a day cost from the server's own numbers.
	local syncEvent = Net.remote("FtueSync")
	local connections: { RBXScriptConnection } = {
		syncEvent.OnClientEvent:Connect(apply),
		Net.remote("BusinessPlaceReply").OnClientEvent:Connect(onPlaceReply),
		Net.remote("BusinessConfigReply").OnClientEvent:Connect(onConfigReply),
		Net.remote("StaffReply").OnClientEvent:Connect(onStaffReply),
		Net.remote("CitySync").OnClientEvent:Connect(onCitySync),
	}

	-- ── loops ──────────────────────────────────────────────────────────────────────────────

	-- The arrow follows the camera every frame (a turned camera must turn the chevron with it).
	table.insert(
		connections,
		RunService.RenderStepped:Connect(function()
			updateArrow()
		end)
	)
	task.spawn(function()
		while coachLayer.Parent ~= nil do
			updateDistance()
			task.wait(DISTANCE_TICK_SECONDS)
		end
	end)

	-- ── the API ────────────────────────────────────────────────────────────────────────────

	local function describe(): string
		local current = state
		if current == nil then
			return "step=- slab=- studs=0 cash=0 levers=-"
		end
		local levers = leversNow()
		local done: { string } = {}
		if levers.price then
			table.insert(done, "price")
		end
		if levers.staff then
			table.insert(done, "staff")
		end
		if levers.stock then
			table.insert(done, "stock")
		end
		local leverText = if #done > 0 then table.concat(done, ",") else "-"
		local slabText = if current.slabId ~= nil then current.slabId :: string else "-"
		local parts = {
			`step={current.step}`,
			`slab={slabText}`,
			`studs={current.walkStuds}`,
			`cash={current.cash}`,
			`levers={leverText}`,
		}
		return table.concat(parts, " ")
	end

	api = {
		-- Juice wave: assign `controller.onBuildUp = fn` and the pulse below stops firing.
		onBuildUp = if deps.buildUp ~= nil then deps.buildUp :: BuildUpHook else defaultBuildUp,
		state = function(): FtueModel.SyncPayload?
			return state
		end,
		arrow = function(): GuiObject?
			return arrowRoot
		end,
		describe = describe,
		destroy = function(): ()
			for _, connection in connections do
				connection:Disconnect()
			end
			arrowLayer:Destroy()
			coachLayer:Destroy()
			state = nil
		end,
	}

	print(`[FTUE] controller ready ({describe()})`)
	return api
end

return FtueController
