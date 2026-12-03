--!strict
-- src/client/ui/CosmeticsPanel.luau
-- LTY-29 client half: the Cosmetics screen (GAME_SPEC §8 "Screens: ... Cosmetics (equip/owned)",
-- §10 Monetization). THE THIN VIEW — it paints what the server says and asks for changes; it never
-- grants, never equips locally and never trusts its own copy of the owned set.
--
-- Protocol (protocols live in src/server/systems/CosmeticsSystem.luau):
--   * CosmeticEquipRequest(itemId)                      client -> server, one tap,
--   * CosmeticSync({ok, reason?, itemId?, action?, owned, equipped, repairs?})  server -> client,
--     fired on join and after EVERY attempt, refusals included.
-- The panel keeps `state` = the last healed CosmeticSync (src/shared/CosmeticsLogic.decodeSync, which
-- drops unknown ids and any equipped item that is not owned) and repaints from it. A forged or
-- truncated payload therefore paints "nothing equipped" instead of a look the player does not have.
--
-- OWNERSHIP COMES FROM THE SERVER ONLY. A row whose item is not owned renders a disabled "Locked"
-- button, and the panel does not even send the request — but the server re-validates anyway, so the
-- disabled state is a courtesy, not the gate (AGENTS.md: never trust the client).
--
-- WHAT IS NOT BUILT YET (honest gaps, §10 / M4): the PURCHASE. Products.luau carries the §10 ids as
-- placeholders (0) until the user creates them in the Creator Dashboard, so the panel shows a price
-- and a "not owned yet" state instead of a Robux prompt. When ids land, the row becomes a
-- MarketplaceService prompt (`PromptGamePassPurchase` / `PromptProductPurchase`) and the receipt
-- handler in CosmeticsSystem grants through CosmeticsLogic.grantReceipt — nothing here changes.
--
-- THE BALLOON FOLLOWER (the one cosmetic with a live client render) also lives in this file, because
-- it is the only follower and a second module for two parts would be ceremony: `tickFollower` runs on
-- Heartbeat, reads the SERVER-written player attribute `followerBalloon` (never the panel's own state
-- alone), and builds a client-only brass balloon above the head. Client-only by construction: the
-- parts never replicate, so no other player sees them and nothing server-side can collide with them.
--
-- Mobile-first (§8): 94% x 90% card clamped 300x360 .. 520x720, every button 56 px (Theme.Touch), no
-- text below 18 px (Theme.Text.min), closed by one tap on the scrim, the 56 px X, Escape or gamepad B.
-- It is opened from the "Cosmetics" row SettingsPanel adds under its camera section — that row is the
-- only coupling between the two panels.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Game = ReplicatedStorage:WaitForChild("Game")
local CosmeticsLogic = require(Game:WaitForChild("CosmeticsLogic"))
local Net = require(Game:WaitForChild("Net"))
local Theme = require(script.Parent.Theme)

local colours = Theme.palette()
local text = Theme.Text
local space = Theme.Space
local radius = Theme.Radius
local TAP = Theme.Touch

local fonts = Theme.fonts
local FONT_LABEL = fonts.sans(Enum.FontWeight.Medium)
local FONT_HEADING = fonts.sans(Enum.FontWeight.SemiBold)
local FONT_STRONG = fonts.sans(Enum.FontWeight.Bold)
local FONT_NUMBER = fonts.mono(Enum.FontWeight.SemiBold)

local SCREEN_PADDING = 16
local HEADER_H = 92
local NOTICE_H = 46
local ROW_H = 108
local NAME_H = 44
local BUTTON_W = 120
-- One client-side click throttle (the same 0.5 s the other panels use): the server ALSO rate-limits.
local TAP_COOLDOWN_SECONDS = 0.5

-- Follower geometry: a balloon ~4 studs over the head, a taut vertical string down to the shoulders.
local FOLLOWER_NAME = "LeonTycoonBalloon"
local BALLOON_DIAMETER = 2.2
local BALLOON_HEIGHT = 4.2
local BALLOON_BOB = 0.16
local STRING_LENGTH = 2.6
local STRING_THICKNESS = 0.12
local BOB_HZ = 1.6
-- The server writes this on the player (CosmeticsLogic.playerTags); it is the follower's truth.
local FOLLOWER_ATTRIBUTE = "followerBalloon"
local FOLLOWER_ITEM = "balloon"

export type Deps = {
	-- Where the scrim + card are parented (the client's ScreenGui).
	parent: Instance,
	-- Optional: an already-resolved equip remote (defaults to CosmeticEquipRequest).
	requestRemote: RemoteEvent?,
	-- Optional: an already-resolved sync remote (defaults to CosmeticSync).
	syncRemote: RemoteEvent?,
}

export type PanelApi = {
	-- The full-screen scrim (a TextButton: a tap on the backdrop closes the panel).
	frame: TextButton,
	open: () -> (),
	close: () -> (),
	toggle: () -> (),
	isOpen: () -> boolean,
	-- Decode + store + repaint one CosmeticSync payload. Also the QA seam: call it by hand with a
	-- hand-built payload to paint a state without a server.
	apply: (payload: unknown) -> boolean,
	-- Re-read the stored state and repaint (after a settings change, a resolution change, ...).
	refresh: () -> (),
	-- Ask the server for one equip (rate-limited locally, re-validated remotely). False = not sent.
	request: (itemId: string) -> boolean,
	-- "4/7 owned | skin brick-timber" — the one-line evidence a playtest can print.
	describe: () -> string,
	--- QA hook (round-08): open through the STYLE row's own path and return the evidence line the
	--- `Cosmetics.open` client relay prints, so "the screen was open" is a log fact.
	qaOpen: () -> string,
}

-- ── Instance helpers (the same recipe the other panels use, so the cards match) ──────────────

local function round(instance: GuiObject, pixels: number): ()
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, pixels)
	corner.Parent = instance
end

local function outline(
	instance: GuiObject,
	colour: Color3,
	thickness: number,
	transparency: number?
)
	local stroke = Instance.new("UIStroke")
	stroke.Color = colour
	stroke.Thickness = thickness
	stroke.Transparency = transparency or 0
	stroke.Parent = instance
end

local function pad(instance: GuiObject, pixels: number): ()
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, pixels)
	padding.PaddingBottom = UDim.new(0, pixels)
	padding.PaddingLeft = UDim.new(0, pixels)
	padding.PaddingRight = UDim.new(0, pixels)
	padding.Parent = instance
end

local function stack(instance: GuiObject, gap: number): ()
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Vertical
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, gap)
	list.Parent = instance
end

local function makeLabel(
	parent: Instance,
	name: string,
	value: string,
	size: number,
	colour: Color3,
	order: number,
	height: number
): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Text = value
	label.TextSize = size
	label.FontFace = FONT_LABEL
	label.TextColor3 = colour
	label.BackgroundTransparency = 1
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.Size = UDim2.new(1, 0, 0, height)
	label.LayoutOrder = order
	label.Parent = parent
	return label
end

--- A section card with a heading row: one per §10 category.
local function makeSection(parent: Instance, name: string, order: number, heading: string): Frame
	local section = Instance.new("Frame")
	section.Name = name
	section.BackgroundColor3 = colours.cream:Lerp(colours.slate, 0.07)
	section.BorderSizePixel = 0
	section.Size = UDim2.fromScale(1, 0)
	section.AutomaticSize = Enum.AutomaticSize.Y
	section.LayoutOrder = order
	section.Parent = parent
	round(section, radius.card)
	outline(section, colours.slate, 1, 0.65)
	pad(section, space.md)
	stack(section, space.sm)

	local title = makeLabel(section, "Heading", heading, text.chip, colours.slate, 0, 20)
	title.FontFace = FONT_HEADING
	return section
end

--- Status chip colour: green equipped, brass owned, slate locked. The WORD carries the state too,
--- so the chip never relies on colour alone (§8).
local function statusColour(status: CosmeticsLogic.Status): Color3
	if status == "equipped" then
		return colours.park
	elseif status == "owned" then
		return colours.brass
	end
	return colours.slate
end

type Row = {
	item: CosmeticsLogic.Item,
	name: TextLabel,
	chip: TextLabel,
	note: TextLabel,
	button: TextButton,
}

local CosmeticsPanel = {}

--- The panel currently built in this client, set by build(). The QA relay (src/client/init.client.luau)
--- resolves it here because SettingsPanel owns the only instance and the relay has no other handle.
CosmeticsPanel.current = nil :: PanelApi?

--- Point the registry at the instance the owner actually built, and hand that same instance back.
--- ROUND-09: the back-close binding (InputMap), the QA relay (`Cosmetics.open`) and SettingsPanel's
--- STYLE row MUST name the same screen. Round-08 reproduced "QA open=true, Back handled=false, scrim
--- still Visible" - the signature of the relay opening one instance while the binding watched another.
--- Every caller now goes through this one claim, and `build` refuses to make a second instance, so
--- the divergence is impossible rather than merely unlikely.
function CosmeticsPanel.claim(panel: PanelApi): PanelApi
	local existing = CosmeticsPanel.current
	if existing ~= nil and existing ~= panel then
		warn(
			"[cosmetics] claim replaced a different panel instance - one screen only, the binding follows"
		)
	end
	CosmeticsPanel.current = panel
	return panel
end

--- Build the (hidden) panel into `deps.parent`. Returns the API plus one row per §10 item.
---
--- ROUND-09: idempotent. A second build returns the instance that already exists instead of
--- parenting a second scrim, so `CosmeticsPanel.current == settingsPanel.cosmetics` holds by
--- construction (and a duplicated build in a future bootstrap cannot resurrect the round-08 bug).
function CosmeticsPanel.build(deps: Deps): PanelApi
	local existing = CosmeticsPanel.current
	if existing ~= nil then
		print("[cosmetics] build called twice - returning the single existing instance")
		return existing
	end
	local api = {} :: PanelApi
	-- Claimed HERE, not at the end of build: the bootstrap's STYLE row, the QA relay and the InputMap
	-- binding all read the registry, and none of them may ever see a half-built panel as "no panel".
	CosmeticsPanel.current = api
	local player = Players.LocalPlayer
	local rows: { Row } = {}
	local state: CosmeticsLogic.SyncState = { ok = true, owned = {}, equipped = {} }
	local lastTapAt = 0

	local equipRemote = deps.requestRemote or Net.remote("CosmeticEquipRequest")
	local syncRemote = deps.syncRemote or Net.remote("CosmeticSync")

	-- ── Scrim + card ────────────────────────────────────────────────────────────────────────
	local scrim = Instance.new("TextButton")
	scrim.Name = "CosmeticsScrim"
	scrim.Text = ""
	scrim.AutoButtonColor = false
	scrim.BackgroundColor3 = colours.ink
	scrim.BackgroundTransparency = 0.45
	scrim.BorderSizePixel = 0
	scrim.Size = UDim2.fromScale(1, 1)
	scrim.Visible = false
	scrim.ZIndex = 30
	scrim.Parent = deps.parent

	local card = Instance.new("Frame")
	card.Name = "CosmeticsCard"
	card.BackgroundColor3 = colours.cream
	card.BorderSizePixel = 0
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	-- LTY-30: explicit pixels from Theme.cardSize (94% x 90% of the screen, capped for a desktop and
	-- clamped to the viewport), so the equip screen fits a 390x844 phone and cannot overflow a short
	-- one. The MinSize floor is clamped to the computed card for the same reason.
	local cardSize = Theme.cardSize(Theme.viewportSize(), 520, 720)
	card.Size = UDim2.fromOffset(cardSize.width, cardSize.height)
	card.ZIndex = 31
	card.Parent = scrim
	round(card, radius.panel)
	outline(card, colours.slate, 2)

	local sizeLimit = Instance.new("UISizeConstraint")
	sizeLimit.MaxSize = Vector2.new(520, 720)
	sizeLimit.MinSize = Vector2.new(math.min(300, cardSize.width), math.min(360, cardSize.height))
	sizeLimit.Parent = card

	local header = Instance.new("Frame")
	header.Name = "Header"
	header.BackgroundTransparency = 1
	header.Size = UDim2.new(1, 0, 0, HEADER_H)
	header.ZIndex = 31
	header.Parent = card

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "Title"
	titleLabel.BackgroundTransparency = 1
	titleLabel.Text = "Cosmetics"
	titleLabel.TextSize = text.heading
	titleLabel.FontFace = FONT_STRONG
	titleLabel.TextColor3 = colours.ink
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.Position = UDim2.fromOffset(SCREEN_PADDING, 8)
	titleLabel.Size = UDim2.new(1, -(TAP + SCREEN_PADDING * 2), 0, 32)
	titleLabel.ZIndex = 32
	titleLabel.Parent = header

	local subtitleLabel = Instance.new("TextLabel")
	subtitleLabel.Name = "Subtitle"
	subtitleLabel.BackgroundTransparency = 1
	subtitleLabel.Text = "Looks only - never cash."
	subtitleLabel.TextSize = text.chip
	subtitleLabel.FontFace = FONT_LABEL
	subtitleLabel.TextColor3 = colours.slate
	subtitleLabel.TextWrapped = true
	subtitleLabel.TextXAlignment = Enum.TextXAlignment.Left
	subtitleLabel.TextYAlignment = Enum.TextYAlignment.Top
	subtitleLabel.Position = UDim2.fromOffset(SCREEN_PADDING, 42)
	subtitleLabel.Size = UDim2.new(1, -(TAP + SCREEN_PADDING * 2), 0, 44)
	subtitleLabel.ZIndex = 32
	subtitleLabel.Parent = header

	local closeButton = Instance.new("TextButton")
	closeButton.Name = "Close"
	closeButton.Text = "X"
	closeButton.TextSize = text.body
	closeButton.FontFace = FONT_STRONG
	closeButton.TextColor3 = colours.cream
	closeButton.BackgroundColor3 = colours.brick
	closeButton.BorderSizePixel = 0
	closeButton.AutoButtonColor = true
	closeButton.Selectable = true
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, -SCREEN_PADDING, 0, 8)
	closeButton.Size = UDim2.fromOffset(TAP, TAP)
	closeButton.ZIndex = 32
	closeButton.Parent = header
	round(closeButton, radius.card)

	-- The notice strip: what the last attempt did ("Skin family equipped." / a refusal reason).
	local notice = Instance.new("Frame")
	notice.Name = "Notice"
	notice.BackgroundColor3 = colours.cream:Lerp(colours.slate, 0.12)
	notice.BorderSizePixel = 0
	notice.Position = UDim2.fromOffset(SCREEN_PADDING, HEADER_H)
	notice.Size = UDim2.new(1, -SCREEN_PADDING * 2, 0, NOTICE_H)
	notice.ZIndex = 32
	notice.Parent = card
	round(notice, radius.chip)

	local noticeLabel = Instance.new("TextLabel")
	noticeLabel.Name = "Text"
	noticeLabel.BackgroundTransparency = 1
	noticeLabel.Text = ""
	noticeLabel.TextSize = text.chip
	noticeLabel.FontFace = FONT_LABEL
	noticeLabel.TextColor3 = colours.ink
	noticeLabel.TextWrapped = true
	noticeLabel.TextXAlignment = Enum.TextXAlignment.Left
	noticeLabel.Position = UDim2.fromOffset(space.md, 0)
	noticeLabel.Size = UDim2.new(1, -space.md * 2, 1, 0)
	noticeLabel.Parent = notice

	local body = Instance.new("ScrollingFrame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.BorderSizePixel = 0
	body.Position = UDim2.fromOffset(0, HEADER_H + NOTICE_H + space.sm)
	body.Size = UDim2.new(1, 0, 1, -(HEADER_H + NOTICE_H + space.sm))
	body.CanvasSize = UDim2.new(0, 0, 0, 0)
	body.AutomaticCanvasSize = Enum.AutomaticSize.Y
	body.ScrollBarThickness = 6
	body.ScrollBarImageColor3 = colours.brass
	body.ScrollingDirection = Enum.ScrollingDirection.Y
	body.ZIndex = 31
	body.Parent = card

	local bodyPadding = Instance.new("UIPadding")
	bodyPadding.PaddingTop = UDim.new(0, space.sm)
	bodyPadding.PaddingBottom = UDim.new(0, space.md)
	bodyPadding.PaddingLeft = UDim.new(0, space.lg)
	bodyPadding.PaddingRight = UDim.new(0, space.lg)
	bodyPadding.Parent = body
	stack(body, space.sm)

	-- ── Rows (one section per §10 category, one row per item) ───────────────────────────────
	local CHIP_W = 104
	for index, category in CosmeticsLogic.CATEGORIES do
		local section =
			makeSection(body, `{category}Section`, index, CosmeticsLogic.categoryLabel(category))
		local order = 0
		for _, item in CosmeticsLogic.itemsIn(category) do
			order += 1
			local row = Instance.new("Frame")
			row.Name = `{item.id}Row`
			row.BackgroundTransparency = 1
			row.BorderSizePixel = 0
			row.Size = UDim2.new(1, 0, 0, ROW_H)
			row.LayoutOrder = order
			row.Parent = section

			local nameLabel = makeLabel(row, "Name", item.name, text.body, colours.ink, 1, NAME_H)
			nameLabel.FontFace = FONT_HEADING
			nameLabel.TextWrapped = true
			nameLabel.Size = UDim2.new(1, -(CHIP_W + space.sm), 0, NAME_H)

			local chip = Instance.new("TextLabel")
			chip.Name = "Status"
			chip.BackgroundTransparency = 1
			chip.Text = "LOCKED"
			chip.TextSize = text.chip
			chip.FontFace = FONT_NUMBER
			chip.TextColor3 = colours.slate
			chip.TextXAlignment = Enum.TextXAlignment.Right
			chip.TextYAlignment = Enum.TextYAlignment.Top
			chip.AnchorPoint = Vector2.new(1, 0)
			chip.Position = UDim2.fromScale(1, 0)
			chip.Size = UDim2.fromOffset(CHIP_W, 28)
			chip.Parent = row

			local note =
				makeLabel(row, "Note", item.blurb, text.chip, colours.slate, 2, NAME_H - space.xs)
			note.TextWrapped = true
			note.Position = UDim2.fromOffset(0, NAME_H + space.xs)
			note.Size = UDim2.new(1, -(BUTTON_W + space.md), 0, ROW_H - NAME_H - space.xs)

			local button = Instance.new("TextButton")
			button.Name = "Action"
			button.Text = "Locked"
			button.TextSize = text.body
			button.FontFace = FONT_STRONG
			button.TextColor3 = colours.cream
			button.BackgroundColor3 = colours.slate
			button.BorderSizePixel = 0
			button.AutoButtonColor = true
			button.Selectable = false
			button.AnchorPoint = Vector2.new(1, 0)
			button.Position = UDim2.new(1, 0, 0, NAME_H + space.xs)
			button.Size = UDim2.fromOffset(BUTTON_W, TAP)
			button.Parent = row
			round(button, radius.card)

			table.insert(rows, {
				item = item,
				name = nameLabel,
				chip = chip,
				note = note,
				button = button,
			})
		end
	end

	-- Footer: the honest purchase gap + the owned counter (a number, so mono).
	local footer = Instance.new("Frame")
	footer.Name = "Footer"
	footer.BackgroundTransparency = 1
	footer.BorderSizePixel = 0
	footer.Size = UDim2.new(1, 0, 0, 44)
	footer.LayoutOrder = #CosmeticsLogic.CATEGORIES + 1
	footer.Parent = body

	local footerLabel = makeLabel(
		footer,
		"Note",
		"Purchases unlock in M4. Equipping is server-validated.",
		text.chip,
		colours.slate,
		0,
		44
	)
	footerLabel.TextWrapped = true
	footerLabel.Size = UDim2.fromScale(1, 1)

	-- ── Paint ───────────────────────────────────────────────────────────────────────────────
	local function paintRow(row: Row): ()
		local status: CosmeticsLogic.Status =
			CosmeticsLogic.status(row.item.id, state.owned, state.equipped)
		row.chip.Text = CosmeticsLogic.statusLabel(status)
		row.chip.TextColor3 = statusColour(status)
		row.note.Text = CosmeticsLogic.noteText(row.item, status)
		row.button.Text = CosmeticsLogic.buttonText(status)

		if status == "locked" then
			row.name.TextColor3 = colours.slate
			row.button.BackgroundColor3 = colours.slate
			row.button.TextColor3 = colours.slate:Lerp(colours.cream, 0.55)
			row.button.Selectable = false
			row.button.Active = false
		else
			row.name.TextColor3 = colours.ink
			row.button.BackgroundColor3 = if status == "equipped"
				then colours.brick
				else colours.park
			row.button.TextColor3 = colours.cream
			row.button.Selectable = true
			row.button.Active = true
		end
	end

	--- The notice strip: the last attempt, or the owned counter on a fresh join.
	local function noticeText(): string
		if not state.ok then
			return CosmeticsLogic.reasonText(state.reason)
		end
		local item = CosmeticsLogic.get(state.itemId)
		if item == nil then
			local owned = CosmeticsLogic.countOwned(state.owned)
			return `{owned} of {#CosmeticsLogic.items()} owned - looks only, never cash.`
		end
		if state.action == "unequip" then
			return `{item.name}: unequipped.`
		end
		if state.replaced ~= nil then
			local replaced = CosmeticsLogic.get(state.replaced)
			if replaced ~= nil then
				return `{item.name}: equipped (replaced {replaced.name}).`
			end
		end
		return `{item.name}: equipped.`
	end

	local function paintAll(): ()
		for _, row in rows do
			paintRow(row)
		end
		noticeLabel.Text = noticeText()
		local owned = CosmeticsLogic.countOwned(state.owned)
		subtitleLabel.Text = `{owned}/{#CosmeticsLogic.items()} owned - looks only, never cash.`
	end

	-- ── Follower (client-rendered, server-validated) ────────────────────────────────────────
	local balloonPart: BasePart? = nil
	local cordPart: BasePart? = nil

	--- The SERVER's answer first (the player attribute), the last sync second: a panel that has not
	--- received a payload yet still shows the balloon the server already stamped on the player.
	local function wantsFollower(): boolean
		local id = player:GetAttribute(FOLLOWER_ATTRIBUTE)
		if type(id) == "string" then
			return id == FOLLOWER_ITEM
		end
		return state.equipped.follower == FOLLOWER_ITEM
	end

	local function headOf(): BasePart?
		local character = player.Character
		if character == nil then
			return nil
		end
		local head = character:FindFirstChild("Head")
		if head == nil or not head:IsA("BasePart") then
			return nil
		end
		return head
	end

	local function destroyFollower(): ()
		local balloon = balloonPart
		if balloon ~= nil then
			balloon:Destroy()
			balloonPart = nil
		end
		local cord = cordPart
		if cord ~= nil then
			cord:Destroy()
			cordPart = nil
		end
	end

	local function makePart(
		name: string,
		size: Vector3,
		shape: Enum.PartType,
		colour: Color3
	): BasePart
		local part = Instance.new("Part")
		part.Name = name
		part.Shape = shape
		part.Size = size
		part.Color = colour
		part.Material = Enum.Material.SmoothPlastic
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Parent = Workspace
		return part
	end

	local function ensureFollower(): ()
		if balloonPart ~= nil and cordPart ~= nil then
			return
		end
		destroyFollower()
		balloonPart = makePart(
			FOLLOWER_NAME,
			Vector3.new(BALLOON_DIAMETER, BALLOON_DIAMETER, BALLOON_DIAMETER),
			Enum.PartType.Ball,
			colours.brass
		)
		-- A Roblox Cylinder's axis is X, so the cord is built along X and rotated onto Y in the tick.
		cordPart = makePart(
			`{FOLLOWER_NAME}Cord`,
			Vector3.new(STRING_LENGTH, STRING_THICKNESS, STRING_THICKNESS),
			Enum.PartType.Cylinder,
			colours.ink
		)
	end

	--- One Heartbeat tick: show/hide + follow. Cheap by design (two anchored parts, no physics), and
	--- it never errors on a missing character (respawn, streaming, a dead player).
	local function tickFollower(now: number): ()
		if not wantsFollower() then
			destroyFollower()
			return
		end
		local head = headOf()
		if head == nil then
			destroyFollower()
			return
		end
		ensureFollower()
		local balloon = balloonPart
		local cord = cordPart
		if balloon == nil or cord == nil then
			return
		end
		local bob = math.sin(now * math.pi * 2 * BOB_HZ) * BALLOON_BOB
		local origin = head.Position
		local balloonY = origin.Y + BALLOON_HEIGHT + bob
		balloon.CFrame = CFrame.new(origin.X, balloonY, origin.Z)
		-- The cord hangs from the balloon's underside to the shoulders (rotated onto its Y axis, so it
		-- reads as a taut string rather than a floating stick).
		local cordY = balloonY - BALLOON_DIAMETER / 2 - STRING_LENGTH / 2
		cord.CFrame = CFrame.new(origin.X, cordY, origin.Z) * CFrame.Angles(0, 0, math.pi / 2)
	end

	RunService.Heartbeat:Connect(function()
		if scrim.Parent == nil then
			return
		end
		tickFollower(os.clock())
	end)

	-- ── Requests + interaction ──────────────────────────────────────────────────────────────

	--- Ask the server for one equip. False = not sent (locked row, or the 0.5 s tap throttle).
	local function request(itemId: string): boolean
		local item = CosmeticsLogic.get(itemId)
		if item == nil then
			return false
		end
		if CosmeticsLogic.status(item.id, state.owned, state.equipped) == "locked" then
			return false
		end
		local now = os.clock()
		if now - lastTapAt < TAP_COOLDOWN_SECONDS then
			return false
		end
		lastTapAt = now
		noticeLabel.Text = "Asking the server..."
		equipRemote:FireServer(item.id)
		return true
	end

	for _, row in rows do
		row.button.Activated:Connect(function()
			request(row.item.id)
		end)
	end

	-- ── Open / close (§8: one Back gesture) ────────────────────────────────────────────────
	local function closePanel(): ()
		scrim.Visible = false
	end

	scrim.Activated:Connect(closePanel)
	closeButton.Activated:Connect(closePanel)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or not scrim.Visible then
			return
		end
		local back = (input.UserInputType == Enum.UserInputType.Keyboard)
			and input.KeyCode == Enum.KeyCode.Escape
		local padBack = string.sub(input.UserInputType.Name, 1, 7) == "Gamepad"
			and input.KeyCode == Enum.KeyCode.ButtonB
		if back or padBack then
			closePanel()
		end
	end)

	function api.apply(payload: unknown): boolean
		local decoded = CosmeticsLogic.decodeSync(payload)
		state = decoded
		paintAll()
		return decoded.ok
	end

	function api.refresh(): ()
		paintAll()
	end

	function api.request(itemId: string): boolean
		return request(itemId)
	end

	function api.open(): ()
		paintAll()
		scrim.Visible = true
	end

	function api.close(): ()
		closePanel()
	end

	function api.toggle(): ()
		if scrim.Visible then
			closePanel()
		else
			api.open()
		end
	end

	function api.isOpen(): boolean
		return scrim.Visible
	end

	function api.describe(): string
		local owned = CosmeticsLogic.countOwned(state.owned)
		return `{owned}/{#CosmeticsLogic.items()} owned | {CosmeticsLogic.describe(state.equipped)}`
	end

	function api.qaOpen(): string
		api.open()
		return `cosmetics open={tostring(scrim.Visible)} | {api.describe()}`
	end

	api.frame = scrim

	-- Sync AFTER api.apply exists: the server fires the first sync during boot, before this
	-- module finished loading (round-07 bug: connection at line 643 fired before line 667).
	syncRemote.OnClientEvent:Connect(function(payload: unknown)
		api.apply(payload)
	end)

	paintAll()

	return CosmeticsPanel.claim(api)
end

return CosmeticsPanel
