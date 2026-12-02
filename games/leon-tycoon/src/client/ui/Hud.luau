--!strict
-- src/client/ui/Hud.luau
-- Pure-builder HUD for LeonTycoon v1 (GAME_SPEC §8 HUD + §9 FTUE advisor card), CORE-08 / LTY-10.
--
-- LTY-21 adds the second advisor line: `showAdvice(advice, seconds)` renders the next-best action
-- (AdvisorLogic) plus the budget check under it. `showAdvisor(message, seconds)` is unchanged (one
-- line), so every existing FTUE call site keeps working and the card still auto-sizes to fit.
--
-- Everything here is created from Instance code — no prefabs, no Studio-authored GUI — so the disk
-- copy under src/client stays the single source of truth (AGENTS.md: one writer per script).
--
-- The HUD is display-only: it never reads a service or the clock. init.client.luau reads Lighting
-- (the server's own clock, see Hud.clock) plus the remote payloads and feeds finished text in, so
-- every pixel this file renders is a pure function of its arguments — and the text half is
-- headless-testable (tests/life_view.spec.luau).
--
-- ROUND-00/01 FIXES (the critic's two HUD bugs):
--   1. The clock chip drew a mojibake box before "NIGHT" (the mun glyphs U+2600/U+263E are not in
--      the Gotham atlas). The chip is now TEXT-ONLY: "DAY" / "NIGHT" / "CLOSED" plus a colour
--      stripe — no exotic glyph, so nothing can fall back to a tofu box.
--   2. "next settlement in" was clipped and the time never rendered: the old chip asked a 164 px
--      wide, 68 px tall panel for three 18 px lines. The chip is now 196x100 with a fixed row
--      layout ("next settlement" caption + "in 2h 14m" value), sized so nothing wraps or truncates.
--
-- Mobile-first: laid out for a 390x844 phone. Touch targets are >= 56 px and no text is smaller
-- than 18 px (§8 accessibility; the theme's `min` is asserted by the spec).
--
-- SYNC GAP (documented for the caller): the server has no ProfileSync / SettlementDigest remote
-- in v1, so setCash is only ever fed by replies that happen to carry `cash`
-- (CitySync, CityBuySlabReply, BusinessPlaceReply, BusinessConfigReply). StaffReply, permit
-- changes and settlement digests carry no cash, so the label can drift until the next such reply.
--
-- SETTLEMENT-TIME GAP: no payload carries `nextSettlementAt` (CitySync does not), so Hud.clock
-- rebuilds the next settlement instant from Lighting.ClockTime, which LightingSystem refreshes
-- four times a second — at most 0.25 s stale, and the chip is minute-granular. The one-line server
-- addition that would make it exact is `nextSettlementAt = ClockLogic.nextSettlementAt(now)` on
-- the CitySync payload (CitySystem, M2 scope); bind it here and the estimate can go.

--- The slice of ClockLogic this HUD formats with (injected, so the file stays headless-testable).
export type ClockLogicModule = {
	DAY_SECONDS: number,
	phaseAt: (unixSeconds: number) -> string,
	secondsUntilNextSettlement: (unixSeconds: number) -> number,
	formatCountdown: (seconds: number) -> string,
}

--- The slice of Theme this HUD paints with (same reason: no require at load time).
export type ThemeModule = {
	[string]: any, -- full Theme module is passed; consumers use the fields they need
	palette: (
	) -> {
		brick: Color3,
		cream: Color3,
		slate: Color3,
		canal: Color3,
		park: Color3,
		brass: Color3,
		asphalt: Color3,
		ink: Color3,
	},
	Text: { title: number, heading: number, body: number, chip: number, min: number },
	Radius: { chip: number, card: number, panel: number, pill: number },
	Space: { xs: number, sm: number, md: number, lg: number, xl: number },
	Touch: number,
	-- Round-04 typography: BuilderSans for words, RobotoMono for every number (Theme.fonts).
	fonts: {
		FAMILIES: { sans: string, mono: string },
		sans: (weight: Enum.FontWeight?) -> Font,
		mono: (weight: Enum.FontWeight?) -> Font,
		glyph: (weight: Enum.FontWeight?) -> Font,
	},
}

type FormatModule = {
	compact: (value: number) -> string,
}

--- What the clock chip needs to render, already decided (see Hud.clock).
export type ClockFace = {
	-- "day" | "night" | "closed" — the TRADING phase, not the sky bucket.
	phase: string,
	-- "DAY" | "NIGHT" | "CLOSED" — plain ASCII on purpose (round-00 mojibake bug).
	phaseText: string,
	-- "in 2h 14m" — always carries the time, never bare "next settlement in".
	countdown: string,
}

export type StreakChip = {
	label: string,
	detail: string,
	-- Positive chips show a check glyph, negative ones a cross (colour is never the only cue).
	positive: boolean,
	-- A muted chip is the empty state ("No business yet"): dash glyph, no ✓/✗ claim.
	muted: boolean?,
}

export type AdvisorCard = {
	-- The next-best action, one line (AdvisorLogic.Advice.suggestion).
	suggestion: string,
	-- The LTY-21 budget check ("your day costs ≈ 170; you hold 700"). Optional: the FTUE strings
	-- keep working through the same card, with no second line.
	budget: string?,
}

export type Deps = {
	-- Usually the ScreenGui; the HUD root frame is parented here.
	parent: Instance,
	format: FormatModule,
	theme: ThemeModule,
	-- Bottom-right "My Business" button; the caller opens the manage panel from here.
	onManage: (() -> ())?,
}

export type HudApi = {
	frame: Frame,
	setCash: (cash: number) -> (),
	setClock: (face: ClockFace) -> (),
	setStreaks: (chips: { StreakChip }) -> (),
	showAdvisor: (message: string, seconds: number) -> (),
	-- LTY-21: next-best action + budget line under it (AdvisorLogic.nextBestAction).
	showAdvice: (advice: AdvisorCard, seconds: number) -> (),
	hideAdvisor: () -> (),
	destroy: () -> (),
}

--- Chip text for each trading phase. ASCII only — no astronomical glyphs, no icon fonts.
local PHASE_TEXT: { [string]: string } = {
	day = "DAY",
	night = "NIGHT",
	closed = "CLOSED",
}

--- Phase -> palette key, for the chip's text colour and colour stripe.
local PHASE_COLOUR_KEY: { [string]: string } = {
	day = "brass",
	night = "canal",
	closed = "slate",
}

-- Glyph escapes (kept as escapes so the file stays plain ASCII on disk). U+2713 / U+2717 are in
-- the Gotham atlas — they are the §8/LTY-10 streak cue; the clock chip uses NO glyph at all.
-- BuilderSans (the UI sans) lacks U+2713/U+2717 (they render as tofu), so the glyph label alone
-- pins the bundled GothamSSm family that HAS them. Everything else stays on Theme.fonts.
-- BuilderSans (the UI sans) lacks U+2713/U+2717 (they render as tofu), so the glyph label alone
-- uses Theme.fonts.glyph (the bundled GothamSSm family that HAS them). One-swap point stays in
-- Theme. NOTE: no Font.new at module scope — this module must stay Lune-loadable (spec loads it).
local GLYPH_OK = "\u{2713}"
local GLYPH_BAD = "\u{2717}"
local GLYPH_MUTED = "-"
local GLYPH_CASH = "$"

--- Sky bucket (the `Bucket` attribute LightingSystem writes on Lighting) -> trading phase.
--- "golden" is the 17:00-18:00 handover and "dawn" the 06:00-09:00 run-up; the books are CLOSED in
--- both, exactly what ClockLogic.phaseAt reports for those hours. nil = unknown bucket.
local function bucketPhase(bucket: string): string?
	if bucket == "day" then
		return "day"
	elseif bucket == "night" then
		return "night"
	elseif bucket == "golden" or bucket == "dawn" then
		return "closed"
	end
	return nil
end

local Hud = {}

--- The whole clock chip as plain text — the piece that used to render a tofu box and clip the
--- time. Two inputs, both already replicated to the client:
---   * `bucket`     Lighting's "Bucket" attribute (LightingSystem writes it 4x/s). When present it
---                  is the SERVER's phase, so the chip agrees with the sun and with QA Clock.set.
---   * `clockTime`  Lighting.ClockTime, which is the server's hour of day (ClockLogic's
---                  sunClockTimeAt is the identity mapping), so rebuilding the epoch second from
---                  it makes the countdown follow the server clock rather than the local one.
--- With neither (Lighting has not replicated yet) the local clock is used, which is the same
--- minute-granular answer for every player.
function Hud.clock(
	clock: ClockLogicModule,
	bucket: string?,
	clockTime: number?,
	now: number
): ClockFace
	local phase: string
	if bucket ~= nil then
		local fromBucket = bucketPhase(bucket)
		phase = if fromBucket ~= nil then fromBucket else clock.phaseAt(now)
	else
		phase = clock.phaseAt(now)
	end

	local stamp = now
	if bucket ~= nil and clockTime ~= nil and clockTime >= 0 and clockTime < 24 then
		local dayStart = now - now % clock.DAY_SECONDS
		stamp = dayStart + clockTime * 3600
	end

	return {
		phase = phase,
		phaseText = PHASE_TEXT[phase] or PHASE_TEXT.closed,
		countdown = `in {clock.formatCountdown(clock.secondsUntilNextSettlement(stamp))}`,
	}
end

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

--- Every label in the HUD is painted through here, and `face` is the only font argument a call
--- site passes: the type roles live in one place (round-04 typography), not at 12 call sites.
---   * "label"  -> BuilderSans Medium   (captions, chip text)
---   * "heading"-> BuilderSans SemiBold (screen-level words)
---   * "strong" -> BuilderSans Bold     (buttons, phase word)
---   * "number" -> RobotoMono SemiBold  (cash, countdown, budget figures)
local function fontFor(theme: ThemeModule, face: string): Font
	local fonts = theme.fonts
	if face == "number" then
		return fonts.mono(Enum.FontWeight.SemiBold)
	elseif face == "numberStrong" then
		return fonts.mono(Enum.FontWeight.Bold)
	elseif face == "strong" then
		return fonts.sans(Enum.FontWeight.Bold)
	elseif face == "heading" then
		return fonts.sans(Enum.FontWeight.SemiBold)
	end
	return fonts.sans(Enum.FontWeight.Medium)
end

local function label(
	parent: Instance,
	name: string,
	text: string,
	textSize: number,
	colour: Color3,
	face: Font?
): TextLabel
	local textLabel = Instance.new("TextLabel")
	textLabel.Name = name
	textLabel.BackgroundTransparency = 1
	textLabel.Text = text
	textLabel.TextSize = textSize
	textLabel.TextColor3 = colour
	if face ~= nil then
		textLabel.FontFace = face
	end
	textLabel.TextXAlignment = Enum.TextXAlignment.Center
	textLabel.TextYAlignment = Enum.TextYAlignment.Center
	textLabel.Parent = parent
	return textLabel
end

--- Build the whole HUD into `deps.parent` and return the handle the client drives it with.
function Hud.build(deps: Deps): HudApi
	local format = deps.format
	local theme = deps.theme
	local colours = theme.palette()
	local text = theme.Text
	local space = theme.Space
	local radius = theme.Radius

	local root = Instance.new("Frame")
	root.Name = "Hud"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.ZIndex = 5
	root.Parent = deps.parent

	-- Cash: top centre, the largest thing on screen after the 3D city itself.
	local cashPanel = panel(root, "CashPanel", colours.cream)
	cashPanel.AnchorPoint = Vector2.new(0.5, 0)
	cashPanel.Position = UDim2.new(0.5, 0, 0, space.lg)
	cashPanel.Size = UDim2.fromOffset(200, 80)
	cashPanel.ZIndex = 6
	round(cashPanel, radius.panel)
	outline(cashPanel, colours.brass, 2)
	pad(cashPanel, space.sm)

	local cashCaption =
		label(cashPanel, "Caption", "CASH", text.chip, colours.slate, fontFor(theme, "label"))
	cashCaption.Size = UDim2.new(1, 0, 0, 20)

	-- Cash is a NUMBER: RobotoMono SemiBold (fixed-width digits => the amount never jitters).
	local cashLabel = label(
		cashPanel,
		"Amount",
		`{GLYPH_CASH} --`,
		text.title,
		colours.ink,
		fontFor(theme, "numberStrong")
	)
	cashLabel.Position = UDim2.fromOffset(0, 20)
	cashLabel.Size = UDim2.new(1, 0, 1, -20)

	-- Streak chips: left of the second row, one chip per locally known business.
	local streakPanel = panel(root, "StreakPanel", colours.cream)
	streakPanel.BackgroundTransparency = 1
	streakPanel.AnchorPoint = Vector2.new(0, 0)
	streakPanel.Position = UDim2.fromOffset(space.lg, 100)
	streakPanel.Size = UDim2.fromOffset(220, 0)
	streakPanel.AutomaticSize = Enum.AutomaticSize.Y
	streakPanel.ZIndex = 6

	local streakLayout = Instance.new("UIListLayout")
	streakLayout.Name = "Chips"
	streakLayout.FillDirection = Enum.FillDirection.Vertical
	streakLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	streakLayout.SortOrder = Enum.SortOrder.LayoutOrder
	streakLayout.Padding = UDim.new(0, space.sm)
	streakLayout.Parent = streakPanel

	-- Clock chip: right of the second row. 196x100 with a fixed three-row layout so the countdown
	-- can never wrap out of the panel again (round-00 bug 2); the colour stripe carries the phase
	-- without needing an icon glyph (bug 1).
	local clockPanel = panel(root, "ClockPanel", colours.cream)
	clockPanel.AnchorPoint = Vector2.new(1, 0)
	clockPanel.Position = UDim2.new(1, -space.lg, 0, 100)
	clockPanel.Size = UDim2.fromOffset(196, 100)
	clockPanel.ZIndex = 6
	round(clockPanel, radius.panel)
	outline(clockPanel, colours.slate, 1)
	pad(clockPanel, space.sm)

	local clockStripe = Instance.new("Frame")
	clockStripe.Name = "PhaseStripe"
	clockStripe.BackgroundColor3 = colours.slate
	clockStripe.BorderSizePixel = 0
	clockStripe.Size = UDim2.new(0, 6, 1, 0)
	clockStripe.ZIndex = 7
	clockStripe.Parent = clockPanel
	round(clockStripe, 3)

	local phaseLabel =
		label(clockPanel, "Phase", "CLOSED", text.heading, colours.ink, fontFor(theme, "strong"))
	phaseLabel.Position = UDim2.fromOffset(space.lg, 0)
	phaseLabel.Size = UDim2.new(1, -space.xl, 0, 26)
	phaseLabel.TextXAlignment = Enum.TextXAlignment.Left

	local settlementCaption = label(
		clockPanel,
		"SettlementCaption",
		"next settlement",
		text.chip,
		colours.slate,
		fontFor(theme, "label")
	)
	settlementCaption.Position = UDim2.fromOffset(space.lg, 26)
	settlementCaption.Size = UDim2.new(1, -space.xl, 0, 22)
	settlementCaption.TextXAlignment = Enum.TextXAlignment.Left

	local clockLabel = label(
		clockPanel,
		"Countdown",
		"in --h --m",
		text.body,
		colours.ink,
		fontFor(theme, "number")
	)
	clockLabel.Position = UDim2.fromOffset(space.lg, 48)
	clockLabel.Size = UDim2.new(1, -space.xl, 0, 30)
	clockLabel.TextXAlignment = Enum.TextXAlignment.Left
	-- One line, never wrapped or truncated: the whole bug was a clipped countdown.
	clockLabel.TextWrapped = false
	clockLabel.TextTruncate = Enum.TextTruncate.None

	-- Business tracker: bottom right, 64 px tall so it clears the 56 px touch minimum.
	local manageButton = Instance.new("TextButton")
	manageButton.Name = "ManageButton"
	manageButton.Text = "My Business"
	manageButton.TextSize = 22
	manageButton.FontFace = fontFor(theme, "strong")
	manageButton.TextColor3 = colours.ink
	manageButton.BackgroundColor3 = colours.brass
	manageButton.BorderSizePixel = 0
	manageButton.AutoButtonColor = true
	manageButton.Selectable = true
	manageButton.AnchorPoint = Vector2.new(1, 1)
	manageButton.Position = UDim2.new(1, -space.lg, 1, -space.xl)
	manageButton.Size = UDim2.fromOffset(200, 64)
	manageButton.ZIndex = 7
	manageButton.Parent = root
	round(manageButton, radius.panel)
	outline(manageButton, colours.ink, 2)

	-- FTUE / advisor card: bottom centre, above the tracker button (§9: one line, no popups).
	local advisorCard = panel(root, "AdvisorCard", colours.cream)
	advisorCard.AnchorPoint = Vector2.new(0.5, 1)
	advisorCard.Position = UDim2.new(0.5, 0, 1, -96)
	advisorCard.Size = UDim2.fromOffset(320, 0)
	advisorCard.AutomaticSize = Enum.AutomaticSize.Y
	advisorCard.Visible = false
	advisorCard.ZIndex = 8
	round(advisorCard, radius.card)
	outline(advisorCard, colours.brass, 2)
	pad(advisorCard, space.xl)

	local advisorAccent = Instance.new("Frame")
	advisorAccent.Name = "Accent"
	advisorAccent.BackgroundColor3 = colours.brick
	advisorAccent.BorderSizePixel = 0
	advisorAccent.Position = UDim2.fromOffset(0, 0)
	advisorAccent.Size = UDim2.new(0, 6, 1, 0)
	advisorAccent.ZIndex = 9
	advisorAccent.Parent = advisorCard
	round(advisorAccent, 3)

	local advisorText =
		label(advisorCard, "Message", "", text.body, colours.ink, fontFor(theme, "label"))
	advisorText.Position = UDim2.fromOffset(space.lg, 0)
	advisorText.Size = UDim2.new(1, -space.lg, 0, 0)
	advisorText.AutomaticSize = Enum.AutomaticSize.Y
	advisorText.TextWrapped = true
	advisorText.TextXAlignment = Enum.TextXAlignment.Left
	advisorText.TextYAlignment = Enum.TextYAlignment.Top

	-- LTY-21: the second advisor line — the budget check ("your day costs ≈ 170; you hold 700").
	-- It sits UNDER the message in the same card (18 px, brass, left) and is hidden whenever the
	-- card is used the old way (`showAdvisor`, one line), so the FTUE calls keep their contract.
	-- A stack layout instead of hand-computed offsets: the card auto-sizes to whichever lines exist.
	local advisorStack = Instance.new("Frame")
	advisorStack.Name = "Stack"
	advisorStack.BackgroundTransparency = 1
	advisorStack.BorderSizePixel = 0
	advisorStack.Position = UDim2.fromOffset(space.lg, 0)
	advisorStack.Size = UDim2.new(1, -space.lg, 0, 0)
	advisorStack.AutomaticSize = Enum.AutomaticSize.Y
	advisorStack.ZIndex = 9
	advisorStack.Parent = advisorCard
	advisorText.Parent = advisorStack
	advisorText.Position = UDim2.fromOffset(0, 0)
	advisorText.Size = UDim2.fromScale(1, 0)
	advisorText.LayoutOrder = 1

	-- The budget line is figures ("your day costs ~ 170; you hold 700"): mono, so the numbers line up.
	local advisorBudget =
		label(advisorStack, "Budget", "", text.chip, colours.brass, fontFor(theme, "number"))
	advisorBudget.Position = UDim2.fromOffset(0, 0)
	advisorBudget.Size = UDim2.fromScale(1, 0)
	advisorBudget.AutomaticSize = Enum.AutomaticSize.Y
	advisorBudget.TextWrapped = true
	advisorBudget.TextXAlignment = Enum.TextXAlignment.Left
	advisorBudget.TextYAlignment = Enum.TextYAlignment.Top
	advisorBudget.LayoutOrder = 2
	advisorBudget.Visible = false

	local stackLayout = Instance.new("UIListLayout")
	stackLayout.FillDirection = Enum.FillDirection.Vertical
	stackLayout.SortOrder = Enum.SortOrder.LayoutOrder
	stackLayout.Padding = UDim.new(0, 2)
	stackLayout.Parent = advisorStack

	local phaseColours: { [string]: Color3 } = {
		brass = colours.brass,
		canal = colours.canal,
		slate = colours.slate,
	}

	local advisorToken = 0
	local api = {} :: HudApi

	api.frame = root

	function api.setCash(cash: number): ()
		cashLabel.Text = `{GLYPH_CASH} {format.compact(cash)}`
		cashLabel.TextColor3 = if cash < 0 then colours.brick else colours.ink
	end

	function api.setClock(face: ClockFace): ()
		local key = string.lower(face.phase)
		local colour = phaseColours[PHASE_COLOUR_KEY[key] or "slate"] or colours.slate
		-- The word is the cue (§8: colour is never the only one); the stripe is the colour.
		phaseLabel.Text = face.phaseText
		clockStripe.BackgroundColor3 = colour
		-- Never rendered as bare "next settlement": the caption is its own static row and this
		-- label always carries the time.
		clockLabel.Text = face.countdown
	end

	function api.setStreaks(chips: { StreakChip }): ()
		for _, child in streakPanel:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		-- Empty state instead of an empty column: one muted chip, no ✓/✗ claim about a business
		-- the player does not have yet (round-02: "scaffold otherwise, no mojibake").
		local rows: { StreakChip } = chips
		if #rows == 0 then
			rows = { { label = "No business yet", detail = "", positive = false, muted = true } }
		end
		for index, chip in rows do
			local muted = chip.muted == true
			local accent = if muted
				then colours.slate
				elseif chip.positive then colours.park
				else colours.brick
			local chipFrame = panel(streakPanel, `Chip{index}`, colours.cream)
			chipFrame.Size = UDim2.new(1, 0, 0, 36)
			chipFrame.LayoutOrder = index
			chipFrame.ZIndex = 6
			round(chipFrame, radius.chip)
			outline(chipFrame, accent, 2)

			local glyphText = if muted
				then GLYPH_MUTED
				elseif chip.positive then GLYPH_OK
				else GLYPH_BAD
			local glyph =
				label(chipFrame, "Glyph", glyphText, text.chip, accent, fontFor(theme, "strong"))
			-- Swap the glyph to the atlas that actually contains ✓/✗ (BuilderSans renders tofu).
			local glyphMaker = (theme.fonts :: any).glyph
			if glyphMaker ~= nil then
				glyph.FontFace = glyphMaker(Enum.FontWeight.Bold)
			end
			glyph.AnchorPoint = Vector2.new(0, 0.5)
			glyph.Position = UDim2.new(0, space.sm, 0.5, 0)
			glyph.Size = UDim2.fromOffset(22, 22)

			local detail = if chip.detail == "" then "" else ` {chip.detail}`
			local chipLabel = label(
				chipFrame,
				"Text",
				`{chip.label}{detail}`,
				text.chip,
				colours.slate,
				fontFor(theme, "label")
			)
			chipLabel.Position = UDim2.fromOffset(34, 0)
			chipLabel.Size = UDim2.new(1, -38, 1, 0)
			chipLabel.TextXAlignment = Enum.TextXAlignment.Left
			chipLabel.TextTruncate = Enum.TextTruncate.AtEnd
		end
	end

	function api.showAdvisor(message: string, seconds: number): ()
		advisorToken += 1
		local token = advisorToken
		advisorText.Text = message
		-- One-line contract: a caller that does not pass a budget line must not inherit the last one.
		advisorBudget.Text = ""
		advisorBudget.Visible = false
		advisorCard.Visible = true
		task.delay(seconds, function()
			if token == advisorToken then
				advisorCard.Visible = false
			end
		end)
	end

	--- Two-line advisor card (LTY-21): the next-best action on top, the budget check under it.
	--- `budget` is optional so the FTUE strings keep working through this path too.
	function api.showAdvice(advice: AdvisorCard, seconds: number): ()
		advisorToken += 1
		local token = advisorToken
		advisorText.Text = advice.suggestion
		advisorBudget.Text = if advice.budget ~= nil then advice.budget else ""
		advisorBudget.Visible = advisorBudget.Text ~= ""
		advisorCard.Visible = advice.suggestion ~= ""
		if not advisorCard.Visible then
			return
		end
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
