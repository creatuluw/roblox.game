--!strict
-- src/shared/CityLogic.luau
-- Pure city-layout math for LeonTycoon's shared city: the 8x6 block grid, each block a 7x7
-- grid of 8x8-stud slabs, the district map and slab pricing. Engine-free on purpose, so
-- tests/city_logic.spec.luau runs it headlessly through Lune.
--
-- Layout: block (row, col) starts at world ((col-1)*72, (row-1)*72) studs, because one block
-- is 7 slabs (56 studs) wide plus a 16-stud road. Slab (x, y) inside a block starts at
-- ((x-1)*8, (y-1)*8) from the block origin, so its centre is that plus 4 studs.
--
-- The district map mirrors the content table in design/GAME_SPEC.md §3: Docks 8, Old Town 12,
-- Midtown 12, Uptown 10, Parkside 6 blocks (48 total, 2,352 slabs).

export type BandMix = {
	low: number,
	mid: number,
	high: number,
}

export type DistrictData = {
	id: string,
	stars: number,
	slabPrice: number,
	bandMix: BandMix,
}

-- A colour triple in 0..255. Engine-free on purpose: WorldGenPlan/WorldGen/the client convert it
-- to Color3 themselves, so this module (and its spec) never touches a Roblox datatype.
export type Rgb = {
	r: number,
	g: number,
	b: number,
}

-- Who owns which slab. Ids are CityLogic slab ids, values are Roblox userIds.
export type SlabOwners = { [string]: number }

--- Per-district look (LTY-26, GAME_SPEC §7 / ADR-014). `slabColor`/`slabMaterial` are the
--- paving of the block body, `edgeColor`/`edgeMaterial` the lot-line kerbs inside the block (the
--- 8x8 slab grid that WorldGenPlan draws), and `outlineColor` the tint of the block's floating
--- outline plate at aerial zoom. Material names are Roblox Enum.Material NAMES: the plan stays
--- engine-free, the engine half (CitySystem) maps them.
---
--- Kept field-for-field stable on purpose: WorldGenPlan accepts this table through its own
--- structural `CityLayout.districtTheme` hook, and luau-lsp wants that EXACT type. The street-level
--- kerb band therefore lives beside the theme, in `DistrictKerb` below, not inside it.
export type DistrictTheme = {
	id: string,
	slabMaterial: string,
	slabColor: Rgb,
	edgeMaterial: string,
	edgeColor: Rgb,
	outlineColor: Rgb,
}

--- The STREET-LEVEL kerb band of a district (LTY-26 / round-01 critic: street level had no district
--- read). It is the block's perimeter slab ring — the 8 studs of paving a player actually stands on
--- at the road edge — so it wears the district's identity colour: brick-red OldTown, cream Midtown,
--- slate Uptown, canal-teal Docks, park-green Parkside. A district whose own paving IS that colour
--- (OldTown, Midtown) wears a shade of it instead, or the band would vanish into the body; the
--- visibility rule (kerb vs body >= 24 in L1) is asserted in tests/city_logic.spec.luau.
export type DistrictKerb = {
	color: Rgb,
	material: string,
}

local BLOCKS_W = 8
local BLOCKS_H = 6
local SLABS_PER_SIDE = 7
local SLAB_STUDS = 8
local ROAD_STUDS = 16

local BLOCK_PITCH = SLABS_PER_SIDE * SLAB_STUDS + ROAD_STUDS
local SLAB_HALF = SLAB_STUDS / 2
local SLABS_PER_BLOCK = SLABS_PER_SIDE * SLABS_PER_SIDE
local BLOCK_COUNT = BLOCKS_W * BLOCKS_H
local SLAB_COUNT = BLOCK_COUNT * SLABS_PER_BLOCK

-- Block leases (R3/R9, LTY-15): a block is never sold whole, only leased at auction. The auction
-- list price — the floor every bid must reach — is derived from the block's district slab price
-- (GAME_SPEC §6) so a client can never pick its own floor:
--     lease list price = LEASE_LIST_MULTIPLE x district slab price
-- ★1 Docks 1,000 … ★5 Parkside 50,000. A starting default for playtest tuning, exactly like the
-- slab prices themselves (design/DECISIONS.md).
local LEASE_LIST_MULTIPLE = 2
-- R9: ★4/★5 blocks are premium land — lease-auction-only. Force auctions are allowed on ANY
-- block (see CityStoreLogic.canStartAuction); this threshold only gates voluntary lease auctions.
local PREMIUM_MIN_STARS = 4

-- The 2x2-block central park lives inside the Parkside district (rows 3-4, cols 4-5).
local PARK_ROW_MIN = 3
local PARK_ROW_MAX = 4
local PARK_COL_MIN = 4
local PARK_COL_MAX = 5

-- District ids in prestige order; keyed tables have no order, every list view needs this.
local DISTRICT_ORDER: { string } = { "Docks", "OldTown", "Midtown", "Uptown", "Parkside" }

-- GAME_SPEC §7 / ADR-014 palette. Mirrors WorldGenPlan.PALETTE deliberately: CityLogic is the
-- spec's data module and must answer "what colour is this district" without an engine, and both
-- modules are checked against §7 by their own specs.
local PALETTE = {
	brick = { r = 181, g = 72, b = 47 }, -- #B5482F
	cream = { r = 242, g = 232, b = 213 }, -- #F2E8D5
	slate = { r = 74, g = 85, b = 104 }, -- #4A5568
	canalTeal = { r = 46, g = 139, b = 139 }, -- #2E8B8B
	parkGreen = { r = 90, g = 143, b = 76 }, -- #5A8F4C
	brass = { r = 217, g = 164, b = 65 }, -- #D9A441
	asphalt = { r = 58, g = 63, b = 70 }, -- #3A3F46
}

-- Mirrors the district rows of design/GAME_SPEC.md §3 (blocks, stars, slab price, band mix).
local DISTRICTS: { [string]: DistrictData } = {
	Docks = {
		id = "Docks",
		stars = 1,
		slabPrice = 500,
		bandMix = { low = 0.6, mid = 0.3, high = 0.1 },
	},
	OldTown = {
		id = "OldTown",
		stars = 2,
		slabPrice = 1500,
		bandMix = { low = 0.45, mid = 0.35, high = 0.2 },
	},
	Midtown = {
		id = "Midtown",
		stars = 3,
		slabPrice = 4000,
		bandMix = { low = 0.3, mid = 0.4, high = 0.3 },
	},
	Uptown = {
		id = "Uptown",
		stars = 4,
		slabPrice = 10000,
		bandMix = { low = 0.2, mid = 0.4, high = 0.4 },
	},
	Parkside = {
		id = "Parkside",
		stars = 5,
		slabPrice = 25000,
		bandMix = { low = 0.1, mid = 0.35, high = 0.55 },
	},
}

-- What districtForBlock must produce, per design/GAME_SPEC.md §3. Checked at init so a
-- layout regression fails the gate instead of silently re-pricing the whole city.
local EXPECTED_DISTRICT_COUNTS: { [string]: number } = {
	Docks = 8,
	OldTown = 12,
	Midtown = 12,
	Uptown = 10,
	Parkside = 6,
}

local CityLogic = {}

CityLogic.BLOCKS_W = BLOCKS_W
CityLogic.BLOCKS_H = BLOCKS_H
CityLogic.SLABS_PER_SIDE = SLABS_PER_SIDE
CityLogic.SLAB_STUDS = SLAB_STUDS
CityLogic.ROAD_STUDS = ROAD_STUDS
CityLogic.EXPECTED_DISTRICT_COUNTS = EXPECTED_DISTRICT_COUNTS
CityLogic.PALETTE = PALETTE
CityLogic.LEASE_LIST_MULTIPLE = LEASE_LIST_MULTIPLE
CityLogic.PREMIUM_MIN_STARS = PREMIUM_MIN_STARS

--- True for the 2x2-block park at the city centre (rows 3-4, cols 4-5). The park blocks are
--- Parkside district blocks; park-owned decoration is a world-build concern, not a layout one.
function CityLogic.isParkCenter(row: number, col: number): boolean
	return row >= PARK_ROW_MIN
		and row <= PARK_ROW_MAX
		and col >= PARK_COL_MIN
		and col <= PARK_COL_MAX
end

--- Refusal reason when the target block is protected park land. Prose, not a terse code, because it
--- is the one refusal a player can trigger by standing in the middle of the map: the server shows it
--- verbatim (CitySystem CityBuySlabReply, QACommands `Slab.grant`/`Business.place`).
local PARK_PROTECTED_MESSAGE = "park blocks are protected"

CityLogic.PARK_PROTECTED_MESSAGE = PARK_PROTECTED_MESSAGE

--- True for a park block id ("B34" -> true), false for any other or malformed id.
function CityLogic.isParkBlock(block: string): boolean
	local row, col = CityLogic.parseBlockId(block)
	if row == nil or col == nil then
		return false
	end
	return CityLogic.isParkCenter(row, col)
end

--- True when the slab sits inside the protected 2x2 park ("B34:S11" -> true). Nothing may be built
--- or owned there: the park is the map's shared landmark, not buildable land (round-01 critic found
--- a business placed inside it). Malformed ids are false, not an error — callers use this as a guard
--- next to other id checks.
function CityLogic.isParkSlab(slab: string): boolean
	local block = CityLogic.blockOfSlab(slab)
	if block == nil then
		return false
	end
	return CityLogic.isParkBlock(block)
end

--- District id of the block at (row, col). Authoritative city map, rows top-to-bottom:
---   * col 8 (canal edge) and the station forecourt col 7 rows 1-2 -> Docks
---   * rows 1-2: west third OldTown, middle Midtown
---   * rows 3-4: col 1-2 OldTown, col 3-5 Parkside (park + west ring), col 6-7 Uptown
---   * rows 5-6: col 1 OldTown, col 2-4 Midtown, col 5-7 Uptown
--- Counts: Docks 8, OldTown 12, Midtown 12, Uptown 10, Parkside 6.
function CityLogic.districtForBlock(row: number, col: number): string
	if col == BLOCKS_W or (col == BLOCKS_W - 1 and row <= 2) then
		return "Docks"
	end
	if row <= 2 then
		if col <= 3 then
			return "OldTown"
		end
		return "Midtown"
	end
	if row <= 4 then
		if col <= 2 then
			return "OldTown"
		end
		if col <= 5 then
			return "Parkside"
		end
		return "Uptown"
	end
	if col == 1 then
		return "OldTown"
	end
	if col <= 4 then
		return "Midtown"
	end
	return "Uptown"
end

--- District data (stars, slab price, citizen band mix) for a district id, or nil.
function CityLogic.districtData(id: string): DistrictData?
	return DISTRICTS[id]
end

--- District ids in prestige order (cheapest first).
function CityLogic.districtOrder(): { string }
	return table.clone(DISTRICT_ORDER)
end

-- Block outline tint per district star rating: ★1 teal, ★2 brass, ★3 green, ★4 purple, ★5 brick.
-- Mirrors WorldGenPlan's STAR_COLORS so the 3D plates and the 2D CityMap read the same legend.
local STAR_OUTLINE_COLORS: { [number]: Rgb } = {
	[1] = PALETTE.canalTeal,
	[2] = PALETTE.brass,
	[3] = PALETTE.parkGreen,
	[4] = { r = 139, g = 75, b = 139 }, -- #8B4B8B
	[5] = PALETTE.brick,
}

-- The 2x2 central park wears park green, not Parkside's ★5 brick red: a brick-red plate over
-- grass read as bare dirt (V2 fix, mirrored here so a fresh paint pass cannot undo it).
local PARK_OUTLINE_COLOR: Rgb = PALETTE.parkGreen

-- LTY-26 district looks. Each district owns a material character from GAME_SPEC §7:
--   * OldTown  brick-red paving + brick-red kerb band, slate lot lines (the district's slate roofs)
--   * Midtown  cream plaster paving, cream kerb band, pale glass lot lines (the glass towers)
--   * Uptown   cool slate paving, slate kerb band, colder glass lot lines
--   * Docks    timber decking, canal-teal kerb band (the quay)
--   * Parkside park-green kerb band around pale paving (the park ring)
-- Every value is a §7 palette colour except the timber tone, which §7 only names as "timber", and
-- the two shaded kerbs (OldTown, Midtown) whose district paving is the identity colour itself: a
-- kerb in the exact same value as the 6 studs of paving behind it is not a kerb.
local DISTRICT_THEMES: { [string]: DistrictTheme } = {
	Docks = {
		id = "Docks",
		slabMaterial = "WoodPlanks",
		slabColor = { r = 165, g = 132, b = 94 },
		edgeMaterial = "Concrete",
		edgeColor = PALETTE.canalTeal,
		outlineColor = STAR_OUTLINE_COLORS[1],
	},
	OldTown = {
		id = "OldTown",
		slabMaterial = "Brick",
		slabColor = PALETTE.brick,
		edgeMaterial = "Slate",
		edgeColor = PALETTE.slate,
		outlineColor = STAR_OUTLINE_COLORS[2],
	},
	Midtown = {
		id = "Midtown",
		slabMaterial = "Concrete",
		slabColor = PALETTE.cream,
		edgeMaterial = "Glass",
		edgeColor = { r = 206, g = 222, b = 228 },
		outlineColor = STAR_OUTLINE_COLORS[3],
	},
	Uptown = {
		id = "Uptown",
		slabMaterial = "Slate",
		slabColor = { r = 104, g = 117, b = 138 },
		edgeMaterial = "Glass",
		edgeColor = { r = 170, g = 196, b = 214 },
		outlineColor = STAR_OUTLINE_COLORS[4],
	},
	Parkside = {
		id = "Parkside",
		slabMaterial = "Concrete",
		slabColor = { r = 238, g = 232, b = 212 },
		edgeMaterial = "Grass",
		edgeColor = PALETTE.parkGreen,
		outlineColor = STAR_OUTLINE_COLORS[5],
	},
}

-- Street-level kerb bands (LTY-26 / round-01 critic "no district identity from the street"). One
-- row per district, worn by the block's perimeter slab ring. Three districts wear their §7 identity
-- colour exactly (Docks teal, Uptown slate, Parkside green) because their paving is neutral; OldTown
-- and Midtown pave in the identity colour itself, so their kerb is one shade of it (#943A26 brick
-- red, #D4C8B2 cream) — a band at the body's own value is not a kerb. Materials give the band a
-- texture break on top of the colour (tests/city_logic.spec.luau asserts the L1 distance to the body
-- paving stays >= 24).
local DISTRICT_KERBS: { [string]: DistrictKerb } = {
	Docks = { color = PALETTE.canalTeal, material = "Concrete" },
	OldTown = { color = { r = 148, g = 58, b = 38 }, material = "Concrete" },
	Midtown = { color = { r = 212, g = 200, b = 178 }, material = "Concrete" },
	Uptown = { color = PALETTE.slate, material = "Slate" },
	Parkside = { color = PALETTE.parkGreen, material = "Grass" },
}

-- The 8 ownership colours (LTY-26). Vivid and far apart in hue on purpose: an owned block
-- outline has to be identifiable from the zoomed-out camera and in the 2D CityMap, next to
-- muted district tints and the §7 palette.
local OWNER_COLORS: { Rgb } = {
	{ r = 227, g = 61, b = 40 }, -- #E33D28
	{ r = 240, g = 138, b = 36 }, -- #F08A24
	{ r = 245, g = 197, b = 24 }, -- #F5C518
	{ r = 52, g = 168, b = 83 }, -- #34A853
	{ r = 30, g = 143, b = 224 }, -- #1E8FE0
	{ r = 123, g = 63, b = 228 }, -- #7B3FE4
	{ r = 224, g = 53, b = 155 }, -- #E0359B
	{ r = 18, g = 176, b = 176 }, -- #12B5B0
}

-- Hash moduli. Both are small enough that every intermediate product stays below 2^53, so the
-- result is bit-identical on every server and in every Lune run (no integer overflow, no RNG).
-- The 16-bit fold is a multiple of 8 on purpose: the palette index then steps by exactly one slot
-- per consecutive userId, so a lobby of friends never shares a colour.
local OWNER_HASH_MODULUS = 1000003
local OWNER_HASH_SPACE = 65536

--- District look for a district id, or nil for an unknown one.
function CityLogic.districtTheme(id: string): DistrictTheme?
	return DISTRICT_THEMES[id]
end

--- Roblox material NAME of a district's paving. Errors on an unknown district: a silent "Plastic"
--- fallback would hide a typo'd id behind a wrong-looking city.
function CityLogic.districtMaterial(id: string): string
	local theme = DISTRICT_THEMES[id]
	if theme == nil then
		error(`CityLogic.districtMaterial: no theme for district "{id}"`, 2)
	end
	return theme.slabMaterial
end

--- Roblox material NAME of a district's street-level kerb band. Errors on an unknown district.
function CityLogic.districtKerbMaterial(id: string): string
	local kerb = DISTRICT_KERBS[id]
	if kerb == nil then
		error(`CityLogic.districtKerbMaterial: no kerb for district "{id}"`, 2)
	end
	return kerb.material
end

--- Kerb-band colour of a district: the identity colour a player reads at street level. Errors on an
--- unknown district (never a silent fallback — a wrong kerb repaints 24 slabs per block).
function CityLogic.districtKerbColor(id: string): Rgb
	local kerb = DISTRICT_KERBS[id]
	if kerb == nil then
		error(`CityLogic.districtKerbColor: no kerb for district "{id}"`, 2)
	end
	return kerb.color
end

--- Star rating of a district id. Errors on an unknown district.
function CityLogic.districtStars(id: string): number
	local data = DISTRICTS[id]
	if data == nil then
		error(`CityLogic.districtStars: no district data for "{id}"`, 2)
	end
	return data.stars
end

--- Star rating of the block a block id names ("B34" -> Parkside -> 5). Errors on a bad id.
function CityLogic.blockStars(block: string): number
	local row, col = CityLogic.parseBlockId(block)
	if row == nil or col == nil then
		error(`CityLogic.blockStars: "{block}" is not a valid block id`, 2)
	end
	return CityLogic.districtStars(CityLogic.districtForBlock(row, col))
end

--- True when the block is premium land (★4/★5, R9): it can only be leased through an auction.
--- Errors on a malformed block id (blockStars is the authority on the star rating).
function CityLogic.isPremiumBlock(block: string): boolean
	return CityLogic.blockStars(block) >= PREMIUM_MIN_STARS
end

--- Auction list price (the bid floor) of a block lease, R9 / LTY-15: LEASE_LIST_MULTIPLE times the
--- block's district slab price. Server-derived on purpose — a client never sends a floor. Errors on
--- a malformed block id, because a silent 0 would let every bid pass the floor check.
function CityLogic.blockLeaseListPrice(block: string): number
	local row, col = CityLogic.parseBlockId(block)
	if row == nil or col == nil then
		error(`CityLogic.blockLeaseListPrice: "{block}" is not a valid block id`, 2)
	end
	local data = CityLogic.districtData(CityLogic.districtForBlock(row, col))
	if data == nil then
		error(`CityLogic.blockLeaseListPrice: no district data for block ({row}, {col})`, 2)
	end
	return data.slabPrice * LEASE_LIST_MULTIPLE
end

--- Outline plate tint of an un-owned block: the district's star colour, except the park blocks
--- which stay park green.
function CityLogic.blockOutlineColor(row: number, col: number): Rgb
	if CityLogic.isParkCenter(row, col) then
		return PARK_OUTLINE_COLOR
	end
	local theme = DISTRICT_THEMES[CityLogic.districtForBlock(row, col)]
	if theme == nil then
		error(`CityLogic.blockOutlineColor: no theme for block ({row}, {col})`, 2)
	end
	return theme.outlineColor
end

--- Outline plate tint of a district (the colour its free blocks wear).
function CityLogic.districtOutlineColor(id: string): Rgb
	local theme = DISTRICT_THEMES[id]
	if theme == nil then
		error(`CityLogic.districtOutlineColor: no theme for district "{id}"`, 2)
	end
	return theme.outlineColor
end

--- True for the perimeter ring of a block's 7x7 slab grid (24 slabs): the district-coloured kerb
--- that makes a block read as one unit from above.
function CityLogic.isBlockEdgeSlab(x: number, y: number): boolean
	if x < 1 or x > SLABS_PER_SIDE or y < 1 or y > SLABS_PER_SIDE then
		return false
	end
	return x == 1 or x == SLABS_PER_SIDE or y == 1 or y == SLABS_PER_SIDE
end

--- Index (1..#OWNER_COLORS) of a player's ownership colour. Deterministic in the userId alone:
--- the same player is the same colour on every server, in every session, without storing it.
function CityLogic.ownerColorIndex(userId: number): number
	local id = math.abs(math.floor(userId))
	-- Fold before multiplying so doubles stay exact (< 2^53) even for a 17-digit userId.
	local mixed = (id % OWNER_HASH_MODULUS) * 7919 + 17
	mixed = (mixed % OWNER_HASH_SPACE) * 31 + 7
	mixed = mixed % OWNER_HASH_SPACE
	return mixed % #OWNER_COLORS + 1
end

--- A player's ownership colour (block outlines on his blocks). Stable across servers/sessions.
function CityLogic.ownerColor(userId: number): Rgb
	return OWNER_COLORS[CityLogic.ownerColorIndex(userId)]
end

--- "#RRGGBB" of a player's ownership colour — for the map legend and diagnostics.
function CityLogic.ownerColorHex(userId: number): string
	local rgb = CityLogic.ownerColor(userId)
	return string.format("#%02X%02X%02X", rgb.r, rgb.g, rgb.b)
end

--- Number of ownership colours in the palette (8).
function CityLogic.ownerColorCount(): number
	return #OWNER_COLORS
end

--- Block id of a slab id ("B11:S23" -> "B11"), or nil for a malformed id.
function CityLogic.blockOfSlab(slab: string): string?
	local row, col = CityLogic.parseSlabId(slab)
	if row == nil or col == nil then
		return nil
	end
	return CityLogic.blockId(row, col)
end

--- Dominant owner per block: the userId holding the MOST slabs of that block. Ties go to the
--- lowest userId, so the tint never flickers between two equal owners. Blocks with no owned slab
--- are absent (they wear their district tint). Pure: the caller supplies the ownership map.
function CityLogic.blockOwners(owners: SlabOwners): { [string]: number }
	local tallies: { [string]: { [number]: number } } = {}
	for slabId, userId in owners do
		local block = CityLogic.blockOfSlab(slabId)
		if block ~= nil then
			local tally = tallies[block]
			if tally == nil then
				tally = {}
				tallies[block] = tally
			end
			tally[userId] = (tally[userId] or 0) + 1
		end
	end

	local result: { [string]: number } = {}
	for block, tally in tallies do
		local bestId: number? = nil
		local bestCount = 0
		for userId, count in tally do
			local incumbent = bestId
			if
				incumbent == nil
				or count > bestCount
				or (count == bestCount and userId < incumbent)
			then
				bestId = userId
				bestCount = count
			end
		end
		local winner = bestId
		if winner ~= nil then
			result[block] = winner
		end
	end
	return result
end

--- userId owning the most slabs of one block, or nil while the block has no owned slab.
function CityLogic.blockOwner(block: string, owners: SlabOwners): number?
	local byBlock = CityLogic.blockOwners(owners)
	return byBlock[block]
end

--- Block id: "B<row><col>", e.g. row 1 col 3 -> "B13".
function CityLogic.blockId(row: number, col: number): string
	if row < 1 or row > BLOCKS_H or col < 1 or col > BLOCKS_W then
		error(`CityLogic.blockId: ({row}, {col}) is outside the {BLOCKS_W}x{BLOCKS_H} grid`, 2)
	end
	return `B{row}{col}`
end

--- (row, col) of a block id, or nil when the id is malformed or out of the grid.
function CityLogic.parseBlockId(id: string): (number?, number?)
	local rowText, colText = string.match(id, "^B(%d)(%d)$")
	if rowText == nil or colText == nil then
		return nil
	end
	local row = tonumber(rowText)
	local col = tonumber(colText)
	if row == nil or col == nil then
		return nil
	end
	if row < 1 or row > BLOCKS_H or col < 1 or col > BLOCKS_W then
		return nil
	end
	return row, col
end

--- Slab id: "B<row><col>:S<x><y>", e.g. row 1 col 1, slab 1,1 -> "B11:S11".
function CityLogic.slabId(row: number, col: number, x: number, y: number): string
	if x < 1 or x > SLABS_PER_SIDE or y < 1 or y > SLABS_PER_SIDE then
		error(
			`CityLogic.slabId: slab ({x}, {y}) is outside the {SLABS_PER_SIDE}x{SLABS_PER_SIDE} block`,
			2
		)
	end
	return `{CityLogic.blockId(row, col)}:S{x}{y}`
end

--- (row, col, x, y) of a slab id, or nil when the id is malformed or out of range.
function CityLogic.parseSlabId(id: string): (number?, number?, number?, number?)
	local rowText, colText, xText, yText = string.match(id, "^B(%d)(%d):S(%d)(%d)$")
	if rowText == nil or colText == nil or xText == nil or yText == nil then
		return nil
	end
	local row = tonumber(rowText)
	local col = tonumber(colText)
	local x = tonumber(xText)
	local y = tonumber(yText)
	if row == nil or col == nil or x == nil or y == nil then
		return nil
	end
	if row < 1 or row > BLOCKS_H or col < 1 or col > BLOCKS_W then
		return nil
	end
	if x < 1 or x > SLABS_PER_SIDE or y < 1 or y > SLABS_PER_SIDE then
		return nil
	end
	return row, col, x, y
end

--- True when the string is a well-formed slab id inside the city grid.
function CityLogic.isValidSlabId(id: string): boolean
	return CityLogic.parseSlabId(id) ~= nil
end

--- List price of the slab's district. Errors on a malformed id: prices are economy data, a
--- silent 0 would let a bad id look free.
function CityLogic.slabPrice(slab: string): number
	local row, col = CityLogic.parseSlabId(slab)
	if row == nil or col == nil then
		error(`CityLogic.slabPrice: "{slab}" is not a valid slab id`, 2)
	end
	local data = CityLogic.districtData(CityLogic.districtForBlock(row, col))
	if data == nil then
		error(`CityLogic.slabPrice: no district data for block ({row}, {col})`, 2)
	end
	return data.slabPrice
end

--- World centre (x, z) of a slab in studs: block origin + slab origin + half a slab.
function CityLogic.slabCenterWorld(slab: string): (number, number)
	local row, col, x, y = CityLogic.parseSlabId(slab)
	if row == nil or col == nil or x == nil or y == nil then
		error(`CityLogic.slabCenterWorld: "{slab}" is not a valid slab id`, 2)
	end
	local worldX = (col - 1) * BLOCK_PITCH + (x - 1) * SLAB_STUDS + SLAB_HALF
	local worldZ = (row - 1) * BLOCK_PITCH + (y - 1) * SLAB_STUDS + SLAB_HALF
	return worldX, worldZ
end

--- Every block id in row-major order (row 1 first, left to right): 48 ids.
function CityLogic.allBlockIds(): { string }
	local ids: { string } = table.create(BLOCK_COUNT)
	for row = 1, BLOCKS_H do
		for col = 1, BLOCKS_W do
			table.insert(ids, CityLogic.blockId(row, col))
		end
	end
	return ids
end

--- Every slab id of a block, x-major: 49 ids, "B11:S11" first, "B11:S77" last.
function CityLogic.slabsOfBlock(block: string): { string }
	local row, col = CityLogic.parseBlockId(block)
	if row == nil or col == nil then
		error(`CityLogic.slabsOfBlock: "{block}" is not a valid block id`, 2)
	end
	local ids: { string } = table.create(SLABS_PER_BLOCK)
	for x = 1, SLABS_PER_SIDE do
		for y = 1, SLABS_PER_SIDE do
			table.insert(ids, CityLogic.slabId(row, col, x, y))
		end
	end
	return ids
end

--- Block count per district id, derived from districtForBlock (never hand-maintained).
function CityLogic.districtCounts(): { [string]: number }
	local counts: { [string]: number } = {}
	for row = 1, BLOCKS_H do
		for col = 1, BLOCKS_W do
			local id = CityLogic.districtForBlock(row, col)
			counts[id] = (counts[id] or 0) + 1
		end
	end
	return counts
end

--- Total slabs in the city (48 blocks x 49).
function CityLogic.slabCount(): number
	return SLAB_COUNT
end

-- Init validation: the map must reproduce design/GAME_SPEC.md §3 block counts, and every
-- district must be reachable from the data table. Fails module load (and the gate) if not.
local function validate(): ()
	local counts = CityLogic.districtCounts()
	local total = 0
	for id, expected in EXPECTED_DISTRICT_COUNTS do
		local got = counts[id] or 0
		total += got
		if got ~= expected then
			error(`CityLogic: district "{id}" has {got} blocks, expected {expected}`)
		end
		if DISTRICTS[id] == nil then
			error(`CityLogic: district "{id}" has no data row`)
		end
		if DISTRICT_THEMES[id] == nil then
			error(`CityLogic: district "{id}" has no theme row`)
		end
		if DISTRICT_KERBS[id] == nil then
			error(`CityLogic: district "{id}" has no kerb row`)
		end
	end
	for id in counts do
		if EXPECTED_DISTRICT_COUNTS[id] == nil then
			error(`CityLogic: district "{id}" is not in EXPECTED_DISTRICT_COUNTS`)
		end
	end
	if total ~= BLOCK_COUNT then
		error(`CityLogic: districts cover {total} blocks, expected {BLOCK_COUNT}`)
	end
end

validate()

return CityLogic
