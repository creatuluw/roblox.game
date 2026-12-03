--!strict
-- src/shared/MapViewModel.luau
-- Pure view-model for the City Map screen (GAME_SPEC §8 Screens: "City Map (district stars, slab
-- prices, ownership)").
--
-- Everything the map DRAWS is decided here: the 48 block models (district, ★ band, slab price,
-- owner colour, kind, park/canal hints), the cell geometry, the colour maths that keeps un-owned
-- land muted and owned land saturated, the bottom-right key, the tap-a-block detail card and the
-- prev/next walk. src/client/ui/CityMap.luau only turns these models into Instances. That split is
-- what makes the screen headless-testable (tests/map_view_model.spec.luau).
--
-- REQUIRE-FREE, like every other module in src/shared: CityLogic arrives as the structural
-- `CitySource` parameter (the same idiom as WorldGenPlan.CityLayout), so the spec feeds the real
-- CityLogic in and there is no second copy of the district table to drift.
--
-- COLOUR CONTRACT (round-02 critic): the world desaturates un-owned tint so street-level surfaces
-- stop clashing; the MAP keeps the saturated owner palette, because ownership is the map's subject.
--   * owned block   -> CityLogic.ownerColor(owner) at full saturation (all 8 slots >= 0.69)
--   * un-owned land -> that district's star tint desaturated to <= 0.35 and mixed 18% to asphalt
--                      as the FILL, with the saturated tint kept as the tile's OUTLINE, so the map
--                      still reads as five coloured districts (mt_12) while ownership wins on top
--   * park blocks   -> park green, only lightly muted (the city's one landmark must stay green)
-- Every block also carries `pips` (== district stars) drawn in a contrasting ink, so the district
-- band is never colour-only (§8 accessibility).
--
-- OWNERSHIP SOURCE: CitySync already ships `ownerBlocks` (blockId -> dominant owner userId,
-- CitySystem). The client does not thread it into CityMap yet, so `State.ownerBlocks` is optional:
-- without it the model still paints the local player's own blocks (derived from `ownedSlabs` through
-- CityLogic.blockOwners) and shows every other block as un-owned land. No invented owners.

export type Rgb = { r: number, g: number, b: number }

--- Mirrors CityLogic.DistrictData field for field (Luau table types are invariant, so the map's
--- structural hook has to spell the shape out; a new CityLogic field fails the gate here, which is
--- the point: the map must learn about new district data deliberately).
export type BandMix = {
	low: number,
	mid: number,
	high: number,
}

export type DistrictInfo = {
	id: string,
	stars: number,
	slabPrice: number,
	bandMix: BandMix,
}

--- The slice of CityLogic this model needs. CityLogic is a superset, so it passes as-is.
export type CitySource = {
	BLOCKS_W: number,
	BLOCKS_H: number,
	allBlockIds: () -> { string },
	parseBlockId: (id: string) -> (number?, number?),
	blockOfSlab: (slab: string) -> string?,
	blockOwners: (owners: { [string]: number }) -> { [string]: number },
	districtForBlock: (row: number, col: number) -> string,
	districtData: (id: string) -> DistrictInfo?,
	districtOrder: () -> { string },
	districtOutlineColor: (id: string) -> Rgb,
	blockOutlineColor: (row: number, col: number) -> Rgb,
	isParkCenter: (row: number, col: number) -> boolean,
	ownerColor: (userId: number) -> Rgb,
	ownerColorHex: (userId: number) -> string,
	ownerColorIndex: (userId: number) -> number,
	ownerColorCount: () -> number,
	-- §7 palette, mirrored field for field from CityLogic.PALETTE (only `asphalt` is read here:
	-- the land tint is pulled towards the road colour so un-owned blocks sit behind the streets).
	PALETTE: {
		brick: Rgb,
		cream: Rgb,
		slate: Rgb,
		canalTeal: Rgb,
		parkGreen: Rgb,
		brass: Rgb,
		asphalt: Rgb,
	},
}

--- What the client can know about the city (all of it from payloads it already receives).
export type State = {
	-- Slab ids the local player owns (CitySync snapshot / CityBuySlabReply).
	ownedSlabs: { string },
	-- Slab ids that carry a business (BusinessPlaceReply).
	businessSlabs: { string },
	-- CitySync `ownerBlocks`: blockId -> dominant owner userId. Optional: absent today.
	ownerBlocks: { [string]: unknown }?,
	-- Local player userId: decides "you" vs "a rival" and the key's "you are #k" line.
	localUserId: number?,
}

--- "ambience" = un-owned land (for sale), "plots" = owned slabs with no business yet,
--- "building" = owned slab carrying a business.
export type BlockKind = "ambience" | "plots" | "building"

export type Block = {
	id: string,
	row: number,
	col: number,
	district: string,
	stars: number,
	slabPrice: number,
	-- "$25,000" — grouped, because a map label reading "$25000" reads as a bug.
	priceText: string,
	kind: BlockKind,
	owned: boolean,
	isYours: boolean,
	forSale: boolean,
	isPark: boolean,
	-- Block column facing the canal band (Docks, col 8): the painter screens it against the water.
	onCanal: boolean,
	ownerId: number?,
	ownerHex: string?,
	-- Owned slabs inside this block, as far as the client knows them (0 when it does not).
	plots: number,
	businesses: number,
	-- What the tile paints: the saturated owner colour, or the district's muted land tint.
	fill: Rgb,
	fillHex: string,
	-- The SATURATED district colour, drawn as the tile's outline. The map keeps the vivid district
	-- read (round-02: "keep the saturated version for the map legend") while the fill behind it stays
	-- muted, so an owner colour still wins every block it stands on.
	edge: Rgb,
	edgeHex: string,
	-- Mark colour that stays readable on `fill` (contrast by luminance, never by hue).
	pip: Rgb,
	-- == stars: the district band drawn as geometry, so colour is not the only cue.
	pips: number,
}

export type Counts = {
	total: number,
	owned: number,
	yours: number,
	rivals: number,
	buildings: number,
	-- Business RECORDS (one per business) — `buildings` counts blocks-with-businesses, which
	-- under-reports when several blocks each hold a business (round-07: 9 records showed as 5).
	businessRecords: number?,
	forSale: number,
	parks: number,
}

export type Detail = {
	blockId: string,
	-- "B34 · Parkside" / "Tap a block"
	title: string,
	-- "★★★★★ · $25,000 per slab"
	meta: string,
	-- "Owned by you · 12/49 plots"
	status: string,
	-- "empty" | "park" | "sale" | "own" | "rival" — the painter picks its accent from this.
	tone: string,
	-- "34/48" for the prev/next pair.
	indexText: string,
	hasSelection: boolean,
	kind: BlockKind?,
	fill: Rgb,
	fillHex: string,
	pips: number,
}

export type LegendEntry = {
	key: string,
	-- "★1 Docks" / "Park land"
	label: string,
	-- "$500" / "protected"
	price: string,
	-- The saturated outline the tile draws for this district.
	hex: string,
	-- The muted fill behind it. Swatches are painted with both, exactly like a tile.
	fillHex: string,
	swatch: string,
}

export type KindEntry = {
	id: string,
	label: string,
}

export type OwnerSwatch = {
	index: number,
	hex: string,
	isYou: boolean,
	blocks: number,
}

export type OwnerLegend = {
	caption: string,
	swatches: { OwnerSwatch },
	youIndex: number?,
	youHex: string?,
}

-- The only two mark colours (treat every Rgb table this module returns as READ-ONLY).
-- CREAM is §7 cream / Theme.cream; INK mirrors the HUD's text ink (Theme.ink).
local CREAM_PIP: Rgb = { r = 242, g = 232, b = 213 }
local INK_PIP: Rgb = { r = 43, g = 33, b = 24 }
-- Above this luminance a fill needs dark marks; below it, light ones. Every §7 fill and all eight
-- owner colours clear a >= 80 luminance gap at this threshold (asserted in the spec).
local CONTRAST_THRESHOLD = 140

-- Grid geometry, in "block units": one block is 1 unit, the street between two blocks is
-- CELL_GAP units, and the canal sits CANAL_GAP units east of the last block.
local CELL_GAP = 0.16
local CANAL_GAP = 0.08
local CANAL_WIDTH = 0.62

-- The canal runs along the EAST edge of the grid, past the Docks column (all 8 blocks of col 8),
-- with two bridges at block rows 1 and 4 (WorldGenPlan bridge centrelines z 28 / 244), the rail
-- station east of the north bridge, and piers off the west bank at rows 2, 3 and 5 (z 96/168/336).
local CANAL_COLUMN = 8
local BRIDGE_ROWS: { number } = { 1, 4 }
local STATION_ROW = 1
local PIER_ROWS: { number } = { 2, 3, 5 }

-- Un-owned land is DESATURATED (round-02 critic: "desaturate the unowned carpet/kerb tint to
-- <= 0.35 saturation ... keep the saturated version for the map legend"), so ownership is what
-- carries colour and the district band is what carries hue.
local DESATURATE = 0.7
local ASPHALT_MIX = 0.18
local PARK_DESATURATE = 0.35
local PARK_MIX = 0.1

local GLYPH_NONE = "-"

local MapViewModel = {}

-- ── Hints ────────────────────────────────────────────────────────────────────────────────────

--- The block column that faces the canal (all Docks). Mirrors CityLogic.BLOCKS_W (spec-asserted).
MapViewModel.CANAL_COLUMN = CANAL_COLUMN
--- Block rows carrying a canal bridge.
MapViewModel.BRIDGE_ROWS = BRIDGE_ROWS
--- Block row of the rail station, east of the north bridge.
MapViewModel.STATION_ROW = STATION_ROW
--- Block rows with a pier off the west canal bank.
MapViewModel.PIER_ROWS = PIER_ROWS
--- Un-owned land is desaturated this much (round-02: <= 0.35 saturation on the map tint).
MapViewModel.DESATURATE = DESATURATE
MapViewModel.ASPHALT_MIX = ASPHALT_MIX
MapViewModel.PARK_DESATURATE = PARK_DESATURATE
MapViewModel.PARK_MIX = PARK_MIX
MapViewModel.CELL_GAP = CELL_GAP
MapViewModel.CANAL_GAP = CANAL_GAP
MapViewModel.CANAL_WIDTH = CANAL_WIDTH
MapViewModel.GLYPH_NONE = GLYPH_NONE
--- Mark-contrast threshold, exposed so the spec can state the rule it enforces.
MapViewModel.CONTRAST_THRESHOLD = CONTRAST_THRESHOLD

-- ── Colour maths ─────────────────────────────────────────────────────────────────────────────

local function channel(value: number): number
	if value ~= value then -- NaN
		return 0
	end
	if value <= 0 then
		return 0
	end
	if value >= 255 then
		return 255
	end
	return math.floor(value + 0.5)
end

--- A clamped 0..255 integer colour. NaN becomes 0 rather than poisoning the tile.
function MapViewModel.rgb(r: number, g: number, b: number): Rgb
	return { r = channel(r), g = channel(g), b = channel(b) }
end

local function unit(t: number): number
	if t ~= t then
		return 0
	end
	if t < 0 then
		return 0
	end
	if t > 1 then
		return 1
	end
	return t
end

--- `t` from a to b, clamped: the one blend every tint below is built from.
function MapViewModel.mix(a: Rgb, b: Rgb, t: number): Rgb
	local k = unit(t)
	return MapViewModel.rgb(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k)
end

--- Rec.601 luminance (0..255). Used for mark contrast, so it is deliberately perceptual-ish.
function MapViewModel.luminance(c: Rgb): number
	return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
end

--- HSV saturation (0..1): 0 for greys, 1 for a pure hue. The spec pins the land/owner bands with it.
function MapViewModel.saturation(c: Rgb): number
	local high = math.max(c.r, c.g, c.b)
	if high <= 0 then
		return 0
	end
	local low = math.min(c.r, c.g, c.b)
	return (high - low) / high
end

--- Towards grey by `amount` (0 = untouched, 1 = fully grey). Keeps luminance, drops chroma.
function MapViewModel.desaturate(c: Rgb, amount: number): Rgb
	local grey = MapViewModel.luminance(c)
	local k = unit(amount)
	return MapViewModel.rgb(c.r + (grey - c.r) * k, c.g + (grey - c.g) * k, c.b + (grey - c.b) * k)
end

--- "#RRGGBB", zero padded — the same format as CityLogic.ownerColorHex.
function MapViewModel.toHex(c: Rgb): string
	return string.format("#%02X%02X%02X", channel(c.r), channel(c.g), channel(c.b))
end

--- Mark colour that stays legible on a fill: dark ink on light tints, cream on dark ones.
function MapViewModel.markInk(fill: Rgb): Rgb
	if MapViewModel.luminance(fill) >= CONTRAST_THRESHOLD then
		return INK_PIP
	end
	return CREAM_PIP
end

-- ── Text ────────────────────────────────────────────────────────────────────────────────────

--- UTF-8 ★, repeated `stars` times (clamped 1..5). The map's district band, as §8 asks for it.
function MapViewModel.starsGlyphs(stars: unknown): string
	local count = 1
	if type(stars) == "number" and stars == stars then
		count = math.floor(stars + 0.5)
	end
	if count < 1 then
		count = 1
	elseif count > 5 then
		count = 5
	end
	local glyphs = ""
	for _ = 1, count do
		glyphs ..= "\u{2605}"
	end
	return glyphs
end

local function groupInteger(value: number): string
	local digits = string.format("%.0f", math.floor(math.abs(value) + 0.5))
	local out = ""
	for index = #digits, 1, -1 do
		out = string.sub(digits, index, index) .. out
		local placed = #digits - index + 1
		if placed % 3 == 0 and index > 1 then
			out = "," .. out
		end
	end
	return out
end

--- "$25,000" / "$500" / "$-" for junk. Whole amounts match ManageViewModel.moneyText exactly (the
--- spec pins the two together), so the map and the manage panel never disagree about a price.
function MapViewModel.priceText(value: unknown): string
	local amount: number? = nil
	if type(value) == "number" then
		amount = value
	end
	if amount == nil or amount ~= amount or amount == math.huge or amount == -math.huge then
		return "$" .. GLYPH_NONE
	end
	local sign = if amount < 0 then "-" else ""
	return sign .. "$" .. groupInteger(amount)
end

local function plural(count: number, singular: string, pluralForm: string): string
	if count == 1 then
		return `{count} {singular}`
	end
	return `{count} {pluralForm}`
end

-- ── Geometry (pure, so the painter cannot drift from the model) ──────────────────────────────

local function gridUnits(city: CitySource): (number, number)
	local spanX = city.BLOCKS_W + (city.BLOCKS_W - 1) * CELL_GAP + CANAL_GAP + CANAL_WIDTH
	local spanY = city.BLOCKS_H + (city.BLOCKS_H - 1) * CELL_GAP
	return spanX, spanY
end

--- Width / height of the whole tile area, canal included (an 8x6 city + canal reads ~1.44:1).
function MapViewModel.gridAspect(city: CitySource): number
	local spanX, spanY = gridUnits(city)
	return spanX / spanY
end

--- Size of one block tile as a fraction of the tile area (canal included).
function MapViewModel.cellSize(city: CitySource): (number, number)
	local spanX, spanY = gridUnits(city)
	return 1 / spanX, 1 / spanY
end

--- Top-left corner of block (row, col) as a fraction of the tile area — (1, 1) is (0, 0).
function MapViewModel.cellPosition(city: CitySource, row: number, col: number): (number, number)
	local tileW, tileH = MapViewModel.cellSize(city)
	return (col - 1) * (tileW + tileW * CELL_GAP), (row - 1) * (tileH + tileH * CELL_GAP)
end

--- Left edge and width of the canal band, as fractions of the tile area.
function MapViewModel.canalRect(city: CitySource): (number, number)
	local tileW = MapViewModel.cellSize(city)
	local x = (city.BLOCKS_W + (city.BLOCKS_W - 1) * CELL_GAP + CANAL_GAP) * tileW
	return x, CANAL_WIDTH * tileW
end

-- ── Block models ────────────────────────────────────────────────────────────────────────────

local function finiteUserId(value: unknown): number?
	if type(value) ~= "number" then
		return nil
	end
	if value ~= value or value == math.huge or value == -math.huge then
		return nil
	end
	if value < 0 then
		return nil
	end
	return math.floor(value)
end

--- blockId -> dominant owner. The payload (when present) wins; the local player's own slabs fill in
--- the rest, so the map is right for a player whose own land the server already told it about.
local function ownerLookup(city: CitySource, state: State): { [string]: number }
	local owners: { [string]: number } = {}

	local provided = state.ownerBlocks
	if provided ~= nil then
		for blockId, rawUserId in provided do
			local userId = finiteUserId(rawUserId)
			if userId ~= nil and type(blockId) == "string" then
				local row, col = city.parseBlockId(blockId)
				if row ~= nil and col ~= nil then
					owners[blockId] = userId
				end
			end
		end
	end

	local localUserId = finiteUserId(state.localUserId)
	if localUserId ~= nil then
		local mine: { [string]: number } = {}
		for _, slabId in state.ownedSlabs do
			if type(slabId) == "string" and city.blockOfSlab(slabId) ~= nil then
				mine[slabId] = localUserId
			end
		end
		for blockId, userId in city.blockOwners(mine) do
			if owners[blockId] == nil then
				owners[blockId] = userId
			end
		end
	end

	return owners
end

--- blockId -> how many of `ids` fall inside it. Unknown / junk ids are skipped, never raised.
local function countByBlock(city: CitySource, ids: { string }): { [string]: number }
	local counts: { [string]: number } = {}
	for _, id in ids do
		if type(id) == "string" then
			local block = city.blockOfSlab(id)
			if block ~= nil then
				counts[block] = (counts[block] or 0) + 1
			end
		end
	end
	return counts
end

local function findParkCenter(city: CitySource): (number, number)
	for row = 1, city.BLOCKS_H do
		for col = 1, city.BLOCKS_W do
			if city.isParkCenter(row, col) then
				return row, col
			end
		end
	end
	return 1, 1
end

--- Un-owned land tint: the district's star colour, desaturated and pulled towards asphalt so it
--- sits *behind* the street grid instead of shouting over it. The park keeps more of its green.
function MapViewModel.landTint(city: CitySource, row: number, col: number): Rgb
	local base = city.blockOutlineColor(row, col)
	if city.isParkCenter(row, col) then
		return MapViewModel.mix(
			MapViewModel.desaturate(base, PARK_DESATURATE),
			city.PALETTE.asphalt,
			PARK_MIX
		)
	end
	return MapViewModel.mix(
		MapViewModel.desaturate(base, DESATURATE),
		city.PALETTE.asphalt,
		ASPHALT_MIX
	)
end

local function makeBlock(
	city: CitySource,
	blockId: string,
	owners: { [string]: number },
	businessesByBlock: { [string]: number },
	plotsByBlock: { [string]: number },
	localUserId: number?
): Block?
	local row, col = city.parseBlockId(blockId)
	if row == nil or col == nil then
		return nil
	end

	local district = city.districtForBlock(row, col)
	local info = city.districtData(district)
	local stars = if info ~= nil then info.stars else 1
	local slabPrice = if info ~= nil then info.slabPrice else 0
	local isPark = city.isParkCenter(row, col)
	local ownerId = owners[blockId]
	local businesses = businessesByBlock[blockId] or 0
	local plots = plotsByBlock[blockId] or 0

	local edge = city.blockOutlineColor(row, col)
	local fill = MapViewModel.landTint(city, row, col)
	local ownerHex: string? = nil
	if ownerId ~= nil then
		fill = city.ownerColor(ownerId)
		ownerHex = city.ownerColorHex(ownerId)
	end

	local kind: BlockKind = "ambience"
	if ownerId ~= nil then
		kind = if businesses > 0 then "building" else "plots"
	end

	local isYours = ownerId ~= nil and localUserId ~= nil and ownerId == localUserId

	return {
		id = blockId,
		row = row,
		col = col,
		district = district,
		stars = stars,
		slabPrice = slabPrice,
		priceText = MapViewModel.priceText(slabPrice),
		kind = kind,
		owned = ownerId ~= nil,
		isYours = isYours,
		forSale = ownerId == nil and not isPark,
		isPark = isPark,
		onCanal = col == CANAL_COLUMN,
		ownerId = ownerId,
		ownerHex = ownerHex,
		plots = plots,
		businesses = businesses,
		fill = fill,
		fillHex = MapViewModel.toHex(fill),
		edge = edge,
		edgeHex = MapViewModel.toHex(edge),
		pip = MapViewModel.markInk(fill),
		pips = math.clamp(math.floor(stars + 0.5), 1, 5),
	}
end

--- All 48 blocks in CityLogic order (row-major, B11 first). Malformed ids are skipped, never an
--- error: the map must paint even if a caller hands over a half-synced state.
function MapViewModel.blocks(city: CitySource, state: State): { Block }
	local owners = ownerLookup(city, state)
	local localUserId = finiteUserId(state.localUserId)
	local businessesByBlock = countByBlock(city, state.businessSlabs)
	local plotsByBlock = countByBlock(city, state.ownedSlabs)

	local models: { Block } = {}
	for _, blockId in city.allBlockIds() do
		local model = makeBlock(city, blockId, owners, businessesByBlock, plotsByBlock, localUserId)
		if model ~= nil then
			table.insert(models, model)
		end
	end
	return models
end

--- One block model, or nil for an unknown / malformed id (a tap can never raise).
function MapViewModel.blockAt(city: CitySource, state: State, blockId: string?): Block?
	if blockId == nil then
		return nil
	end
	for _, model in MapViewModel.blocks(city, state) do
		if model.id == blockId then
			return model
		end
	end
	return nil
end

--- 1-based position of a block in the row-major list, or nil.
function MapViewModel.indexOf(models: { Block }, blockId: string?): number?
	if blockId == nil then
		return nil
	end
	for index, model in models do
		if model.id == blockId then
			return index
		end
	end
	return nil
end

--- The block `delta` steps from `blockId` in row-major order, wrapping (B11 back is B68). The
--- prev/next pair is the 56 px path to every block on a phone, where a tile is only ~38 px wide.
function MapViewModel.neighbourId(models: { Block }, blockId: string?, delta: number): string?
	local index = MapViewModel.indexOf(models, blockId)
	if index == nil then
		return nil
	end
	local count = #models
	if count == 0 then
		return nil
	end
	local step = if delta ~= delta then 0 else math.floor(delta)
	local wrapped = (index - 1 + step) % count
	if wrapped < 0 then
		wrapped += count
	end
	return models[wrapped + 1].id
end

--- Ownership / kind tallies for the header line.
function MapViewModel.counts(models: { Block }, businessRecords: number?): Counts
	local counts: Counts = {
		total = #models,
		owned = 0,
		yours = 0,
		rivals = 0,
		buildings = 0,
		businessRecords = businessRecords,
		forSale = 0,
		parks = 0,
	}
	for _, model in models do
		if model.owned then
			counts.owned += 1
			if model.isYours then
				counts.yours += 1
			else
				counts.rivals += 1
			end
		end
		if model.kind == "building" then
			counts.buildings += 1
		end
		if model.forSale then
			counts.forSale += 1
		end
		if model.isPark then
			counts.parks += 1
		end
	end
	return counts
end

local function districtCount(models: { Block }): number
	local seen: { [string]: boolean } = {}
	local count = 0
	for _, model in models do
		if seen[model.district] ~= true then
			seen[model.district] = true
			count += 1
		end
	end
	return count
end

--- "48 blocks · 45 for sale · 3 yours" — the one-line city state under the title.
function MapViewModel.subtitle(models: { Block }, businessRecords: number?): string
	local counts = MapViewModel.counts(models, businessRecords)
	local parts = { plural(counts.total, "block", "blocks") }
	table.insert(parts, `{counts.forSale} for sale`)
	table.insert(parts, `{counts.yours} yours`)
	-- The headline number is business RECORDS when known (never under-counts multi-block
	-- portfolios); blocks-with-businesses is the fallback for callers without the payload.
	local businessCount = counts.businessRecords or counts.buildings
	if businessCount > 0 then
		table.insert(parts, plural(businessCount, "business", "businesses"))
	end
	return table.concat(parts, " · ")
end

-- ── Detail card ─────────────────────────────────────────────────────────────────────────────

local function ownerLabel(block: Block): string
	if not block.owned then
		return "For sale"
	end
	if block.isYours then
		return "Owned by you"
	end
	return "Owned by a rival tycoon"
end

--- The tap-a-block card: price, ★ band, owner and for-sale state in three short lines. An unknown
--- or missing selection returns the "tap a block" placeholder — never an error, never a fake block.
function MapViewModel.detail(models: { Block }, blockId: string?): Detail
	local index = MapViewModel.indexOf(models, blockId)
	local block: Block? = nil
	if index ~= nil then
		block = models[index]
	end

	if block == nil or index == nil then
		return {
			blockId = "",
			title = "Tap a block",
			meta = `{plural(#models, "block", "blocks")} · {districtCount(models)} districts`,
			status = "Tap any block to read its price, owner and plots.",
			tone = "empty",
			indexText = GLYPH_NONE,
			hasSelection = false,
			kind = nil,
			fill = CREAM_PIP,
			fillHex = MapViewModel.toHex(CREAM_PIP),
			pips = 0,
		}
	end

	local status: string
	local tone: string
	if block.isPark then
		status = "Park land · protected, cannot be bought"
		tone = "park"
	elseif not block.owned then
		status = `For sale · 49/49 plots · {block.priceText} per slab`
		tone = "sale"
	else
		tone = if block.isYours then "own" else "rival"
		local plots = if block.plots > 0 then `{block.plots}/49 plots` else "plot count not synced"
		if block.businesses > 0 then
			status =
				`{ownerLabel(block)} · {plural(block.businesses, "business", "businesses")} · {plots}`
		else
			status = `{ownerLabel(block)} · {plots}`
		end
	end

	return {
		blockId = block.id,
		title = `{block.id} · {block.district}`,
		meta = `{MapViewModel.starsGlyphs(block.stars)} · {block.priceText} per slab`,
		status = status,
		tone = tone,
		indexText = `{index}/{#models}`,
		hasSelection = true,
		kind = block.kind,
		fill = block.fill,
		fillHex = block.fillHex,
		pips = block.pips,
	}
end

-- ── Key (bottom-right, mt_02 style) ─────────────────────────────────────────────────────────

--- The district key: the 5 ★ bands in prestige order plus the park, each swatch showing the EXACT
--- tint the map paints for that band, so the key can never mismatch the tiles.
function MapViewModel.districtLegend(city: CitySource): { LegendEntry }
	local entries: { LegendEntry } = {}
	for _, district in city.districtOrder() do
		local info = city.districtData(district)
		if info ~= nil then
			local edge = city.districtOutlineColor(district)
			local land = MapViewModel.mix(
				MapViewModel.desaturate(edge, DESATURATE),
				city.PALETTE.asphalt,
				ASPHALT_MIX
			)
			table.insert(entries, {
				key = district,
				label = `{MapViewModel.starsGlyphs(info.stars)} {district}`,
				price = MapViewModel.priceText(info.slabPrice),
				hex = MapViewModel.toHex(edge),
				fillHex = MapViewModel.toHex(land),
				swatch = "district",
			})
		end
	end

	local parkRow, parkCol = findParkCenter(city)
	local parkEdge = city.blockOutlineColor(parkRow, parkCol)
	local parkLand = MapViewModel.mix(
		MapViewModel.desaturate(parkEdge, PARK_DESATURATE),
		city.PALETTE.asphalt,
		PARK_MIX
	)
	table.insert(entries, {
		key = "park",
		label = "Park land · protected",
		price = "",
		hex = MapViewModel.toHex(parkEdge),
		fillHex = MapViewModel.toHex(parkLand),
		swatch = "park",
	})
	return entries
end

--- The three tile states, in the order the key prints them. Their marks are geometry (flat / ring /
--- dot), never hue alone, so the states survive a colour-vision deficiency.
function MapViewModel.kindLegend(): { KindEntry }
	return {
		{ id = "ambience", label = "For sale" },
		{ id = "plots", label = "Plots" },
		{ id = "building", label = "Business" },
	}
end

--- Which owner colours are actually on the map, "you" first. CityLogic owns the 8-slot palette;
--- only colours a block wears are listed, so the key never advertises a rival who is not there.
function MapViewModel.ownerLegend(
	city: CitySource,
	models: { Block },
	localUserId: number?
): OwnerLegend
	local byOwner: { [number]: number } = {}
	for _, model in models do
		local ownerId = model.ownerId
		if ownerId ~= nil then
			byOwner[ownerId] = (byOwner[ownerId] or 0) + 1
		end
	end

	local youId = finiteUserId(localUserId)
	local swatches: { OwnerSwatch } = {}
	-- Keyed by PALETTE SLOT, not by userId: the palette has 8 colours, so two tycoons can share one
	-- swatch (their block counts add up). A key that listed 8 swatches twice would be a lie.
	local byIndex: { [number]: OwnerSwatch } = {}
	for ownerId, blocks in byOwner do
		local index = city.ownerColorIndex(ownerId)
		local existing = byIndex[index]
		if existing == nil then
			byIndex[index] = {
				index = index,
				hex = city.ownerColorHex(ownerId),
				isYou = youId ~= nil and ownerId == youId,
				blocks = blocks,
			}
		else
			existing.blocks += blocks
			if youId ~= nil and ownerId == youId then
				existing.isYou = true
			end
		end
	end
	for _, swatch in byIndex do
		table.insert(swatches, swatch)
	end
	table.sort(swatches, function(a: OwnerSwatch, b: OwnerSwatch): boolean
		if a.isYou ~= b.isYou then
			return a.isYou
		end
		if a.blocks ~= b.blocks then
			return a.blocks > b.blocks
		end
		return a.hex < b.hex
	end)

	local youIndex: number? = nil
	local youHex: string? = nil
	if youId ~= nil then
		youIndex = city.ownerColorIndex(youId)
		youHex = city.ownerColorHex(youId)
	end

	local caption = if youIndex ~= nil
		then `You are #{youIndex} of {city.ownerColorCount()} owner colours`
		else `{city.ownerColorCount()} owner colours`

	return { caption = caption, swatches = swatches, youIndex = youIndex, youHex = youHex }
end

return MapViewModel
