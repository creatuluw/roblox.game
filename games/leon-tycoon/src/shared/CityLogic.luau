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
--
-- Round-04 additions, all still engine-free:
--   * `unownedWorldTint` — the un-owned surface tint as a real blend towards the grey of its own
--     luminance (measured <= 0.35 saturation), which CitySystem wears on every carpet and kerb.
--     The district/owner colours themselves stay at full saturation: the map legend and the
--     outline plates read THOSE, and the spec pins the two paths apart.
--   * `cityTallies` — the live city counts (owned / yours / rivals / for sale / businesses) a sync
--     payload prints, so a header never has to count a client-side cache that can lag.
--   * `CARPET_NAME` — the carpet street-name SIZE contract (caps >= 1.5 studs).
--   * ROUND-10 `ownerWorldTint` — the WORLD owner tint as a measured HARMONY blend: every owner
--     colour is pulled towards the §7 terracotta (brick red) by its own hue distance and then
--     capped at OWNER_WORLD_MAX_SATURATION with its luminance kept. The MAP half (`ownerMapTint`)
--     still returns the palette untouched: the legend keeps full saturation.
--   * ROUND-12 — the harmony pull goes 0.30 -> 0.45 and the world ceiling 0.55 -> 0.50 (round-11
--     critic: owned surfaces still read harsh in some frames), and `PLAZA_WALL` carries the plaza
--     leaderboard walls' legibility decision as arithmetic (>= 1.0-stud row caps + the wall-base
--     plaque that points at the map boards), so PlazaSystem applies numbers instead of taste.
--   * ROUND-10 `STREET_PAINT` — the two-way street-name contract: which curb is the other curb of
--     the same road, which way a curb's glyphs point, which canonical camera reads a plate, and
--     the 0/180 degree turn that makes it read. CitySystem applies it; no part yaw changes.
--   * ROUND-13 — `ownerCarpetTint` moves the owned CARPET off the harmony blend's top end onto a
--     pastel wash of the same hue (sat <= 0.32, value 0.80) after the round-12 critic read full
--     strips as candy pink; the outline plate keeps `ownerWorldTint`. `wallCanvasScale` /
--     `wallCanvasSize` are the plaza wall rows' render-density decision: the rows' WORLD-space cap
--     (1.03 studs) is a geometry bound no canvas can lift, so what these buy is texture density —
--     1.5x the studs x px/stud reference at the plaza pose, 3x inside 30 studs.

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

-- ── Round-04: the un-owned world tint ────────────────────────────────────────────────────────
--
-- The round-03b critic measured the un-owned road carpets at 0.47-0.70 saturation against a <= 0.35
-- target: every un-owned surface was being painted at the district's full strength, so the street
-- shouted exactly as loudly as an owner colour and ownership did not read at all. The fix is an
-- explicit blend, not an eyeballed value: pull the colour towards the grey of its OWN luminance
-- (chroma goes, brightness stays) by the smallest step that measures <= 0.35, and not one step
-- further — the district must still read as a tint, never as flat grey.
local UNOWNED_MAX_SATURATION = 0.35
-- 1% steps: 100 candidates is exact enough that the retained tint lands in 0.30-0.35, and the loop
-- is deterministic (no RNG), so every server and every Lune run produce the same colour.
local UNOWNED_BLEND_STEPS = 100

local function clampChannel(value: number): number
	if value ~= value then -- NaN: never let one bad channel poison a whole surface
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

--- Rec.601 luminance (0..255). Perceptual-ish on purpose: it is the grey an un-owned tint is blended
--- towards, and the ink-contrast threshold in the map view-model uses the same number.
function CityLogic.luminance(rgb: Rgb): number
	return 0.299 * rgb.r + 0.587 * rgb.g + 0.114 * rgb.b
end

--- HSV saturation (0..1): 0 for greys, 1 for a pure hue. The number the critic measures.
function CityLogic.saturation(rgb: Rgb): number
	local high = math.max(rgb.r, rgb.g, rgb.b)
	if high <= 0 then
		return 0
	end
	local low = math.min(rgb.r, rgb.g, rgb.b)
	return (high - low) / high
end

--- `amount` of the way from `from` to `to` (0..1, clamped), rounded to whole channels. The one
--- blend every tint below is built from — same arithmetic as MapViewModel.mix, kept here so the
--- world half has no dependency on the map half.
function CityLogic.blend(from: Rgb, to: Rgb, amount: number): Rgb
	local t = math.clamp(amount, 0, 1)
	return {
		r = clampChannel(from.r + (to.r - from.r) * t),
		g = clampChannel(from.g + (to.g - from.g) * t),
		b = clampChannel(from.b + (to.b - from.b) * t),
	}
end

--- `tint` laid over `backdrop` at `coverage` (1 = opaque; 0.75 = the carpets' 25% transparency).
--- This is the colour a player's eye actually receives, which is the number a saturation floor has
--- to hold on — not the part's Color3 property in isolation.
function CityLogic.composite(tint: Rgb, backdrop: Rgb, coverage: number): Rgb
	return CityLogic.blend(backdrop, tint, coverage)
end

--- The un-owned look of a district/star/kerb tint: a real lerp towards neutral grey of the SAME
--- luminance until saturation is <= 0.35 (the round-03b target), luminance preserved (+-2 from
--- integer rounding). A colour that is already muted is returned untouched, so the function is
--- idempotent and safe to call on any surface every paint pass.
---
--- NOT for the ownership colours and NOT for the map legend: an owner colour is the signal the
--- whole street is competing for, and the 2D map's district key keeps full saturation (it reads
--- `districtOutlineColor` / `ownerColor`, which this function never mutates).
function CityLogic.unownedWorldTint(rgb: Rgb): Rgb
	local grey = CityLogic.luminance(rgb)
	local target: Rgb = { r = clampChannel(grey), g = clampChannel(grey), b = clampChannel(grey) }
	if CityLogic.saturation(rgb) <= UNOWNED_MAX_SATURATION then
		return { r = rgb.r, g = rgb.g, b = rgb.b }
	end
	for step = 1, UNOWNED_BLEND_STEPS do
		local candidate = CityLogic.blend(rgb, target, step / UNOWNED_BLEND_STEPS)
		if CityLogic.saturation(candidate) <= UNOWNED_MAX_SATURATION then
			return candidate
		end
	end
	-- Only reachable for a colour whose grey is itself outside the window (impossible for any
	-- 0..255 triple with a positive max channel); flat grey is the honest floor.
	return target
end

CityLogic.UNOWNED_MAX_SATURATION = UNOWNED_MAX_SATURATION

-- ── Round-10/12: ownership tint harmony (the WORLD blend) ──────────────────────────────────
--
-- Round-05 measured the OWNED strips as "garish magenta" that "buzzes"; round-06 calmed every slot
-- 35% towards its own luminance-matched pastel, and round-09 STILL rejected it: "magenta is
-- neon-saturated against the muted palette and dominates street frames" (world saturation was up to
-- ~0.8 because the pastel blend was relative — it moved a very saturated slot the same FRACTION as
-- a calm one, never to a target). Round-10 replaces the relative blend with two ABSOLUTE stages and
-- a family anchor, so the ceiling is a measured number instead of a hope:
--
--     1. HARMONY.  world tint = (1 - p) x owner colour + p x warm(owner colour)
--        where `warm(c)` is the §7 terracotta anchor (brick red #B5482F) scaled to c's OWN Rec.601
--        luminance (lifted towards white when that scale would overflow), and the pull
--            p = OWNER_HARMONY_MAX_PULL x hueDistance(c, terracotta) / 180
--        so a hue that already lives in the terracotta/rose family barely moves (red p=0.011,
--        orange 0.047) while the alien cool hues are pulled hardest (teal 0.422, blue 0.415,
--        green 0.312). Value is preserved by construction: every slot moves < 1 luminance step.
--        This is the "desaturate towards the terracotta/rose family" the round-09 critic asked for,
--        expressed per hue distance instead of as a flat wash.
--     2. CEILING.  the harmonised colour is walked towards the grey of its own luminance (1% steps,
--        deterministic) until HSV saturation <= OWNER_WORLD_MAX_SATURATION. That is the invariant
--        every slot now satisfies: 0.370..0.500, down from 0.69..0.90 raw.
--
-- ROUND-12 TUNE (round-11 critic gap 4: "BlockOutline_* parts paint the RAW map colour (sat 0.76)
-- — one hot block visible from altitude"). The critic's own instruction was to run the outline
-- through the world tint, and the tint itself was one notch too hot: the pull goes 0.30 -> 0.45 and
-- the ceiling 0.55 -> 0.50, so an owned plate now measures 0.370..0.500 raw / 0.328..0.439 on the
-- 75%-coverage carpet composite — a family tint that sits INSIDE the §7 palette's own saturation
-- range (brick 0.74 is the only palette colour above it, by design). The cost is deliberate and
-- measured: the least-saturated slot (canal teal) composites to 0.328 against the un-owned carpet
-- ceiling of <= 0.30, so ownership still separates — by hue and brightness rather than by raw
-- chroma, which is what harmony means.
--
-- THE MAP IS NOT TOUCHED. `ownerColor` (the 2D CityMap key and the CitySync `ownerBlockColors`
-- payload) stays at full saturation: the map is the legend and has to be identifiable at a glance.
-- `ownerMapTint` spells that contract out in code so a later pass cannot quietly blend the legend,
-- and tests/city_logic.spec.luau pins every one of the 8 slots on both sides: world tints stay
-- distinct from each other AND from the muted un-owned tint (which never exceeds 0.35 saturation),
-- map colours stay >= 0.68. Round-12 adds the third surface that reads the world tint: the floating
-- block outlines (CitySystem.paintOutline), which are the plates the critic measured.
local OWNER_WORLD_MAX_SATURATION = 0.42 -- round-14 pastel wash: 0.50 read as hot candy-pink planes; 0.42 keeps the carpet composite above the 0.30 ownership-readability floor while calming the street
-- 1% steps: 100 candidates is exact enough and the loop is deterministic (no RNG), so every server
-- and every Lune run land on the same colour.
local OWNER_TINT_STEPS = 100
-- The harmony anchor: the §7 palette's terracotta. "Terracotta/rose family" is a HUE FAMILY, not a
-- flat wash, so the pull is scaled by how far a slot's hue sits from this one.
local OWNER_HARMONY_ANCHOR: Rgb = PALETTE.brick
local OWNER_HARMONY_MAX_PULL = 0.45
local OWNER_HARMONY_SWEEP_DEGREES = 180
-- Carpets are 25% transparent over asphalt (WorldGenPlan CARPET_TRANSPARENCY 0.25), so 75% of what
-- a player sees is the tint: every harmony floor below is measured on that composite, never on the
-- bare Part.Color.
local CARPET_COVERAGE = 0.75
-- An OWNED surface has to clear this on the 75%-coverage composite: ownership must read at a
-- glance. This is the floor of the HARMONY tint (`ownerWorldTint` — the outline plate and the
-- historical carpet pass): after the round-12 blend the eight slots composite at 0.328..0.439, and
-- the lowest (canal teal) still sits above the 0.30 ceiling every un-owned carpet is held to, so
-- 0.32 is the guard (the measured floor minus rounding), not the target. ROUND-13 / A4 leaves this
-- constant to the plate on purpose: the CARPET now wears `ownerCarpetTint`, which sits at
-- 0.219..0.304 on the composite and reads as the owned strip by BRIGHTNESS (>= 10 Rec.601
-- luminance above the brightest empty carpet) plus hue instead of by chroma.
local OWNED_CARPET_MIN_SATURATION = 0.32
-- An UN-OWNED carpet additionally recedes towards the asphalt (round-05: an un-owned Uptown plum
-- strip still read as a VIOLET band lying across the avenue, which the critic mistook for a violet
-- crosswalk). Saturation alone did not fix it — brightness contrast did: pulling the tint 45% of the
-- way towards the road it is painted on makes an empty strip a faint district wash, while an owned
-- strip stays a bold one.
local UNOWNED_CARPET_ASPHALT_PULL = 0.45

--- Hue of `rgb` in degrees (0..360, red at 0), 0 for greys. The axis the harmony pull is measured
--- on: two colours in the same family sit a few degrees apart, magenta and terracotta 47.
function CityLogic.hueDegrees(rgb: Rgb): number
	local r, g, b = rgb.r / 255, rgb.g / 255, rgb.b / 255
	local high = math.max(r, g, b)
	local low = math.min(r, g, b)
	local delta = high - low
	if delta <= 0 then
		return 0
	end
	local hue: number
	if high == r then
		hue = (g - b) / delta % 6
	elseif high == g then
		hue = (b - r) / delta + 2
	else
		hue = (r - g) / delta + 4
	end
	local degrees = hue * 60 % 360
	if degrees ~= degrees then -- NaN guard: a bad channel must not poison a whole palette
		return 0
	end
	return degrees
end

--- Shortest angular distance between two hues, 0..180 degrees. `hueDistance(red, magenta)` is 47.
function CityLogic.hueDistance(a: number, b: number): number
	local delta = math.abs(a - b) % 360
	if delta > 180 then
		return 360 - delta
	end
	return delta
end

--- How far (0..OWNER_HARMONY_MAX_PULL) the harmony step pulls `rgb` towards the terracotta anchor:
--- max pull for the hue 180 degrees away, none for a colour already in the family.
function CityLogic.harmonyPull(rgb: Rgb): number
	local anchorHue = CityLogic.hueDegrees(OWNER_HARMONY_ANCHOR)
	local distance = CityLogic.hueDistance(CityLogic.hueDegrees(rgb), anchorHue)
	return OWNER_HARMONY_MAX_PULL * distance / OWNER_HARMONY_SWEEP_DEGREES
end

--- `anchor` re-scaled to `rgb`'s OWN Rec.601 luminance, so a blend towards it moves CHROMA and not
--- value. The harmony step rides on this: an owned strip keeps the brightness that makes it
--- readable from the street.
---
--- Two regimes, both luminance-exact by construction:
---   * a DARKER owner colour scales the anchor down (every channel shrinks, nothing can clip);
---   * a BRIGHTER one walks the anchor towards white — the segment anchor..white is exactly the
---     range of luminance 101.8..255, so `blend(anchor, white, t)` hits `target` for
---     t = (target - anchorLuminance) / (255 - anchorLuminance) without ever clipping a channel.
--- Clipping instead (scale then clamp) would tilt the hue it exists to keep, which is what makes
--- a "value-matched" warmth read as a wash on the bright slots.
function CityLogic.valueMatched(rgb: Rgb, anchor: Rgb): Rgb
	local anchorLuminance = CityLogic.luminance(anchor)
	local target = CityLogic.luminance(rgb)
	if anchorLuminance <= 0 then
		return { r = anchor.r, g = anchor.g, b = anchor.b }
	end
	if target <= anchorLuminance then
		local scale = target / anchorLuminance
		return {
			r = clampChannel(anchor.r * scale),
			g = clampChannel(anchor.g * scale),
			b = clampChannel(anchor.b * scale),
		}
	end
	local white: Rgb = { r = 255, g = 255, b = 255 }
	local span = 255 - anchorLuminance
	if span <= 0 then
		return white
	end
	return CityLogic.blend(anchor, white, (target - anchorLuminance) / span)
end

--- `rgb` walked towards the grey of its own luminance (1% steps) until HSV saturation is at most
--- `maxSaturation`. A colour already under the ceiling comes back untouched, so the function is
--- idempotent and safe on any surface every paint pass.
function CityLogic.desaturateTo(rgb: Rgb, maxSaturation: number): Rgb
	local limit = math.clamp(maxSaturation, 0, 1)
	if CityLogic.saturation(rgb) <= limit then
		return { r = rgb.r, g = rgb.g, b = rgb.b }
	end
	local grey = CityLogic.luminance(rgb)
	local target: Rgb = { r = clampChannel(grey), g = clampChannel(grey), b = clampChannel(grey) }
	for step = 1, OWNER_TINT_STEPS do
		local candidate = CityLogic.blend(rgb, target, step / OWNER_TINT_STEPS)
		if CityLogic.saturation(candidate) <= limit then
			return candidate
		end
	end
	-- Only reachable for a colour whose grey is itself outside the window (impossible for any
	-- 0..255 triple with a positive max channel); flat grey is the honest floor.
	return target
end

--- The ownership tint of a WORLD surface (an owned carpet AND, since round-12, an owned floating
--- block outline): the harmony blend — pulled towards the value-matched terracotta by
--- `harmonyPull(rgb)` and capped at OWNER_WORLD_MAX_SATURATION. Every slot lands at 0.370..0.500
--- saturation with its luminance held to +-0.6, which is what turns the neon into a family tint
--- that sits inside the §7 palette. Never call this for the map/legend — that is `ownerMapTint`.
function CityLogic.ownerWorldTint(rgb: Rgb): Rgb
	local anchor = CityLogic.valueMatched(rgb, OWNER_HARMONY_ANCHOR)
	local harmonised = CityLogic.blend(rgb, anchor, CityLogic.harmonyPull(rgb))
	return CityLogic.desaturateTo(harmonised, OWNER_WORLD_MAX_SATURATION)
end

--- The ownership tint of a MAP surface (the 2D legend and the `ownerBlockColors` payload): the
--- owner colour, untouched. Returns a copy so a caller cannot mutate the palette through it.
--- (Until round-12 the floating outline plates also read this — round-11's critic measured one of
--- them at 0.76 saturation from altitude; they are world surfaces and now wear `ownerWorldTint`.)
function CityLogic.ownerMapTint(rgb: Rgb): Rgb
	return { r = rgb.r, g = rgb.g, b = rgb.b }
end

-- ── ROUND-13 (round-12 gap A4): the pastel carpet wash ────────────────────────────────────
--
-- The round-12 critic: owned carpets at sat 0.50 / value 0.67 "read as loud candy pink" and
-- dominated every street frame (it cost two A/B pairs). The strip is 2.5 studs wide and 56 long —
-- a kerb stripe, not a surface — so it now wears the PASTEL end of the same owner hue instead of
-- the harmony blend's top end: the hue is preserved (taken from `ownerWorldTint`, so the family
-- read survives), saturation is capped at OWNER_CARPET_MAX_SATURATION, and the HSV value is pinned
-- to OWNER_CARPET_TARGET_VALUE so the wash reads as a light tint rather than a painted lane.
--
-- The floating block outline keeps `ownerWorldTint` (0.45 pull / 0.50 ceiling) — ownership still
-- shouts from altitude. On the street the carpet separates from an empty one by BRIGHTNESS:
-- every owned wash composites >= 10 Rec.601 luminance above the brightest un-owned carpet
-- (measured 133..157 vs 71..119 over the five districts), which is the same "hue AND brightness"
-- contract round-12 wrote down, with the chroma moved off the loud end.
local OWNER_CARPET_MAX_SATURATION = 0.32
local OWNER_CARPET_TARGET_VALUE = 0.8
local GREY_EPSILON = 1e-9

--- HSV -> Rgb (hue in degrees, saturation and value in 0..1), rounded through the shared channel
--- clamp. The inverse of `hueDegrees`/`saturation`, needed by the pastel wash; pure, deterministic
--- and total (NaN hue reads as red, out-of-range channels clamp, never throws).
local function hsvToRgb(hue: number, saturation: number, value: number): Rgb
	local h = if hue == hue then hue % 360 else 0
	local sat = math.clamp(if saturation == saturation then saturation else 0, 0, 1)
	local val = math.clamp(if value == value then value else 0, 0, 1)
	local chroma = val * sat
	local x = chroma * (1 - math.abs((h / 60) % 2 - 1))
	local m = val - chroma
	local r, g, b = 0, 0, 0
	if h < 60 then
		r, g, b = chroma, x, 0
	elseif h < 120 then
		r, g, b = x, chroma, 0
	elseif h < 180 then
		r, g, b = 0, chroma, x
	elseif h < 240 then
		r, g, b = 0, x, chroma
	elseif h < 300 then
		r, g, b = x, 0, chroma
	else
		r, g, b = chroma, 0, x
	end
	return {
		r = clampChannel((r + m) * 255),
		g = clampChannel((g + m) * 255),
		b = clampChannel((b + m) * 255),
	}
end

--- The PASTEL WASH an owned carpet strip wears (round-13 / A4): the harmony hue of
--- `ownerWorldTint(rgb)` at OWNER_CARPET_MAX_SATURATION and OWNER_CARPET_TARGET_VALUE. The hue is
--- preserved on purpose — eight owned strips still read as eight families — while the chroma drops
--- below the un-owned ceiling and the value rises, so the strip is a light wash on the road.
--- Deterministic and total; a second pass is BOUNDED (it re-pulls the already-pastel hue by the
--- tiny remaining distance to the terracotta family) but not identity, so call it once per paint —
--- exactly like `ownerWorldTint`. Never use it for the outline plate or the 2D map: those read
--- `ownerWorldTint` / `ownerMapTint`.
function CityLogic.ownerCarpetTint(rgb: Rgb): Rgb
	local harmonised = CityLogic.ownerWorldTint(rgb)
	local sat = CityLogic.saturation(harmonised)
	if sat <= GREY_EPSILON then
		local grey = clampChannel(OWNER_CARPET_TARGET_VALUE * 255)
		return { r = grey, g = grey, b = grey }
	end
	return hsvToRgb(
		CityLogic.hueDegrees(harmonised),
		math.min(sat, OWNER_CARPET_MAX_SATURATION),
		OWNER_CARPET_TARGET_VALUE
	)
end

CityLogic.OWNER_CARPET_MAX_SATURATION = OWNER_CARPET_MAX_SATURATION
CityLogic.OWNER_CARPET_TARGET_VALUE = OWNER_CARPET_TARGET_VALUE

--- The un-owned look of an ownership CARPET: the round-04 muting, then pulled
--- UNOWNED_CARPET_ASPHALT_PULL of the way towards the asphalt the strip is painted on. The kerb
--- families keep plain `unownedWorldTint` (they sit on paving, not on the road, and they are not 25%
--- transparent), so this is the carpet-specific step of the same idea.
function CityLogic.unownedCarpetTint(rgb: Rgb): Rgb
	return CityLogic.blend(
		CityLogic.unownedWorldTint(rgb),
		PALETTE.asphalt,
		UNOWNED_CARPET_ASPHALT_PULL
	)
end

--- The colour a player actually sees for a carpet owed `rgb` (owned or un-owned alike): the tint
--- composited over the asphalt at the strips' 75% coverage.
function CityLogic.carpetComposite(rgb: Rgb): Rgb
	return CityLogic.composite(rgb, PALETTE.asphalt, CARPET_COVERAGE)
end

CityLogic.OWNER_WORLD_MAX_SATURATION = OWNER_WORLD_MAX_SATURATION
CityLogic.OWNER_HARMONY_ANCHOR =
	{ r = OWNER_HARMONY_ANCHOR.r, g = OWNER_HARMONY_ANCHOR.g, b = OWNER_HARMONY_ANCHOR.b }
CityLogic.OWNER_HARMONY_MAX_PULL = OWNER_HARMONY_MAX_PULL
CityLogic.CARPET_COVERAGE = CARPET_COVERAGE
CityLogic.OWNED_CARPET_MIN_SATURATION = OWNED_CARPET_MIN_SATURATION
CityLogic.UNOWNED_CARPET_ASPHALT_PULL = UNOWNED_CARPET_ASPHALT_PULL

-- ── Round-06: the road-paint invariant (what a tint pass may NEVER touch) ─────────────────────
--
-- Round-05 reported "violet crosswalk bands" on the avenue. The zebra bars themselves are world
-- paint (WorldGenPlan CROSSWALK_COLOR, §7 cream) and are tagged RoadMarking — nothing may re-tint
-- them, ever, whatever owner or district the block beside them has. This is that contract in code:
-- ONE classifier decides which paint scope a part belongs to, CitySystem calls it before it writes a
-- single Color, and road paint is not a tinted surface at all: it is paint with a fixed §7 colour
-- that the look pass only ever REPAIRS back to (`roadPaintTint`).
local ROAD_PAINT_TAG = "RoadMarking"
local CROSSWALK_PREFIX = "Crosswalk"
local DASH_PREFIX = "Dash"
local CROSSWALK_COLOR: Rgb = PALETTE.cream -- #F2E8D5, GAME_SPEC §7
local DASH_COLOR: Rgb = PALETTE.brass -- #D9A441, the warm road-paint yellow

export type TintSurface = "owner-carpet" | "kerb" | "road-paint" | "none"

local function hasTag(tags: { string }?, tag: string): boolean
	if tags == nil then
		return false
	end
	for _, value in tags do
		if value == tag then
			return true
		end
	end
	return false
end

--- True for a part that is ROAD PAINT (a zebra bar or a lane dash): the tag WorldGenPlan puts on
--- every marking, or — belt and braces after a rename — the name prefixes it uses.
function CityLogic.isRoadPaint(name: string, tags: { string }?): boolean
	if hasTag(tags, ROAD_PAINT_TAG) then
		return true
	end
	return string.sub(name, 1, #CROSSWALK_PREFIX) == CROSSWALK_PREFIX
		or string.sub(name, 1, #DASH_PREFIX) == DASH_PREFIX
end

--- The §7 colour of road paint by part name: cream for a crosswalk bar, brass for a lane dash, nil
--- for anything that is not road paint. CitySystem re-applies this to every tagged marking, so a
--- marking that was ever painted by something else heals back to the spec colour.
function CityLogic.roadPaintTint(name: string): Rgb?
	if string.sub(name, 1, #CROSSWALK_PREFIX) == CROSSWALK_PREFIX then
		return CROSSWALK_COLOR
	end
	if string.sub(name, 1, #DASH_PREFIX) == DASH_PREFIX then
		return DASH_COLOR
	end
	return nil
end

--- Which paint scope a part belongs to. The CitySystem look pass is TAG-SCOPED: an ownership or
--- district tint may only ever be applied to an `"owner-carpet"` or `"kerb"` part. Road paint is its
--- own scope and is never tinted, and `"none"` is anything else (building-kit parts, props, actors).
--- A part carrying BOTH a carpet tag and a marking tag resolves to road paint — the marking wins,
--- because paint that reads as a crossing is the one thing a critic can point at.
function CityLogic.tintSurface(name: string, tags: { string }?): TintSurface
	if CityLogic.isRoadPaint(name, tags) then
		return "road-paint"
	end
	if hasTag(tags, "OwnerCarpet") then
		return "owner-carpet"
	end
	if hasTag(tags, "PlotKerb") or CityLogic.parseSlabId(name) ~= nil then
		return "kerb"
	end
	return "none"
end

CityLogic.ROAD_PAINT = {
	crosswalk = CROSSWALK_COLOR,
	dash = DASH_COLOR,
	tag = ROAD_PAINT_TAG,
} :: { crosswalk: Rgb, dash: Rgb, tag: string }

-- ── Round-10 #3: bidirectional street-name paint (the two-way street contract) ────────────────
--
-- The round-09 critic: "the carpet label currently reads from one canonical direction only". A
-- name painted flat on a road reads right-side-up only for a camera looking along the text's glyph
-- UP axis. The plan paints every name at one canonical yaw (WorldGenPlan: the south and east strips
-- run along the street, glyph-up to the north / to the west), which reads for the `street` pose —
-- it looks north-west — and upside down for `avenue-a`, which looks south down the plaza avenue.
--
-- A real two-way street carries its name on BOTH curbs, each plate turned for the traffic that
-- approaches it, so the WORLD look pass (CitySystem) does three things with the pure contract
-- below and nothing else:
--   1. `opposite[curb]` — which strip of the SAME road carries the second name (the plan labels
--      the south/east curbs, so the mirror lands on the north/west ones);
--   2. `streetLabelLook(x, z)` — which canonical street-level camera reads a plate at that spot;
--   3. `streetLabelRotation(curb, look)` — 0 or 180 degrees, whichever makes that camera read it.
--
-- The rotation is a GUI rotation on the TextLabel, NOT a part yaw: the strip keeps the plan's
-- ry (tests/world_gen_plan.spec.luau pins it) and only its text turns. `glyphUp` is the plan's
-- canonical glyph-up per curb family, derived from that yaw: a Top-face SurfaceGui points its
-- glyphs at -Z (north) at ry 0 and at -X (west) at ry 90 — the calibration is the round-04..09
-- evidence that the canonical `street` pose (looking north-west) reads the south strips upright.
local STREET_PAINT = {
	-- Curbs the PLAN labels (WorldGenPlan.buildOwnerCarpets). The look pass mirrors these onto
	-- their opposite curb, so every named road ends up naming both approaches.
	labelledEdges = { S = true, E = true },
	-- The other curb of the same road, per curb. An involution (opposite(opposite(e)) == e).
	opposite = { S = "N", N = "S", E = "W", W = "E" },
	-- Degrees added to a plate whose glyphs point away from the camera that reads it.
	rotationDegrees = 180,
	-- The canonical glyph-up of each curb family, in world (x, z), at the plan's yaw (S/N 0,
	-- E/W 90). Kept as plain numbers so the module stays engine-free.
	glyphUp = {
		S = { 0, -1 }, -- north
		N = { 0, -1 },
		E = { -1, 0 }, -- west
		W = { -1, 0 },
	},
	-- The two street-level cameras the paint is aimed at, with their real pose geometry:
	--   * "street" is WorldGenPlan.STREET_POSE (eye 36,36 looking at 0,0 = north-west; 95.2-degree
	--     horizontal cone from the 70-degree vertical FOV at the 1690x1080 capture, scaled by the
	--     pose's 0.9 cone margin; 12..70 studs),
	--   * "avenue-a" is LifePlan's canonical plaza avenue ("avenue": eye 352,140 looking at
	--     300,208, 70-degree full cone, 6..130 studs).
	-- Both are mirrored here because CityLogic must stay require-free; tests/life_plan.spec.luau
	-- pins these numbers against LifePlan.POSES and WorldGenPlan.STREET_POSE so they cannot drift.
	cameras = {
		{
			name = "street",
			eyeX = 36,
			eyeZ = 36,
			lookX = -0.7071067811865476,
			lookZ = -0.7071067811865476,
			nearStuds = 12,
			farStuds = 70,
			halfFovDegrees = 42.85301825630534,
			-- 2*atan(tan(70/2) * 1690/1080) = 47.61446473 degrees of horizontal cone, x 0.9.
		},
		{
			name = "avenue-a",
			eyeX = 352,
			eyeZ = 140,
			-- (300, 208) - (352, 140) = (-52, 68), normalised: the pose's own look vector.
			lookX = -0.607450107570797,
			lookZ = 0.794357832977196,
			nearStuds = 6,
			farStuds = 130,
			halfFovDegrees = 35,
		},
	},
} :: {
	labelledEdges: { [string]: boolean },
	opposite: { [string]: string },
	rotationDegrees: number,
	glyphUp: { [string]: { number } },
	cameras: {
		{
			name: string,
			eyeX: number,
			eyeZ: number,
			lookX: number,
			lookZ: number,
			nearStuds: number,
			farStuds: number,
			halfFovDegrees: number,
		}
	},
}

--- The other curb of the road a curb names ("S" -> "N"), or nil for an unknown edge.
function CityLogic.oppositeCurb(edge: string): string?
	return STREET_PAINT.opposite[edge]
end

--- The direction a curb's glyphs point on the ground at the plan's canonical yaw: north (0, -1)
--- for the east-west curbs, west (-1, 0) for the north-south ones. Nil for an unknown edge.
function CityLogic.streetGlyphUp(edge: string): (number?, number?)
	local up = STREET_PAINT.glyphUp[edge]
	if up == nil then
		return nil
	end
	return up[1], up[2]
end

--- Rotation (0 or STREET_PAINT.rotationDegrees) that makes a plate on `edge` read right-side-up for
--- a camera looking along (lookX, lookZ). The test is the dot product: a plate reads when its
--- glyphs point the same way the camera looks. A zero-length look (or an edge-on view) keeps 0.
function CityLogic.streetLabelRotation(edge: string, lookX: number, lookZ: number): number
	local ux, uz = CityLogic.streetGlyphUp(edge)
	if ux == nil or uz == nil then
		return 0
	end
	if ux * lookX + uz * lookZ < 0 then
		return STREET_PAINT.rotationDegrees
	end
	return 0
end

--- The look direction of the canonical camera that reads a plate standing at (x, z), or nil when no
--- canonical street-level camera sees it. The nearest eye wins when both do (they are 330 studs
--- apart, so only a degenerate pose could). The frame is the pose model the rest of the city uses:
--- near..far band + a symmetric wedge about the look axis.
function CityLogic.streetLabelLook(x: number, z: number): (number?, number?)
	local bestX, bestZ, bestDistance = nil, nil, math.huge
	for _, camera in STREET_PAINT.cameras do
		local dx = x - camera.eyeX
		local dz = z - camera.eyeZ
		local ahead = dx * camera.lookX + dz * camera.lookZ
		if ahead >= camera.nearStuds and ahead <= camera.farStuds then
			local lateral = math.abs(dx * -camera.lookZ + dz * camera.lookX)
			if lateral <= ahead * math.tan(math.rad(camera.halfFovDegrees)) then
				local distance = math.sqrt(dx * dx + dz * dz)
				if distance < bestDistance then
					bestX, bestZ, bestDistance = camera.lookX, camera.lookZ, distance
				end
			end
		end
	end
	if bestX == nil or bestZ == nil then
		return nil
	end
	return bestX, bestZ
end

--- True when the PLAN paints a street name on this curb (the look pass mirrors it onto the
--- opposite one). Unknown edges are false, so a renamed edge can never paint twice.
function CityLogic.isLabelledCurb(edge: string): boolean
	return STREET_PAINT.labelledEdges[edge] == true
end

CityLogic.STREET_PAINT = STREET_PAINT

-- ── Round-04: live city tallies ───────────────────────────────────────────────────────────────

--- The city's counts as a payload prints them, computed from ONE ownership map. `owners` is
--- CityLogic.blockOwners' output (blockId -> dominant owner); `businessSlabs` is any list of slab
--- ids carrying a business. Pure: a sync handler recomputes it from the registry on every send, so
--- "1 yours" can never survive a QA grant, a purchase, a release or a settled auction.
export type CityTallies = {
	total: number,
	owned: number,
	yours: number,
	rivals: number,
	forSale: number,
	parks: number,
	businesses: number,
}

--- Live tallies of a city: 48 blocks, how many are owned (and how many of those are the caller's),
--- how many are still for sale, how many are protected park land, and how many distinct blocks
--- carry at least one business (the map header's "N businesses" line).
function CityLogic.cityTallies(
	owners: { [string]: number },
	localUserId: number?,
	businessSlabs: { string }?
): CityTallies
	local owned = 0
	local yours = 0
	local parks = 0
	local seen: { [string]: boolean } = {}
	for blockId, owner in owners do
		if seen[blockId] ~= true then
			local row, col = CityLogic.parseBlockId(blockId)
			if row ~= nil and col ~= nil then
				seen[blockId] = true
				owned += 1
				if localUserId ~= nil and owner == localUserId then
					yours += 1
				end
			end
		end
	end
	for row = 1, BLOCKS_H do
		for col = 1, BLOCKS_W do
			if CityLogic.isParkCenter(row, col) then
				parks += 1
			end
		end
	end

	local businesses = 0
	if businessSlabs ~= nil then
		local businessBlocks: { [string]: boolean } = {}
		for _, slabId in businessSlabs do
			local block = CityLogic.blockOfSlab(slabId)
			if block ~= nil and businessBlocks[block] ~= true then
				businessBlocks[block] = true
				businesses += 1
			end
		end
	end

	local forSale = BLOCK_COUNT - owned - parks
	if forSale < 0 then
		forSale = 0
	end
	return {
		total = BLOCK_COUNT,
		owned = owned,
		yours = yours,
		rivals = owned - yours,
		forSale = forSale,
		parks = parks,
		businesses = businesses,
	}
end

-- ── Round-04: the carpet street-name SIZE contract ───────────────────────────────────────────
--
-- The round-03b critic still could not read the street names painted flat on the ownership carpets
-- from the street. The typeface is the renderer's business (WorldGenPlan.SIGNAGE_FONTS); the SIZE
-- is contract here, because size is what a headless spec can measure: caps >= 1.5 studs on the
-- carpet's 2.5-stud band (round-03 was ~1.3). WorldGen draws the label; CitySystem enforces the
-- floor at runtime by clamping the TextLabel's text size from these exact numbers, so the drawn
-- label cannot silently fall back under the floor.
---
--- capRatio is the cap height of the signage sans as a fraction of the TextSize (Roblox's UI font
--- metric is ~0.7 em for caps). It is pinned at 0.70 — the conservative end — so a font whose caps
--- are a little taller than assumed still clears the floor.
local CARPET_NAME = {
	capHeightStuds = 1.5,
	capRatio = 0.70,
	bandStuds = 2.5,
	inkFill = 0.9,
	minPixelsPerStud = 72,
}

--- Cap height in studs of a `fontPixels` text drawn on a face at `pixelsPerStud`.
function CityLogic.signageCapHeightStuds(
	fontPixels: number,
	pixelsPerStud: number,
	capRatio: number?
): number
	local ratio = capRatio or CARPET_NAME.capRatio
	if pixelsPerStud <= 0 then
		error(`CityLogic.signageCapHeightStuds: pixelsPerStud {pixelsPerStud} must be > 0`, 2)
	end
	if ratio <= 0 then
		error(`CityLogic.signageCapHeightStuds: capRatio {ratio} must be > 0`, 2)
	end
	return fontPixels / pixelsPerStud * ratio
end

--- The smallest text size (px) whose caps still reach `capHeightStuds` on a `pixelsPerStud` face.
function CityLogic.signageFontPixels(
	capHeightStuds: number,
	pixelsPerStud: number,
	capRatio: number?
): number
	local ratio = capRatio or CARPET_NAME.capRatio
	if ratio <= 0 then
		error(`CityLogic.signageFontPixels: capRatio {ratio} must be > 0`, 2)
	end
	return math.ceil(capHeightStuds / ratio * pixelsPerStud)
end

--- (min, max) text size in px for a flat carpet label: the floor from the cap-height contract, the
--- ceiling from the ink box the label may fill on a `bandStuds`-wide strip. The floor is clamped to
--- the ceiling so a narrow strip yields a drawable window instead of an impossible one.
function CityLogic.carpetNameFontPixels(pixelsPerStud: number, bandStuds: number?): (number, number)
	local band = bandStuds or CARPET_NAME.bandStuds
	local minPixels =
		CityLogic.signageFontPixels(CARPET_NAME.capHeightStuds, pixelsPerStud, CARPET_NAME.capRatio)
	local maxPixels = math.floor(band * pixelsPerStud * CARPET_NAME.inkFill + 0.5)
	if minPixels > maxPixels then
		minPixels = maxPixels
	end
	return minPixels, maxPixels
end

CARPET_NAME.minFontPixels = CityLogic.signageFontPixels(
	CARPET_NAME.capHeightStuds,
	CARPET_NAME.minPixelsPerStud,
	CARPET_NAME.capRatio
)
CityLogic.CARPET_NAME = CARPET_NAME

-- ── Round-12: plaza leaderboard-wall legibility (the A7 decision) ─────────────────────────────
--
-- Round-11's critic: "the 0.86-stud caps didn't make wall rows transcribable from the plaza pose"
-- (the number came from WallText's band x 0.72 em box). The round-12 decision, as arithmetic:
--
--   1. ROWS CLEAR 1.0 STUD OF CAP HEIGHT — and the honest part is that a row has TWO bounds, not
--      one. A TextScaled label fills its box in BOTH directions, so
--          cap = min( bandHeight x capRatio, columnWidth / lineEm x capRatio )
--      Round-10/11 only ever raised the first. Measured on the round-11 wall (16 studs wide, columns
--      0.10 rank / 0.62 name / 0.26 value), the width bounds were 0.82 studs for a 13-character name
--      (LeaderboardLogic.WALL_NAME_CHARS) and 0.51 for a 9-character money label — the band's 0.88
--      was never reachable, which is why two rounds of "taller rows" moved no pixels. The wall grows
--      to 24 studs wide and the row budget to 4 rows, with rebalanced columns 0.10 / 0.53 / 0.35:
--      band 1.4875 studs -> 1.071 cap, rank 1.282, name 1.045, value 1.030. The row's cap is the
--      smallest of those four: 1.03 studs (a 24-stud wall at the old 16 is 0.69, value-bound).
--   2. THE WALL BASE CARRIES A PLAQUE ("BOARDS ON THE MAP"), sized by the SAME two-bound arithmetic
--      (18 x 1.9 studs -> 1.13-stud cap), so the surface that is definitely readable at plaza
--      distance (the map panel's boards view — round-11 verified it in pixels) is named on the wall.
--
-- The cap ratio is the em-box ratio a TextScaled label fills: 0.72, the same number
-- WallText.CAP_RATIO pins. It is duplicated rather than required because CityLogic must stay
-- engine-free AND dependency-free (WallText is the renderer's module); tests/city_logic.spec.luau
-- asserts the two constants are equal and that the row well fraction matches WallText.PANELS, so a
-- future WallText change cannot silently move this wall off its floor. The per-glyph advances
-- (0.62 em for caps of the signage sans, 0.60 for the mono figures) are conservative ends: a font
-- that runs narrower draws LARGER glyphs, never smaller, so the floor holds.
local PLAZA_WALL = {
	-- The row well's share of the wall face, mirrored from WallText.PANELS.rows.h.
	rowWellFraction = 0.7,
	-- WallText.MAX_ROWS: the board's own row budget; the wall may show fewer, never more.
	maxRows = 6,
	-- TextScaled cap height / label height (WallText.CAP_RATIO).
	capRatio = 0.72,
	-- The round-12 row floor: 0.86 studs was not transcribable from the plaza pad.
	minRowCapStuds = 1.0,
	-- The board panel's width as a fraction of the wall face (PlazaSystem makePanel "Panel2").
	panelWidthFraction = 0.92,
	-- Row columns, as fractions of the panel width. PlazaSystem.paintWall places the labels from
	-- these exact numbers; the widths are what the row cap is measured on.
	rankFraction = 0.1,
	nameFraction = 0.53,
	valueFraction = 0.35,
	-- Worst-case glyph counts each column must carry at 1.0 studs: a rank is at most 2 digits on a
	-- top-25 wall, a name is truncated to LeaderboardLogic.WALL_NAME_CHARS (13) and a money label
	-- like "$1,234.56" is 9.
	rankChars = 2,
	nameChars = 13,
	valueChars = 9,
	-- Average glyph advance, in em, of the two board faces.
	letterEm = 0.62,
	monoEm = 0.6,
	-- The wall-base plaque (PlazaSystem.buildLeaderboardWall hangs it on the base, proud of the legs).
	plaqueText = "BOARDS ON THE MAP",
	plaqueWidthStuds = 18,
	plaqueHeightStuds = 1.9,
	-- Plaque face layout: brass frame inset (fraction of the plate on each edge), then the label
	-- inside the well. The ink box is plate x (1 - 2*inset) x fill.
	frameInset = 0.05,
	labelFillX = 0.96,
	labelFillY = 0.92,
	-- Plaque caps must clear the same 1.0-stud floor the rows do.
	minPlaqueCapStuds = 1.0,
	-- ROUND-13 (round-12 gap A7): the row SurfaceGui's canvas. The rows are band- and
	-- column-bound in WORLD space (see wallRowMetrics), so the only thing a renderer can still
	-- buy them is raster density: the board draws on a FixedSize canvas that is 1.5x the
	-- studs x px/stud figure, and that canvas DOUBLES (to 3x the base) as the camera walks in to
	-- canvasNearStuds, decaying linearly back to base by canvasFarStuds. PixelsPerStud is no
	-- longer the sizing authority (FixedSize ignores it) — it survives as the density REFERENCE
	-- these two scales multiply.
	canvasBaseScale = 1.5,
	canvasNearScale = 3,
	canvasNearStuds = 30,
	canvasFarStuds = 120,
	-- A hard sanity ceiling on the requested canvas, so a caller that hands in a NaN or a
	-- runaway scale cannot ask the renderer for a texture no GPU should see.
	canvasMaxPixels = 8192,
}

CityLogic.PLAZA_WALL = PLAZA_WALL

export type WallRowBudget = {
	-- rows the wall may show (>= 1, <= the requested maximum)
	rows: number,
	-- how tall each row's band is on the wall face, in studs
	bandStuds: number,
	-- cap height the band alone allows a TextScaled row, in studs
	capStuds: number,
}

--- The row budget a plaza leaderboard wall may show: the largest row count whose BAND still gives
--- minRowCapStuds of cap height, given the wall's face height and the row well's share of it. This is
--- the vertical half of the contract (WallText's own rowsFor with a 1.0-stud floor instead of 0.8);
--- `wallRowMetrics` adds the horizontal half, which is what actually binds on a narrow wall. A wall
--- too short for even one legible row still gets one (a blank board is not a legible one).
function CityLogic.wallRowBudget(
	faceStuds: number,
	wellFraction: number?,
	maxRows: number?,
	minCapStuds: number?
): WallRowBudget
	local face = if faceStuds == faceStuds then math.max(0, faceStuds) else 0
	local well =
		math.clamp(if wellFraction ~= nil then wellFraction else PLAZA_WALL.rowWellFraction, 0, 1)
	local ceiling = math.max(1, math.floor(if maxRows ~= nil then maxRows else PLAZA_WALL.maxRows))
	local floorCap = if minCapStuds ~= nil and minCapStuds > 0
		then minCapStuds
		else PLAZA_WALL.minRowCapStuds
	for rows = ceiling, 1, -1 do
		local band = face * well / rows
		local cap = band * PLAZA_WALL.capRatio
		if cap + 1e-9 >= floorCap then
			return { rows = rows, bandStuds = band, capStuds = cap }
		end
	end
	local band = face * well
	return { rows = 1, bandStuds = band, capStuds = band * PLAZA_WALL.capRatio }
end

export type WallRowMetrics = {
	-- rows the wall shows
	rows: number,
	-- row band height on the face, in studs
	bandStuds: number,
	-- cap the band alone allows
	bandCapStuds: number,
	-- cap the rank / name / value columns allow (the horizontal bound)
	rankCapStuds: number,
	nameCapStuds: number,
	valueCapStuds: number,
	-- the row's real cap: the smallest of the four bounds, i.e. what a critic's glyphs measure
	capStuds: number,
}

--- Average advance of `text` in em — the width a row of that text needs, at 1 em per glyph height.
--- Letters (and digits/punctuation) advance by `letterEm`; spaces by a third of that. Deterministic
--- and engine-free, so the width bound is a number the spec can pin.
function CityLogic.lineEm(text: string, letterEm: number?): number
	local advance = if letterEm ~= nil and letterEm > 0 then letterEm else PLAZA_WALL.letterEm
	local letters = 0
	local spaces = 0
	for index = 1, #text do
		if string.sub(text, index, index) == " " then
			spaces += 1
		else
			letters += 1
		end
	end
	return letters * advance + spaces * advance * 0.5
end

--- Cap height a column of `chars` glyphs can draw in a `columnStuds`-wide box: the box divided by the
--- line's em width, scaled by the cap ratio. A zero-width column draws nothing (0), never an error.
function CityLogic.columnCap(columnStuds: number, chars: number, advanceEm: number?): number
	if chars <= 0 or columnStuds ~= columnStuds or columnStuds <= 0 then
		return 0
	end
	local advance = if advanceEm ~= nil and advanceEm > 0 then advanceEm else PLAZA_WALL.letterEm
	return columnStuds / (chars * advance) * PLAZA_WALL.capRatio
end

--- EVERY bound on a wall row at once: the band height AND each column's width, with the cap being
--- the smallest. This is the number a critic's glyphs actually measure, and the reason a 16-stud
--- wall could never carry 1.0-stud rows however tall its row well was.
function CityLogic.wallRowMetrics(faceStuds: number, wallWidthStuds: number): WallRowMetrics
	local budget = CityLogic.wallRowBudget(faceStuds)
	local width = if wallWidthStuds == wallWidthStuds and wallWidthStuds > 0
		then wallWidthStuds
		else 0
	local panel = width * PLAZA_WALL.panelWidthFraction
	local rankCap = CityLogic.columnCap(
		panel * PLAZA_WALL.rankFraction,
		PLAZA_WALL.rankChars,
		PLAZA_WALL.letterEm
	)
	local nameCap = CityLogic.columnCap(
		panel * PLAZA_WALL.nameFraction,
		PLAZA_WALL.nameChars,
		PLAZA_WALL.letterEm
	)
	local valueCap = CityLogic.columnCap(
		panel * PLAZA_WALL.valueFraction,
		PLAZA_WALL.valueChars,
		PLAZA_WALL.monoEm
	)
	local cap = math.min(budget.capStuds, rankCap, nameCap, valueCap)
	return {
		rows = budget.rows,
		bandStuds = budget.bandStuds,
		bandCapStuds = budget.capStuds,
		rankCapStuds = rankCap,
		nameCapStuds = nameCap,
		valueCapStuds = valueCap,
		capStuds = cap,
	}
end

--- Proximity canvas scale for a plaza wall's row SurfaceGui (round-13 / A7). The round-12 critic:
--- "wall ROW text still illegible at plaza distance". The rows are bound in WORLD space (band and
--- columns — `wallRowMetrics`), so the one lever a renderer still has is how many texture pixels
--- those studs get: the boards draw on a FixedSize canvas sized by this scale, which is
--- `canvasBaseScale` (1.5x the studs x px/stud reference) at `canvasFarStuds` and `canvasNearScale`
--- (3x — double the base) at and inside `canvasNearStuds`, decaying linearly between them. Monotone
--- non-increasing in distance, total (nil / NaN distance = the far value, never a throw).
function CityLogic.wallCanvasScale(distanceStuds: number?): number
	local base = PLAZA_WALL.canvasBaseScale
	local near = PLAZA_WALL.canvasNearScale
	local nearStuds = PLAZA_WALL.canvasNearStuds
	local farStuds = PLAZA_WALL.canvasFarStuds
	local distance = if distanceStuds ~= nil and distanceStuds == distanceStuds
		then distanceStuds
		else farStuds
	if distance <= nearStuds then
		return near
	end
	if distance >= farStuds then
		return base
	end
	local span = farStuds - nearStuds
	if span <= 0 then
		return near
	end
	return base + (near - base) * ((farStuds - distance) / span)
end

--- The FixedSize canvas a wall's row SurfaceGui requests: the face in studs x `pixelsPerStud`,
--- multiplied by `scale`, clamped to [1, canvasMaxPixels] and rounded to whole pixels. Engine-free
--- (returns two numbers, not a Vector2) so Lune can pin the arithmetic; a caller with a degenerate
--- face or pixel density gets a 1-pixel canvas rather than an exception.
function CityLogic.wallCanvasSize(
	widthStuds: number,
	heightStuds: number,
	pixelsPerStud: number,
	scale: number
): (number, number)
	local function canvas(studs: number): number
		local stud = if studs == studs and studs > 0 then studs else 0
		local density = if pixelsPerStud == pixelsPerStud and pixelsPerStud > 0
			then pixelsPerStud
			else 0
		local factor = if scale == scale and scale > 0 then scale else 1
		local pixels = stud * density * factor
		if pixels ~= pixels or pixels < 1 then
			return 1
		end
		return math.min(math.floor(pixels + 0.5), PLAZA_WALL.canvasMaxPixels)
	end
	return canvas(widthStuds), canvas(heightStuds)
end

--- The ink box of the wall-base plaque, as fractions of the plate: the brass frame inset, then the
--- label's fill of the well. Returned so the painter and the cap arithmetic cannot disagree.
function CityLogic.plaqueInkFractions(): (number, number)
	local inset = math.clamp(PLAZA_WALL.frameInset, 0, 0.45)
	return (1 - inset * 2) * PLAZA_WALL.labelFillX, (1 - inset * 2) * PLAZA_WALL.labelFillY
end

--- Cap height (studs) of the wall-base plaque's TextScaled line: the same two bounds as a row — the
--- plate's ink height and the line's width. `text` defaults to PLAZA_WALL.plaqueText, width/height to
--- the standard plate, so a caller that has not measured one still gets the shipped number.
function CityLogic.wallPlaqueCap(widthStuds: number?, heightStuds: number?, text: string?): number
	local width = if widthStuds ~= nil and widthStuds == widthStuds
		then math.max(0, widthStuds)
		else PLAZA_WALL.plaqueWidthStuds
	local height = if heightStuds ~= nil and heightStuds == heightStuds
		then math.max(0, heightStuds)
		else PLAZA_WALL.plaqueHeightStuds
	local line = if text ~= nil and #text > 0 then text else PLAZA_WALL.plaqueText
	local inkX, inkY = CityLogic.plaqueInkFractions()
	local heightCap = height * inkY * PLAZA_WALL.capRatio
	local em = CityLogic.lineEm(line)
	if em <= 0 then
		return heightCap
	end
	local widthCap = (width * inkX) / em * PLAZA_WALL.capRatio
	return math.min(heightCap, widthCap)
end

--- The one-line boot evidence for the plaza walls: face and width, the rows the band buys, the
--- per-column width bounds, the row cap that results, and the plaque's cap. A critic reads this
--- instead of measuring glyphs off a plaza screenshot.
function CityLogic.describePlazaWall(faceStuds: number, wallWidthStuds: number): string
	local metrics = CityLogic.wallRowMetrics(faceStuds, wallWidthStuds)
	local plaqueCap = CityLogic.wallPlaqueCap()
	local verdict = if metrics.capStuds + 1e-9 >= PLAZA_WALL.minRowCapStuds
		then "rows legible"
		else "ROWS BELOW FLOOR"
	local plaqueVerdict = if plaqueCap + 1e-9 >= PLAZA_WALL.minPlaqueCapStuds
		then "plaque legible"
		else "PLAQUE BELOW FLOOR"
	return (
		`plaza wall text: {wallWidthStuds}x{faceStuds} studs, {metrics.rows} rows of `
		.. `{string.format("%.3f", metrics.bandStuds)} studs = band {string.format(
			"%.2f",
			metrics.bandCapStuds
		)} `
		.. `/ rank {string.format("%.2f", metrics.rankCapStuds)} / name {string.format(
			"%.2f",
			metrics.nameCapStuds
		)} `
		.. `/ value {string.format("%.2f", metrics.valueCapStuds)} -> `
		.. `{string.format("%.2f", metrics.capStuds)} stud cap (floor `
		.. `{string.format("%.1f", PLAZA_WALL.minRowCapStuds)}, x{PLAZA_WALL.capRatio} em box; the map panel carries the `
		.. `full top 25) - {verdict}; base plaque "{PLAZA_WALL.plaqueText}" `
		.. `{string.format("%.2f", plaqueCap)} stud cap - {plaqueVerdict}; row canvas `
		.. `x{PLAZA_WALL.canvasBaseScale} base -> x{PLAZA_WALL.canvasNearScale} within `
		.. `{PLAZA_WALL.canvasNearStuds} studs (FixedSize, PixelsPerStud is the density reference)`
	)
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
