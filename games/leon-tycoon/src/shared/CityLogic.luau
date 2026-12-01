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

-- The 2x2-block central park lives inside the Parkside district (rows 3-4, cols 4-5).
local PARK_ROW_MIN = 3
local PARK_ROW_MAX = 4
local PARK_COL_MIN = 4
local PARK_COL_MAX = 5

-- District ids in prestige order; keyed tables have no order, every list view needs this.
local DISTRICT_ORDER: { string } = { "Docks", "OldTown", "Midtown", "Uptown", "Parkside" }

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

--- True for the 2x2-block park at the city centre (rows 3-4, cols 4-5). The park blocks are
--- Parkside district blocks; park-owned decoration is a world-build concern, not a layout one.
function CityLogic.isParkCenter(row: number, col: number): boolean
	return row >= PARK_ROW_MIN
		and row <= PARK_ROW_MAX
		and col >= PARK_COL_MIN
		and col <= PARK_COL_MAX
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
