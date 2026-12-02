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

local Theme = {}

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
