--!strict
-- src/client/ui/Hud.luau
-- Pure-builder HUD for LeonTycoon v1 (GAME_SPEC §8 HUD + §9 FTUE advisor card).
--
-- Everything here is created from Instance code — no prefabs, no Studio-authored GUI — so the disk
-- copy under src/client stays the single source of truth (AGENTS.md: one writer per script).
--
-- The HUD is display-only: it never reads the clock or the profile itself. init.client.luau
-- computes the clock text with ClockLogic and feeds cash / streak values in from remote payloads,
-- so every number this file renders is a pure function of its arguments (and the clock text stays
-- testable in Lune).
--
-- Mobile-first: laid out for a 390x844 phone. Touch targets are >= 56 px and no text is smaller
-- than 18 px (§8 accessibility). The clock chip sits on a second row under the cash bar: 390 px
-- cannot hold "cash | clock" side by side at those text sizes without clipping.
--
-- SYNC GAP (documented for the caller): the server has no ProfileSync / SettlementDigest remote
-- in v1, so setCash is only ever fed by replies that happen to carry `cash`
-- (CitySync, CityBuySlabReply, BusinessPlaceReply, BusinessConfigReply). StaffReply, permit
-- changes and settlement digests carry no cash, so the label can drift until the next such reply.

local BRICK = Color3.fromHex("#B5482F")
local CREAM = Color3.fromHex("#F2E8D5")
local SLATE = Color3.fromHex("#4A5568")
local CANAL = Color3.fromHex("#2E8B8B")
local BRASS = Color3.fromHex("#D9A441")
local INK = Color3.fromHex("#2B2118")

-- Text sizes: nothing below 18 px on any device (§8 accessibility).
local TITLE_TEXT = 34
local BODY_TEXT = 18
local CHIP_TEXT = 18

-- Glyph escapes (kept as escapes so the file stays plain ASCII on disk).
local GLYPH_SUN = "\u{2600}"
local GLYPH_MOON = "\u{263E}"
local GLYPH_CLOSED = "\u{2014}"
local GLYPH_OK = "\u{2713}"
local GLYPH_BAD = "\u{2717}"
local GLYPH_CASH = "$"

type FormatModule = {
	compact: (value: number) -> string,
}

export type StreakChip = {
	label: string,
	detail: string,
	-- Positive chips show a check glyph, negative ones a cross (colour is never the only cue).
	positive: boolean,
}

export type Deps = {
	-- Usually the ScreenGui; the HUD root frame is parented here.
	parent: Instance,
	format: FormatModule,
	-- Bottom-right "My Business" button; the caller opens the manage panel from here.
	onManage: (() -> ())?,
}

export type HudApi = {
	frame: Frame,
	setCash: (cash: number) -> (),
	setClock: (phase: string, countdownText: string) -> (),
	setStreaks: (chips: { StreakChip }) -> (),
	showAdvisor: (message: string, seconds: number) -> (),
	hideAdvisor: () -> (),
	destroy: () -> (),
}

local PHASE_TEXT: { [string]: string? } = {
	day = `{GLYPH_SUN} DAY`,
	night = `{GLYPH_MOON} NIGHT`,
	closed = `{GLYPH_CLOSED} CLOSED`,
}

local PHASE_COLOUR: { [string]: Color3? } = {
	day = BRASS,
	night = CANAL,
	closed = SLATE,
}

local function round(parent: Instance, radius: number): ()
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

local function outline(parent: Instance, colour: Color3, thickness: number): ()
	local stroke = Instance.new("UIStroke")
	stroke.Color = colour
	stroke.Thickness = thickness
	stroke.Parent = parent
end

local function pad(parent: Instance, amount: number): ()
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, amount)
	padding.PaddingBottom = UDim.new(0, amount)
	padding.PaddingLeft = UDim.new(0, amount)
	padding.PaddingRight = UDim.new(0, amount)
	padding.Parent = parent
end

local function panel(parent: Instance, name: string, colour: Color3): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = colour
	frame.BackgroundTransparency = 0.08
	frame.BorderSizePixel = 0
	frame.Parent = parent
	return frame
end

local function label(
	parent: Instance,
	name: string,
	text: string,
	textSize: number,
	colour: Color3
): TextLabel
	local textLabel = Instance.new("TextLabel")
	textLabel.Name = name
	textLabel.BackgroundTransparency = 1
	textLabel.Text = text
	textLabel.TextSize = textSize
	textLabel.TextColor3 = colour
	textLabel.Font = Enum.Font.GothamMedium
	textLabel.TextXAlignment = Enum.TextXAlignment.Center
	textLabel.TextYAlignment = Enum.TextYAlignment.Center
	textLabel.Parent = parent
	return textLabel
end

local Hud = {}

--- Build the whole HUD into `deps.parent` and return the handle the client drives it with.
function Hud.build(deps: Deps): HudApi
	local format = deps.format

	local root = Instance.new("Frame")
	root.Name = "Hud"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.ZIndex = 5
	root.Parent = deps.parent

	-- Cash: top centre, the largest thing on screen after the 3D city itself.
	local cashPanel = panel(root, "CashPanel", CREAM)
	cashPanel.AnchorPoint = Vector2.new(0.5, 0)
	cashPanel.Position = UDim2.new(0.5, 0, 0, 12)
	cashPanel.Size = UDim2.fromOffset(200, 80)
	cashPanel.ZIndex = 6
	round(cashPanel, 16)
	outline(cashPanel, BRASS, 2)
	pad(cashPanel, 6)

	local cashCaption = label(cashPanel, "Caption", "CASH", BODY_TEXT, SLATE)
	cashCaption.Size = UDim2.new(1, 0, 0, 20)

	local cashLabel = label(cashPanel, "Amount", `{GLYPH_CASH} --`, TITLE_TEXT, INK)
	cashLabel.Position = UDim2.fromOffset(0, 20)
	cashLabel.Size = UDim2.new(1, 0, 1, -20)
	cashLabel.Font = Enum.Font.GothamBold

	-- Streak chips: left of the second row, one chip per locally known business.
	local streakPanel = panel(root, "StreakPanel", CREAM)
	streakPanel.BackgroundTransparency = 1
	streakPanel.AnchorPoint = Vector2.new(0, 0)
	streakPanel.Position = UDim2.fromOffset(12, 100)
	streakPanel.Size = UDim2.fromOffset(150, 0)
	streakPanel.AutomaticSize = Enum.AutomaticSize.Y
	streakPanel.ZIndex = 6

	local streakLayout = Instance.new("UIListLayout")
	streakLayout.Name = "Chips"
	streakLayout.FillDirection = Enum.FillDirection.Vertical
	streakLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	streakLayout.SortOrder = Enum.SortOrder.LayoutOrder
	streakLayout.Padding = UDim.new(0, 6)
	streakLayout.Parent = streakPanel

	-- Clock chip: right of the second row (see the mobile-first note in the header).
	local clockPanel = panel(root, "ClockPanel", CREAM)
	clockPanel.AnchorPoint = Vector2.new(1, 0)
	clockPanel.Position = UDim2.new(1, -12, 0, 100)
	clockPanel.Size = UDim2.fromOffset(164, 68)
	clockPanel.ZIndex = 6
	round(clockPanel, 14)
	outline(clockPanel, SLATE, 1)
	pad(clockPanel, 6)

	local phaseLabel = label(clockPanel, "Phase", `{GLYPH_CLOSED} CLOSED`, BODY_TEXT, SLATE)
	phaseLabel.Size = UDim2.new(1, 0, 0, 22)
	phaseLabel.Font = Enum.Font.GothamBold

	local clockLabel = label(clockPanel, "Countdown", "next settlement in --", BODY_TEXT, SLATE)
	clockLabel.Position = UDim2.fromOffset(0, 22)
	clockLabel.Size = UDim2.new(1, 0, 1, -22)
	clockLabel.TextWrapped = true

	-- Business tracker: bottom right, 64 px tall so it clears the 56 px touch minimum.
	local manageButton = Instance.new("TextButton")
	manageButton.Name = "ManageButton"
	manageButton.Text = "My Business"
	manageButton.TextSize = 20
	manageButton.Font = Enum.Font.GothamBold
	manageButton.TextColor3 = INK
	manageButton.BackgroundColor3 = BRASS
	manageButton.BorderSizePixel = 0
	manageButton.AutoButtonColor = true
	manageButton.Selectable = true
	manageButton.AnchorPoint = Vector2.new(1, 1)
	manageButton.Position = UDim2.new(1, -12, 1, -16)
	manageButton.Size = UDim2.fromOffset(180, 64)
	manageButton.ZIndex = 7
	manageButton.Parent = root
	round(manageButton, 16)
	outline(manageButton, INK, 2)

	-- FTUE / advisor card: bottom centre, above the tracker button (§9: one line, no popups).
	local advisorCard = panel(root, "AdvisorCard", CREAM)
	advisorCard.AnchorPoint = Vector2.new(0.5, 1)
	advisorCard.Position = UDim2.new(0.5, 0, 1, -96)
	advisorCard.Size = UDim2.fromOffset(320, 0)
	advisorCard.AutomaticSize = Enum.AutomaticSize.Y
	advisorCard.Visible = false
	advisorCard.ZIndex = 8
	round(advisorCard, 14)
	outline(advisorCard, BRASS, 2)
	pad(advisorCard, 14)

	local advisorAccent = Instance.new("Frame")
	advisorAccent.Name = "Accent"
	advisorAccent.BackgroundColor3 = BRICK
	advisorAccent.BorderSizePixel = 0
	advisorAccent.AnchorPoint = Vector2.new(0, 0)
	advisorAccent.Position = UDim2.new(0, 0, 0, 0)
	advisorAccent.Size = UDim2.new(0, 6, 1, 0)
	advisorAccent.ZIndex = 9
	advisorAccent.Parent = advisorCard
	round(advisorAccent, 3)

	local advisorText = label(advisorCard, "Message", "", 20, INK)
	advisorText.Position = UDim2.fromOffset(12, 0)
	advisorText.Size = UDim2.new(1, -12, 0, 0)
	advisorText.AutomaticSize = Enum.AutomaticSize.Y
	advisorText.TextWrapped = true
	advisorText.TextXAlignment = Enum.TextXAlignment.Left
	advisorText.TextYAlignment = Enum.TextYAlignment.Top

	local advisorToken = 0
	local api = {} :: HudApi

	api.frame = root

	function api.setCash(cash: number): ()
		cashLabel.Text = `{GLYPH_CASH} {format.compact(cash)}`
		cashLabel.TextColor3 = if cash < 0 then BRICK else INK
	end

	function api.setClock(phase: string, countdownText: string): ()
		local key = string.lower(phase)
		phaseLabel.Text = PHASE_TEXT[key] or `{GLYPH_CLOSED} CLOSED`
		phaseLabel.TextColor3 = PHASE_COLOUR[key] or SLATE
		clockLabel.Text = `next settlement in {countdownText}`
	end

	function api.setStreaks(chips: { StreakChip }): ()
		for _, child in streakPanel:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		for index, chip in chips do
			local chipFrame = panel(streakPanel, `Chip{index}`, CREAM)
			chipFrame.Size = UDim2.new(1, 0, 0, 36)
			chipFrame.LayoutOrder = index
			chipFrame.ZIndex = 6
			round(chipFrame, 10)
			outline(chipFrame, if chip.positive then CANAL else BRICK, 2)

			local glyph = label(
				chipFrame,
				"Glyph",
				if chip.positive then GLYPH_OK else GLYPH_BAD,
				CHIP_TEXT,
				if chip.positive then CANAL else BRICK
			)
			glyph.AnchorPoint = Vector2.new(0, 0.5)
			glyph.Position = UDim2.new(0, 8, 0.5, 0)
			glyph.Size = UDim2.fromOffset(22, 22)
			glyph.Font = Enum.Font.GothamBold

			local text = label(chipFrame, "Text", `{chip.label} {chip.detail}`, CHIP_TEXT, SLATE)
			text.Position = UDim2.fromOffset(34, 0)
			text.Size = UDim2.new(1, -38, 1, 0)
			text.TextXAlignment = Enum.TextXAlignment.Left
			text.TextTruncate = Enum.TextTruncate.AtEnd
		end
	end

	function api.showAdvisor(message: string, seconds: number): ()
		advisorToken += 1
		local token = advisorToken
		advisorText.Text = message
		advisorCard.Visible = true
		task.delay(seconds, function()
			if token == advisorToken then
				advisorCard.Visible = false
			end
		end)
	end

	function api.hideAdvisor(): ()
		advisorToken += 1
		advisorCard.Visible = false
	end

	function api.destroy(): ()
		advisorToken += 1
		root:Destroy()
	end

	local onManage = deps.onManage
	if onManage ~= nil then
		manageButton.Activated:Connect(function()
			onManage()
		end)
	end

	return api
end

return Hud
