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

-- ROUND-06 FIXES (round-05 critic, the two HUD side bugs):
--   1. The streak chip's tick/cross rendered as a TOFU BOX in live play: BuilderSans has no
--      U+2713/U+2717 and neither does the bundled GothamSSm family the chip swapped to. The chip is
--      ASCII now (mono Bold "OK" / "X" / "-") so no family can fail to draw it, and the accent
--      outline stays as the second cue (§8: colour is never the only one).
--   2. A brand new business wore a cross on day one. The chip is three-state now (up / down /
--      fresh — `Hud.chipGlyph`), and the client feeds it server truth from the CitySync and
--      SettlementDigest `streaks` maps instead of guessing.
--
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
	-- LTY-30 mobile pass: the pure viewport -> layout math lives in Theme (tests/mobile_layout.spec),
	-- so the HUD owns no breakpoints of its own. `layout` is the slice this file reads.
	hudLayout: (viewport: Viewport?) -> MobileLayout,
	viewportSize: () -> Viewport,
	-- Round-04 typography: BuilderSans for words, RobotoMono for every number (Theme.fonts).
	fonts: {
		FAMILIES: { sans: string, mono: string },
		sans: (weight: Enum.FontWeight?) -> Font,
		mono: (weight: Enum.FontWeight?) -> Font,
		-- ROUND-06: no `glyph` maker — the chip glyphs are ASCII in the mono family, so no
		-- GothamSSm dependency exists to fail into a tofu box again.
	},
}

type FormatModule = {
	compact: (value: number) -> string,
}

--- LTY-30: the slice of `Theme.hudLayout` the HUD strip uses (Theme returns a superset; the extra
--- right-hand-button-column fields belong to CityMap/SettingsPanel). Declared here so a wrong field
--- name is a type error instead of a silent nil at 390 px.
export type Viewport = {
	width: number,
	height: number,
}

export type MobileLayout = {
	phone: boolean,
	short: boolean,
	insets: { top: number, bottom: number, left: number, right: number },
	cashTop: number,
	cashWidth: number,
	cashHeight: number,
	rowTop: number,
	clockWidth: number,
	clockHeight: number,
	streakWidth: number,
	manageWidth: number,
	manageHeight: number,
	manageBottom: number,
	advisorBottom: number,
	advisorWidth: number,
	-- The right-hand button column (CityMap's Map button + minimap, SettingsPanel's entry). The HUD
	-- never reads these, but they are declared because this type MIRRORS Theme.Layout: the theme is
	-- injected (never required) so its types cannot be imported, and luau-lsp checks that the two
	-- definitions agree — an undeclared field here would be a type error at the call site instead.
	mapButtonTop: number,
	mapButtonWidth: number,
	minimapTop: number,
	minimapWidth: number,
	minimapHeight: number,
	showMinimap: boolean,
	entryTop: number,
	entryWidth: number,
	entryFromRight: number,
}

--- One string per layout, so a rotation only repaints when the numbers actually moved.
local function layoutSignature(layout: MobileLayout): string
	return `{layout.insets.left}:{layout.insets.right}:{layout.cashTop}:{layout.cashWidth}`
		.. `:{layout.cashHeight}:{layout.rowTop}:{layout.clockWidth}:{layout.clockHeight}`
		.. `:{layout.streakWidth}:{layout.manageWidth}:{layout.manageHeight}`
		.. `:{layout.manageBottom}:{layout.advisorBottom}:{layout.advisorWidth}`
end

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
	-- Positive chips show a check, negative ones a cross (colour is never the only cue).
	positive: boolean,
	-- A muted chip is the no-verdict state (fresh business / "No business yet"): dash, no claim.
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

-- ── STREAK CHIP GLYPHS (ROUND-06) ──────────────────────────────────────────────
-- ASCII, and painted in the MONO family, on purpose. U+2713 / U+2717 are not in BuilderSans and not
-- in the GothamSSm family Roblox bundles — the round-04 "swap to the glyph atlas" fix rendered a
-- tofu box in live play (round-05 critic bug 1). RobotoMono is a bundled family with plain ASCII, so
-- "OK" / "X" can never fall back to a box, and the letters still carry the meaning when the colour
-- does not (§8: colour is never the only cue).
-- NOTE: no Font.new at module scope — this module must stay Lune-loadable (spec loads it).
local GLYPH_OK = "OK"
local GLYPH_BAD = "X"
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

--- The chip's glyph for one row: dash while there is no verdict (fresh business / empty state), the
--- check only after a profitable day, the cross only after a settled loss day.
function Hud.chipGlyph(chip: StreakChip): string
	if chip.muted == true then
		return GLYPH_MUTED
	elseif chip.positive then
		return GLYPH_OK
	end
	return GLYPH_BAD
end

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
	-- LTY-30: one pure layout for this viewport (§13's 390x844 phone, a desktop, or a rotation).
	local layout = theme.hudLayout(theme.viewportSize())

	local root = Instance.new("Frame")
	root.Name = "Hud"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.ZIndex = 5
	root.Parent = deps.parent

	-- Cash: top centre, the largest thing on screen after the 3D city itself.
	local cashPanel = panel(root, "CashPanel", colours.cream)
	cashPanel.AnchorPoint = Vector2.new(0.5, 0)
	cashPanel.Size = UDim2.fromOffset(layout.cashWidth, layout.cashHeight)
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
	-- LTY-30: the amount SCALES instead of clipping. A fixed 34 px face clipped "$1.25M" on a 390 px
	-- phone once the panel narrowed, and a shrunk-to-fit label is the one thing §8 allows to move as
	-- long as it never drops under `Theme.Text.min` (18 px) — the constraint is the floor, not a hint.
	cashLabel.TextScaled = true
	local cashTextLimit = Instance.new("UITextSizeConstraint")
	cashTextLimit.Name = "TextLimit"
	cashTextLimit.MinTextSize = text.min
	cashTextLimit.MaxTextSize = text.title
	cashTextLimit.Parent = cashLabel

	-- Streak chips: left of the second row, one chip per business the SERVER has told us about.
	local streakPanel = panel(root, "StreakPanel", colours.cream)
	streakPanel.BackgroundTransparency = 1
	streakPanel.AnchorPoint = Vector2.new(0, 0)
	-- ROUND-06: the chip carries a name AND a detail line now ("streak 2, last +$48"), so it wants
	-- ~264 px on a desktop — but it shares this row with the 196 px clock chip, and a 390 px phone
	-- leaves only ~158 px for it. The panel therefore takes exactly the room that is free and a
	-- UISizeConstraint caps it at 264: the two panels can never overlap on any screen width, and the
	-- detail line truncates instead (§8 mobile-first; a 220 px chip overlapped the clock even before).
	local chipWidth = Instance.new("UISizeConstraint")
	chipWidth.Name = "MaxWidth"
	chipWidth.MaxSize = Vector2.new(264, 100000)
	chipWidth.Parent = streakPanel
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
	-- A narrower phone chip must TRUNCATE the caption, never wrap it into the countdown row.
	settlementCaption.TextWrapped = false
	settlementCaption.TextTruncate = Enum.TextTruncate.AtEnd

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
	-- One line, never wrapped or truncated: the whole bug was a clipped countdown. LTY-30: the chip
	-- narrows with the viewport, so the countdown also SCALES between 18 px (the §8 floor) and 20 px
	-- rather than overflowing the chip it was given.
	clockLabel.TextWrapped = false
	clockLabel.TextTruncate = Enum.TextTruncate.None
	clockLabel.TextScaled = true
	local clockTextLimit = Instance.new("UITextSizeConstraint")
	clockTextLimit.Name = "TextLimit"
	clockTextLimit.MinTextSize = text.min
	clockTextLimit.MaxTextSize = text.body
	clockTextLimit.Parent = clockLabel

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
	manageButton.Size = UDim2.fromOffset(layout.manageWidth, layout.manageHeight)
	-- LTY-30: the label scales inside the (now viewport-sized) button instead of clipping "My
	-- Business" on a 148 px phone target — floored at the 18 px §8 minimum.
	manageButton.TextScaled = true
	local manageTextLimit = Instance.new("UITextSizeConstraint")
	manageTextLimit.Name = "TextLimit"
	manageTextLimit.MinTextSize = text.min
	manageTextLimit.MaxTextSize = 22
	manageTextLimit.Parent = manageButton
	manageButton.ZIndex = 7
	manageButton.Parent = root
	round(manageButton, radius.panel)
	outline(manageButton, colours.ink, 2)

	-- FTUE / advisor card: bottom centre, above the tracker button (§9: one line, no popups).
	local advisorCard = panel(root, "AdvisorCard", colours.cream)
	advisorCard.AnchorPoint = Vector2.new(0.5, 1)
	advisorCard.Size = UDim2.fromOffset(layout.advisorWidth, 0)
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

	-- ── LTY-30: one place that places every floating strip ────────────────────────────────────────
	-- The HUD used to bake y = 12/96/100/208 into each frame at construction, which is why nothing
	-- could react to a phone notch, a rotation or a 148 px manage button. `placeLayout` is now the
	-- ONLY writer of these positions/sizes: it runs once for the boot viewport and again whenever the
	-- root's AbsoluteSize changes (device rotation, window resize, Studio's device emulator switching
	-- to 390x844 mid-session), so the strip is always inside the safe area it was measured against.
	local currentLayout = layout
	local function placeLayout(target: MobileLayout): ()
		cashPanel.Position = UDim2.new(0.5, 0, 0, target.cashTop)
		cashPanel.Size = UDim2.fromOffset(target.cashWidth, target.cashHeight)
		streakPanel.Position = UDim2.fromOffset(target.insets.left, target.rowTop)
		streakPanel.Size = UDim2.fromOffset(target.streakWidth, 0)
		clockPanel.Position = UDim2.new(1, -target.insets.right, 0, target.rowTop)
		clockPanel.Size = UDim2.fromOffset(target.clockWidth, target.clockHeight)
		manageButton.Position = UDim2.new(1, -target.insets.right, 1, -target.manageBottom)
		manageButton.Size = UDim2.fromOffset(target.manageWidth, target.manageHeight)
		advisorCard.Position = UDim2.new(0.5, 0, 1, -target.advisorBottom)
		advisorCard.Size = UDim2.fromOffset(target.advisorWidth, 0)
	end
	placeLayout(currentLayout)

	local currentSignature = layoutSignature(currentLayout)
	local relayoutConnection = root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		local size = root.AbsoluteSize
		if size.X < 240 or size.Y < 240 then
			return -- the first frame, before the ScreenGui has been laid out
		end
		local nextLayout = theme.hudLayout({ width = size.X, height = size.Y })
		local nextSignature = layoutSignature(nextLayout)
		if nextSignature == currentSignature then
			return
		end
		currentSignature = nextSignature
		currentLayout = nextLayout
		placeLayout(nextLayout)
		print(
			`[hud] layout {math.floor(size.X)}x{math.floor(size.Y)} phone={tostring(
				nextLayout.phone
			)}`
				.. ` short={tostring(nextLayout.short)} manage={nextLayout.manageWidth}x{nextLayout.manageHeight}`
				.. ` clock={nextLayout.clockWidth}x{nextLayout.clockHeight}`
		)
	end)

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
		-- Empty state instead of an empty column: one muted chip, no claim about a business the player
		-- does not have yet (round-02: "scaffold otherwise, no mojibake").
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
			chipFrame.Size = UDim2.new(1, 0, 0, 44)
			chipFrame.LayoutOrder = index
			chipFrame.ZIndex = 6
			round(chipFrame, radius.chip)
			outline(chipFrame, accent, 2)

			-- ASCII glyph in the MONO family: "OK" / "X" / "-". Never a tick/cross code point, and
			-- never a font swap to a family that may not carry one (that was the tofu bug).
			local glyph = label(
				chipFrame,
				"Glyph",
				Hud.chipGlyph(chip),
				text.chip,
				accent,
				fontFor(theme, "numberStrong")
			)
			glyph.AnchorPoint = Vector2.new(0, 0.5)
			glyph.Position = UDim2.new(0, space.sm, 0.5, 0)
			glyph.Size = UDim2.fromOffset(30, 22)
			glyph.TextWrapped = false

			-- Row 1: the business name (sans bold). Row 2: the server's streak line (mono, slate).
			local chipLabel = label(
				chipFrame,
				"Text",
				chip.label,
				text.chip,
				colours.ink,
				fontFor(theme, "strong")
			)
			chipLabel.Position = UDim2.fromOffset(40, 2)
			chipLabel.Size = UDim2.new(1, -46, 0, 20)
			chipLabel.TextXAlignment = Enum.TextXAlignment.Left
			chipLabel.TextTruncate = Enum.TextTruncate.AtEnd

			local detailLabel = label(
				chipFrame,
				"Detail",
				chip.detail,
				text.chip,
				colours.slate,
				fontFor(theme, "number")
			)
			detailLabel.Position = UDim2.fromOffset(40, 22)
			detailLabel.Size = UDim2.new(1, -46, 0, 20)
			detailLabel.TextXAlignment = Enum.TextXAlignment.Left
			detailLabel.TextTruncate = Enum.TextTruncate.AtEnd
			if chip.detail == "" then
				detailLabel.Visible = false
			end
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
		relayoutConnection:Disconnect()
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
