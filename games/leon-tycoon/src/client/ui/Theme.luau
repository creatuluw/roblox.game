--!strict
-- src/client/ui/Theme.luau
-- CORE-08 client theme tokens: the GAME_SPEC §7 palette plus the text sizes, corner radii and
-- spacing every panel shares. The HUD consumes it today; Manage / CityMap / Advisor / Auction
-- reuse it next, so a palette or legibility change is one edit instead of a hunt through the
-- UI builders (design/DECISIONS.md, CORE-08).
--
-- LOAD-TIME PURITY: Roblox datatypes do not exist outside the engine, so the palette is stored as
-- HEX STRINGS (`Theme.Hex`) and the Color3 table is built lazily by `Theme.palette()`. That keeps
-- the tokens readable, greppable against §7, and headless-testable (tests/life_view.spec.luau
-- asserts the hexes) while the HUD still paints in Color3.

export type HexPalette = {
	brick: string,
	cream: string,
	slate: string,
	canal: string,
	park: string,
	brass: string,
	asphalt: string,
	ink: string,
}

export type Palette = {
	brick: Color3,
	cream: Color3,
	slate: Color3,
	canal: Color3,
	park: Color3,
	brass: Color3,
	asphalt: Color3,
	ink: Color3,
}

export type TextScale = {
	title: number,
	heading: number,
	body: number,
	chip: number,
	min: number,
}

export type Radii = {
	chip: number,
	card: number,
	panel: number,
	pill: number,
}

export type Spacing = {
	xs: number,
	sm: number,
	md: number,
	lg: number,
	xl: number,
}

--- ── TYPOGRAPHY (round-04) ──────────────────────────────────────────────────────────────────
--- ONE-SWAP FONTS. The whole UI reads text through `Theme.fonts`, so replacing the type system is
--- editing two strings in `Theme.fonts.FAMILIES`:
---   * sans -> BuilderSans, Roblox's modern humanist sans (the closest bundled relative of Inter),
---   * mono -> RobotoMono, for EVERY number (cash, ledger amounts, countdowns, prices, ranks).
--- A real Inter upload (Open Cloud fonts API) later is therefore a two-string edit, not a sweep
--- through every panel: nothing else in the codebase names a font family.
---
--- WHY THE FUNCTIONS ARE CLOSURES: `Font.new` does not exist outside the engine, and this module
--- is loaded headless by tests/life_view.spec.luau (the spec reads the load-time tokens). A table
--- of families + two closures is engine-free at load time, so the palette/font contract stays
--- testable; the closures only ever run on a client.
export type FontFamilies = {
	sans: string,
	mono: string,
}

export type FontMaker = (weight: Enum.FontWeight?) -> Font

export type Fonts = {
	-- The two swap points. Editing these two strings re-fonts the entire game.
	FAMILIES: FontFamilies,
	sans: FontMaker,
	mono: FontMaker,
	-- ROUND-06: the old `glyph` maker (GothamSSm, for the ✓/✗ streak chips) is gone — the chips
	-- are ASCII ("OK" / "X" / "-") in the mono family now, so no third family is needed and the
	-- tofu failure mode (round-05 critic bug 1) has no dependency left to fail on.
}

local Theme = {}

local SANS_FAMILY = "rbxasset://fonts/families/BuilderSans.json"
local MONO_FAMILY = "rbxasset://fonts/families/RobotoMono.json"

--- Font objects are datatypes, so building one per label would be harmless — but the panels build
--- hundreds of labels per open, so each (family, weight) pair is built once and shared.
local fontCache: { [string]: Font? } = {}

local function maker(family: string): FontMaker
	return function(weight: Enum.FontWeight?): Font
		local resolved = if weight ~= nil then weight else Enum.FontWeight.Regular
		local key = `{family}|{resolved.Name}`
		local cached = fontCache[key]
		if cached ~= nil then
			return cached
		end
		local built = Font.new(family, resolved)
		fontCache[key] = built
		return built
	end
end

Theme.fonts = {
	FAMILIES = {
		sans = SANS_FAMILY,
		mono = MONO_FAMILY,
	},
	sans = maker(SANS_FAMILY),
	mono = maker(MONO_FAMILY),
} :: Fonts

--- §7 art direction, verbatim: brick red, cream, slate roof, canal teal, park green, brass
--- accent, asphalt. `ink` is the near-black brown the HUD already draws text with on cream — not
--- in §7, but it belongs next to the rest of the palette rather than as a literal in a builder.
Theme.Hex = {
	brick = "#B5482F",
	cream = "#F2E8D5",
	slate = "#4A5568",
	canal = "#2E8B8B",
	park = "#5A8F4C",
	brass = "#D9A441",
	asphalt = "#3A3F46",
	ink = "#2B2118",
} :: HexPalette

--- Text sizes. §8: never below 18 px, including on a 390 px phone (`min` is the floor and is
--- asserted by the spec so a later "just this one 14 px label" cannot slip in).
Theme.Text = {
	title = 34,
	heading = 24,
	body = 20,
	chip = 18,
	min = 18,
} :: TextScale

--- Corner radii, in pixels.
Theme.Radius = { chip = 10, card = 14, panel = 16, pill = 999 } :: Radii

--- 4 px spacing scale.
Theme.Space = { xs = 4, sm = 6, md = 10, lg = 12, xl = 16 } :: Spacing

--- §8 input: minimum touch target in pixels.
Theme.Touch = 56

--- ── MOBILE LAYOUT (LTY-30) ─────────────────────────────────────────────────────────────────────
--- §13 targets ≥ 30 FPS at 390×844 with the UI legible; §8 wants ≥ 56 px touch targets and ≥ 18 px
--- text on the same screen. On a 390 px phone the HUD strip, the right-hand button column and every
--- card have to be laid out from the VIEWPORT, not from desktop constants — so the arithmetic lives
--- here, pure numbers in / pure numbers out, and every screen reads the same answer. Before this
--- block `Hud`, `CityMap` and `SettingsPanel` each hard-coded y = 100/208/272/398, which meant the
--- right-hand strip walked off the bottom of a landscape phone the moment one number moved.
---
--- Nothing here touches an Instance or a service until `Theme.viewportSize()` is CALLED, so the file
--- still loads headless and `tests/mobile_layout.spec.luau` asserts the floors: a clock chip that
--- fits, a manage button inside the safe area, a card that can never be taller than its screen.
export type Viewport = {
	width: number,
	height: number,
}

--- Device safe-area padding in px. A phone has a notch/status bar at the top, a home indicator at
--- the bottom and rounded corners at the sides; the HUD's ScreenGui sets `IgnoreGuiInset = true` (so
--- the 3D city fills the screen), which means nothing is inset for us and we have to do it here.
export type Insets = {
	top: number,
	bottom: number,
	left: number,
	right: number,
}

--- Everything the HUD strip and the right-hand button column need, computed once per viewport.
export type Layout = {
	-- True for a phone-class screen (narrow OR short): the compact strip, safe-area insets apply.
	phone: boolean,
	-- True when there is not enough vertical room for the full stack (landscape phone, split screen).
	short: boolean,
	insets: Insets,
	-- Cash chip: top centre.
	cashTop: number,
	cashWidth: number,
	cashHeight: number,
	-- Second row: streak chips (left) + clock chip (right).
	rowTop: number,
	clockWidth: number,
	clockHeight: number,
	streakWidth: number,
	-- Business tracker: bottom right, inside the bottom safe area.
	manageWidth: number,
	manageHeight: number,
	manageBottom: number,
	-- Advisor card: above the tracker button.
	advisorBottom: number,
	advisorWidth: number,
	-- Right-hand button column, shared by CityMap (Map button + minimap) and SettingsPanel (its own
	-- entry button) so the three can never overlap or drift apart.
	mapButtonTop: number,
	mapButtonWidth: number,
	minimapTop: number,
	minimapWidth: number,
	minimapHeight: number,
	showMinimap: boolean,
	entryTop: number,
	entryWidth: number,
	-- Distance from the viewport's right edge to the entry button's right edge.
	entryFromRight: number,
}

export type CardSize = {
	width: number,
	height: number,
}

--- Phone thresholds and the safe-area constants. `SAFE_*` are physical maxima; `Theme.insets` also
--- caps each one at a share of the viewport so a short (landscape) screen cannot hand a quarter of
--- its height to padding.
Theme.Mobile = {
	PHONE_MAX_WIDTH = 700,
	SHORT_MAX_HEIGHT = 700,
	SAFE_TOP = 44,
	SAFE_BOTTOM = 34,
	SAFE_SIDE = 12,
	MIN_CLOCK_WIDTH = 156,
	MAX_CLOCK_WIDTH = 196,
	MIN_MANAGE_WIDTH = 148,
	MAX_MANAGE_WIDTH = 200,
	MANAGE_HEIGHT = 64,
	MINIMAP_WIDTH = 152,
	MINIMAP_HEIGHT = 118,
	MAP_BUTTON_WIDTH = 76,
	ENTRY_WIDTH = 152,
}

--- The engine's current viewport, with a desktop default when there is no camera yet (a headless
--- caller or the first frame). The ONLY engine read in this file, and only when called.
function Theme.viewportSize(): Viewport
	local camera = workspace.CurrentCamera
	if camera ~= nil then
		local size = camera.ViewportSize
		if size.X > 0 and size.Y > 0 then
			return { width = size.X, height = size.Y }
		end
	end
	return { width = 1280, height = 720 }
end

--- A viewport that has not been measured yet (AbsoluteSize 0x0 on the first frame) must not produce a
--- 0-px layout, so every entry point normalises through here.
function Theme.normaliseViewport(viewport: Viewport?): Viewport
	if viewport == nil then
		return { width = 1280, height = 720 }
	end
	local width = if viewport.width > 0 then viewport.width else 1280
	local height = if viewport.height > 0 then viewport.height else 720
	return { width = width, height = height }
end

--- True for anything that is not a desktop-class screen: a 390 px phone in portrait (narrow) and a
--- 390 px tall phone in landscape (short) both take the compact layout.
function Theme.isPhone(viewport: Viewport?): boolean
	local size = Theme.normaliseViewport(viewport)
	return size.width <= Theme.Mobile.PHONE_MAX_WIDTH
		or size.height <= Theme.Mobile.SHORT_MAX_HEIGHT
end

--- The device safe area for this viewport, in px: zero on a desktop, and on a phone the smaller of
--- the physical constant and a share of the screen.
function Theme.insets(viewport: Viewport?): Insets
	local size = Theme.normaliseViewport(viewport)
	if not Theme.isPhone(size) then
		return { top = 0, bottom = 0, left = 0, right = 0 }
	end
	local mobile = Theme.Mobile
	local side = math.min(mobile.SAFE_SIDE, math.floor(size.width * 0.04))
	return {
		top = math.min(mobile.SAFE_TOP, math.floor(size.height * 0.1)),
		bottom = math.min(mobile.SAFE_BOTTOM, math.floor(size.height * 0.08)),
		left = side,
		right = side,
	}
end

--- A panel card: 94% x 90% of the screen (the shape every screen already uses), floored to a
--- readable minimum, capped by the caller's desktop maxima — and NEVER larger than the screen plus
--- its safe area. That last clamp is what used to push a 560 px-tall map card off a 390 px landscape
--- viewport (UISizeConstraint.MinSize wins over a 0.9 scale factor).
function Theme.cardSize(viewport: Viewport?, maxWidth: number, maxHeight: number): CardSize
	local size = Theme.normaliseViewport(viewport)
	local insets = Theme.insets(size)
	local usableWidth = math.max(280, size.width - insets.left - insets.right - 8)
	local usableHeight = math.max(280, size.height - insets.top - insets.bottom - 8)
	return {
		width = math.min(math.clamp(math.floor(size.width * 0.94), 280, maxWidth), usableWidth),
		height = math.min(math.clamp(math.floor(size.height * 0.9), 280, maxHeight), usableHeight),
	}
end

--- ROUND-07: whether a card of `cardWidth` x `cardHeight` px fits the viewport it was measured
--- against — the ONE capture assertion both panels print (`fits=true/false` on every open, the
--- round-07 critic's "capture contract is not deterministic" answer: the log now carries the
--- verdict, not just the geometry). Pure, so tests/mobile_layout.spec.luau pins the true/false
--- cases headlessly and ManagePanel/SettingsPanel can never drift apart on what "fits" means.
---
--- An unmeasured viewport (nil, or 0 px on the first frame) is `false` ON PURPOSE: a capture aid
--- that cannot see the screen must never claim the card fits it (normaliseViewport's 1280x720
--- desktop default is for layout, not for an assertion).
function Theme.cardFits(cardWidth: number, cardHeight: number, viewport: Viewport?): boolean
	if viewport == nil then
		return false
	end
	local width = viewport.width
	local height = viewport.height
	if width == nil or height == nil or width <= 0 or height <= 0 then
		return false
	end
	return cardWidth <= width and cardHeight <= height
end

--- The HUD strip and the right-hand button column for one viewport: every value is a pure function of
--- the viewport and the tokens above, so a spec can assert a 390x844 phone and a 1366x728 desktop
--- without an engine.
function Theme.hudLayout(viewport: Viewport?): Layout
	local size = Theme.normaliseViewport(viewport)
	local mobile = Theme.Mobile
	local space = Theme.Space
	local insets = Theme.insets(size)
	local phone = Theme.isPhone(size)
	local short = size.height <= mobile.SHORT_MAX_HEIGHT

	local edge = insets.left
	local cashHeight = if short then 64 else 80
	local cashTop = insets.top + (if short then 6 else space.lg)
	local cashWidth = math.clamp(math.floor(size.width * 0.54), 168, 240)
	local rowTop = cashTop + cashHeight + (if short then 4 else 8)
	local clockWidth =
		math.clamp(math.floor(size.width * 0.42), mobile.MIN_CLOCK_WIDTH, mobile.MAX_CLOCK_WIDTH)
	-- The clock chip's three internal rows need 26 + 22 + 30 = 78 px plus 6 px of padding, so a short
	-- screen gets 90 px (78 clipped the countdown row, which is the round-00 bug all over again).
	local clockHeight = if short then 90 else 100
	-- The chip column takes exactly what the clock chip and the two safe edges leave, never less than
	-- 120 px (below that a chip cannot show a business name at all).
	local streakWidth = math.max(120, size.width - edge * 2 - clockWidth - space.lg * 2)
	local manageWidth =
		math.clamp(math.floor(size.width * 0.46), mobile.MIN_MANAGE_WIDTH, mobile.MAX_MANAGE_WIDTH)
	-- The tracker button also has to clear Roblox's OWN touch controls: on a phone the thumbstick sits
	-- bottom-left and the jump button bottom-right, drawn above every ScreenGui, so a button pinned to
	-- the corner is a button half-covered by a jump arrow. 72 px + the home-indicator inset puts the
	-- whole 64 px target clear of that zone (§8: a target you cannot hit is not a target).
	local manageBottom = insets.bottom + space.xl + (if phone then 72 else 0)
	local advisorWidth = math.clamp(size.width - edge * 2 - 24, 240, 320)

	local mapButtonTop = rowTop + clockHeight + space.sm + 2
	local minimapTop = mapButtonTop + Theme.Touch + 8
	-- The always-on minimap is dropped when it would not fit above the tracker button: on a landscape
	-- phone the Map button IS the map entry, and a clipped minimap proves nothing.
	local minimapBottom = minimapTop + mobile.MINIMAP_HEIGHT
	local showMinimap = not short and minimapBottom <= size.height - (manageBottom + 80)
	local entryWidth = math.min(mobile.ENTRY_WIDTH, size.width - edge * 2)
	local entryTop = if showMinimap then minimapBottom + 8 else mapButtonTop
	-- Sideways placement when the minimap is gone: the Settings entry sits to the LEFT of the Map
	-- button instead of below it, so the two 56 px rows stay clear of each other on a short screen.
	local entryFromRight = if showMinimap then edge else edge + mobile.MAP_BUTTON_WIDTH + space.sm

	return {
		phone = phone,
		short = short,
		insets = insets,
		cashTop = cashTop,
		cashWidth = cashWidth,
		cashHeight = cashHeight,
		rowTop = rowTop,
		clockWidth = clockWidth,
		clockHeight = clockHeight,
		streakWidth = streakWidth,
		manageWidth = manageWidth,
		manageHeight = mobile.MANAGE_HEIGHT,
		manageBottom = manageBottom,
		advisorBottom = manageBottom + mobile.MANAGE_HEIGHT + space.lg,
		advisorWidth = advisorWidth,
		mapButtonTop = mapButtonTop,
		mapButtonWidth = mobile.MAP_BUTTON_WIDTH,
		minimapTop = minimapTop,
		minimapWidth = mobile.MINIMAP_WIDTH,
		minimapHeight = mobile.MINIMAP_HEIGHT,
		showMinimap = showMinimap,
		entryTop = entryTop,
		entryWidth = entryWidth,
		entryFromRight = entryFromRight,
	}
end
--- ── end mobile layout ────────────────────────────────────────────────────────────────────────────

local palette: Palette? = nil

--- The §7 palette as Color3. Built once and shared: treat the returned table as read-only.
function Theme.palette(): Palette
	local cached = palette
	if cached ~= nil then
		return cached
	end
	local built: Palette = {
		brick = Color3.fromHex(Theme.Hex.brick),
		cream = Color3.fromHex(Theme.Hex.cream),
		slate = Color3.fromHex(Theme.Hex.slate),
		canal = Color3.fromHex(Theme.Hex.canal),
		park = Color3.fromHex(Theme.Hex.park),
		brass = Color3.fromHex(Theme.Hex.brass),
		asphalt = Color3.fromHex(Theme.Hex.asphalt),
		ink = Color3.fromHex(Theme.Hex.ink),
	}
	palette = built
	return built
end

return Theme
