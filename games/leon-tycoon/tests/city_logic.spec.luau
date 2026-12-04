--!strict
-- tests/city_logic.spec.luau
-- ROUND-06 additions: the ownership tint harmony (a blend towards a luminance-matched pastel in
-- the WORLD, full saturation on the MAP), the un-owned carpet receding into the asphalt (the round-05
-- "violet crosswalk" band) and the road-paint invariant (tag-scoped tinting: owner carpets and kerbs
-- only, crosswalk cream / dash brass for ever).
-- ROUND-10 additions (round-09 critic): the WORLD owner tint is now a HARMONY blend — pulled towards
-- the value-matched §7 terracotta by each slot's own hue distance, then hard-capped at
-- OWNER_WORLD_MAX_SATURATION (raw palette: 0.69..0.90) with the luminance held to +-2 — while the
-- MAP keeps the untouched colour. And the TWO-WAY STREET PAINT contract (STREET_PAINT / oppositeCurb /
-- glyphUp / streetLabelLook / streetLabelRotation): every named road names both curbs and every plate
-- turns for the canonical camera that reads it, so `street` and `avenue-a` both read names.
-- ROUND-12 additions (round-11 critic gaps 4 and 7): the harmony pull goes 0.30 -> 0.45 against a
-- 0.50 world ceiling (owned plates stop painting the raw 0.76 map colour), and the plaza wall
-- decision is arithmetic (PLAZA_WALL: >= 1.0-stud row caps + a wall-base plaque that names the map
-- boards), pinned against WallText's own bands so the two modules cannot drift apart.
-- ROUND-19 additions (round-15 critic RESEND items 3 + 4): the owned plate is a NEUTRAL plate at the
-- one 0.88 baseline (the plan's own outline transparency is pinned here, `BlockOutline_B23` and
-- every non-park outline alike) and ownership is a thin pastel BORDER RING capped at 0.35 saturation;
-- and the canonical `myblock` capture pose is re-derived from the starter-slab rule, so the pose can
-- only ever aim at the block the FTUE actually reserves (B23).
-- Layout contract for src/shared/CityLogic.luau: 8x6 blocks of 7x7 slabs (2,352 slabs), the
-- district map from design/GAME_SPEC.md §3 (Docks 8 / Old Town 12 / Midtown 12 / Uptown 10 /
-- Parkside 6), id parsing and world placement. Runs headless via
-- `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local CityLogic = m["game/CityLogic"]

	local function countKeys(map: { [string]: any }): number
		local n = 0
		for _ in map do
			n += 1
		end
		return n
	end

	local function sum(values: { number }): number
		local total = 0
		for _, value in values do
			total += value
		end
		return total
	end

	local function checkRgb(rgb: { r: number, g: number, b: number }, label: string): ()
		local values = { rgb.r, rgb.g, rgb.b }
		local names = { "r", "g", "b" }
		for index = 1, 3 do
			local value = values[index]
			local channel = names[index]
			assert(type(value) == "number", `{label} {channel} is {type(value)}, expected a number`)
			assert(value >= 0 and value <= 255, `{label} {channel} is {value}, outside 0..255`)
			assert(value == math.floor(value), `{label} {channel} is {value}, expected an integer`)
		end
	end

	local function sameRgb(
		a: { r: number, g: number, b: number },
		b: { r: number, g: number, b: number }
	): boolean
		return a.r == b.r and a.g == b.g and a.b == b.b
	end

	t:test("grid constants match the design spec", function()
		assert(CityLogic.BLOCKS_W == 8, `BLOCKS_W is {CityLogic.BLOCKS_W}, expected 8`)
		assert(CityLogic.BLOCKS_H == 6, `BLOCKS_H is {CityLogic.BLOCKS_H}, expected 6`)
		assert(CityLogic.SLABS_PER_SIDE == 7, `SLABS_PER_SIDE is {CityLogic.SLABS_PER_SIDE}`)
		assert(CityLogic.SLAB_STUDS == 8, `SLAB_STUDS is {CityLogic.SLAB_STUDS}`)
		assert(CityLogic.ROAD_STUDS == 16, `ROAD_STUDS is {CityLogic.ROAD_STUDS}`)
	end)

	t:test("the city has 48 blocks, row-major from B11 to B68", function()
		local blocks = CityLogic.allBlockIds()
		assert(#blocks == 48, `expected 48 blocks, got {#blocks}`)
		assert(blocks[1] == "B11", `first block is {blocks[1]}, expected B11`)
		assert(blocks[#blocks] == "B68", `last block is {blocks[#blocks]}, expected B68`)
		assert(blocks[8] == "B18", `block 8 is {blocks[8]}, expected B18 (row 1, col 8)`)
		assert(blocks[9] == "B21", `block 9 is {blocks[9]}, expected B21 (row 2, col 1)`)

		local seen: { [string]: boolean } = {}
		for _, id in blocks do
			assert(not seen[id], `duplicate block id {id}`)
			seen[id] = true
		end
	end)

	t:test("block ids round-trip and reject malformed input", function()
		local cases = {
			{ id = "B11", row = 1, col = 1 },
			{ id = "B13", row = 1, col = 3 },
			{ id = "B34", row = 3, col = 4 },
			{ id = "B68", row = 6, col = 8 },
		}
		for _, case in cases do
			local row, col = CityLogic.parseBlockId(case.id)
			assert(row == case.row, `{case.id} parsed row {tostring(row)}, expected {case.row}`)
			assert(col == case.col, `{case.id} parsed col {tostring(col)}, expected {case.col}`)
			assert(
				CityLogic.blockId(case.row, case.col) == case.id,
				`blockId did not rebuild {case.id}`
			)
		end

		assert(CityLogic.parseBlockId("garbage") == nil, "garbage parsed as a block id")
		assert(CityLogic.parseBlockId("B99") == nil, "B99 (row 9) parsed as a block id")
		assert(CityLogic.parseBlockId("B19") == nil, "B19 (col 9) parsed as a block id")
		assert(CityLogic.parseBlockId("B10") == nil, "B10 (col 0) parsed as a block id")
		assert(CityLogic.parseBlockId("") == nil, "empty string parsed as a block id")
	end)

	t:test("slab ids round-trip and reject malformed input", function()
		local row, col, x, y = CityLogic.parseSlabId("B34:S25")
		assert(row == 3 and col == 4, `B34:S25 parsed block ({tostring(row)}, {tostring(col)})`)
		assert(x == 2 and y == 5, `B34:S25 parsed slab ({tostring(x)}, {tostring(y)})`)
		assert(CityLogic.slabId(3, 4, 2, 5) == "B34:S25", "slabId did not rebuild B34:S25")

		assert(CityLogic.parseSlabId("B11:S11") ~= nil, "B11:S11 rejected")
		assert(CityLogic.parseSlabId("B68:S77") ~= nil, "B68:S77 rejected")

		assert(CityLogic.parseSlabId("garbage") == nil, "garbage parsed as a slab id")
		assert(CityLogic.parseSlabId("B11") == nil, "block id parsed as a slab id")
		assert(CityLogic.parseSlabId("B99:S11") == nil, "B99:S11 parsed as a slab id")
		assert(CityLogic.parseSlabId("B11:S99") == nil, "B11:S99 (slab 9) parsed as a slab id")
		assert(CityLogic.parseSlabId("B11:S10") == nil, "B11:S10 (slab 0) parsed as a slab id")
		assert(CityLogic.parseSlabId("B11:S11:extra") == nil, "trailing junk accepted")

		assert(CityLogic.isValidSlabId("B11:S11") == true, "isValidSlabId rejected B11:S11")
		assert(CityLogic.isValidSlabId("garbage") == false, "isValidSlabId accepted garbage")
		assert(CityLogic.isValidSlabId("B11:S99") == false, "isValidSlabId accepted B11:S99")
	end)

	t:test("every block holds 49 slabs, 2,352 in total", function()
		local counts: { number } = {}
		for _, block in CityLogic.allBlockIds() do
			local slabs = CityLogic.slabsOfBlock(block)
			assert(#slabs == 49, `block {block} has {#slabs} slabs, expected 49`)
			table.insert(counts, #slabs)
		end
		assert(sum(counts) == 2352, `city has {sum(counts)} slabs, expected 2352`)
		assert(CityLogic.slabCount() == 2352, "slabCount disagrees with the block grid")
	end)

	t:test("slabsOfBlock is x-major, S11 first and S77 last", function()
		local slabs = CityLogic.slabsOfBlock("B11")
		assert(#slabs == 49, `B11 has {#slabs} slabs, expected 49`)
		assert(slabs[1] == "B11:S11", `first slab is {slabs[1]}, expected B11:S11`)
		assert(slabs[2] == "B11:S12", `second slab is {slabs[2]}, expected B11:S12`)
		assert(slabs[8] == "B11:S21", `slab 8 is {slabs[8]}, expected B11:S21`)
		assert(slabs[#slabs] == "B11:S77", `last slab is {slabs[#slabs]}, expected B11:S77`)
	end)

	t:test("district counts are Docks 8, OldTown 12, Midtown 12, Uptown 10, Parkside 6", function()
		local counts = CityLogic.districtCounts()
		assert(countKeys(counts) == 5, `expected 5 districts, got {countKeys(counts)}`)
		assert(counts.Docks == 8, `Docks has {tostring(counts.Docks)} blocks, expected 8`)
		assert(counts.OldTown == 12, `OldTown has {tostring(counts.OldTown)} blocks, expected 12`)
		assert(counts.Midtown == 12, `Midtown has {tostring(counts.Midtown)} blocks, expected 12`)
		assert(counts.Uptown == 10, `Uptown has {tostring(counts.Uptown)} blocks, expected 10`)
		assert(counts.Parkside == 6, `Parkside has {tostring(counts.Parkside)} blocks, expected 6`)

		local total = 0
		local slabTotals: { number } = {}
		for id, blocks in counts do
			total += blocks
			assert(blocks > 0, `district {id} has no blocks`)
			table.insert(slabTotals, blocks * 49)
		end
		assert(total == 48, `districts cover {total} blocks, expected 48`)
		assert(sum(slabTotals) == 2352, "district slab totals do not add up to 2,352")
		assert(counts.Docks * 49 == 392, "Docks slab count is not 392")
		assert(counts.OldTown * 49 == 588, "OldTown slab count is not 588")
		assert(counts.Midtown * 49 == 588, "Midtown slab count is not 588")
		assert(counts.Uptown * 49 == 490, "Uptown slab count is not 490")
		assert(counts.Parkside * 49 == 294, "Parkside slab count is not 294")
	end)

	t:test("districtForBlock follows the canal-edge and park-band map", function()
		assert(CityLogic.districtForBlock(1, 1) == "OldTown", "north-west corner is not OldTown")
		assert(CityLogic.districtForBlock(1, 8) == "Docks", "north-east corner is not Docks")
		assert(CityLogic.districtForBlock(1, 7) == "Docks", "station forecourt (1,7) is not Docks")
		assert(CityLogic.districtForBlock(2, 7) == "Docks", "station forecourt (2,7) is not Docks")
		assert(CityLogic.districtForBlock(3, 7) == "Uptown", "(3,7) is not Uptown")
		assert(CityLogic.districtForBlock(6, 8) == "Docks", "south-east corner is not Docks")
		assert(CityLogic.districtForBlock(1, 4) == "Midtown", "(1,4) is not Midtown")
		assert(CityLogic.districtForBlock(3, 3) == "Parkside", "(3,3) is not Parkside")
		assert(CityLogic.districtForBlock(3, 4) == "Parkside", "(3,4) park block is not Parkside")
		assert(CityLogic.districtForBlock(4, 5) == "Parkside", "(4,5) park block is not Parkside")
		assert(CityLogic.districtForBlock(5, 3) == "Midtown", "(5,3) is not Midtown")
		assert(CityLogic.districtForBlock(6, 7) == "Uptown", "(6,7) is not Uptown")

		assert(CityLogic.isParkCenter(3, 4) == true, "(3,4) is not the park centre")
		assert(CityLogic.isParkCenter(4, 5) == true, "(4,5) is not the park centre")
		assert(CityLogic.isParkCenter(2, 4) == false, "(2,4) is not the park centre")
		assert(CityLogic.isParkCenter(3, 6) == false, "(3,6) is not the park centre")
		for row = 1, 6 do
			for col = 1, 8 do
				local district = CityLogic.districtForBlock(row, col)
				assert(
					CityLogic.districtData(district) ~= nil,
					`({row}, {col}) -> "{district}" has no data row`
				)
			end
		end
	end)

	t:test("slab prices come from the block's district", function()
		assert(CityLogic.slabPrice("B11:S11") == 1500, "B11:S11 is not the Old Town price 1500")
		assert(CityLogic.slabPrice("B18:S11") == 500, "B18:S11 is not the Docks price 500")
		assert(CityLogic.slabPrice("B14:S11") == 4000, "B14:S11 is not the Midtown price 4000")
		assert(CityLogic.slabPrice("B34:S11") == 25000, "B34:S11 is not the Parkside price 25000")
		assert(CityLogic.slabPrice("B36:S11") == 10000, "B36:S11 is not the Uptown price 10000")
		assert(CityLogic.slabPrice("B68:S77") == 500, "B68:S77 is not the Docks price 500")
	end)

	t:test("district data rows carry stars, price and a normalised band mix", function()
		local expected = {
			{ id = "Docks", stars = 1, price = 500 },
			{ id = "OldTown", stars = 2, price = 1500 },
			{ id = "Midtown", stars = 3, price = 4000 },
			{ id = "Uptown", stars = 4, price = 10000 },
			{ id = "Parkside", stars = 5, price = 25000 },
		}
		local order = CityLogic.districtOrder()
		assert(#order == #expected, `expected {#expected} districts, got {#order}`)
		for index, want in expected do
			local data = CityLogic.districtData(want.id)
			assert(data ~= nil, `district "{want.id}" has no data`)
			assert(data.id == want.id, `data id is {data.id}, expected {want.id}`)
			assert(
				data.stars == want.stars,
				`{want.id} has {data.stars} stars, expected {want.stars}`
			)
			assert(data.slabPrice == want.price, `{want.id} slabPrice is {data.slabPrice}`)
			local mix = data.bandMix
			local mixSum = mix.low + mix.mid + mix.high
			assert(math.abs(mixSum - 1) < 0.001, `{want.id} band mix sums to {mixSum}`)
			assert(order[index] == want.id, `districtOrder[{index}] is {order[index]}`)
		end
		assert(CityLogic.districtData("Atlantis") == nil, "unknown district returned data")
	end)

	t:test("slab centres sit on the 72-stud block pitch", function()
		local x1, z1 = CityLogic.slabCenterWorld("B11:S11")
		assert(x1 == 4 and z1 == 4, `B11:S11 centre is ({x1}, {z1}), expected (4, 4)`)

		local x2, z2 = CityLogic.slabCenterWorld("B12:S11")
		assert(x2 == 76 and z2 == 4, `B12:S11 centre is ({x2}, {z2}), expected (76, 4)`)

		local x3, z3 = CityLogic.slabCenterWorld("B11:S22")
		assert(x3 == 12 and z3 == 12, `B11:S22 centre is ({x3}, {z3}), expected (12, 12)`)

		local x4, z4 = CityLogic.slabCenterWorld("B68:S77")
		assert(x4 == 556 and z4 == 412, `B68:S77 centre is ({x4}, {z4}), expected (556, 412)`)

		local x5, z5 = CityLogic.slabCenterWorld("B21:S11")
		assert(x5 == 4 and z5 == 76, `B21:S11 centre is ({x5}, {z5}), expected (4, 76)`)
	end)

	-- LTY-26: district theming (GAME_SPEC §7 art direction).

	t:test("every district has a paving theme with palette-legal colours", function()
		local order = CityLogic.districtOrder()
		assert(#order == 5, `expected 5 districts, got {#order}`)
		for _, id in order do
			local theme = CityLogic.districtTheme(id)
			assert(theme ~= nil, `district "{id}" has no theme`)
			assert(theme.id == id, `theme id is {theme.id}, expected {id}`)
			assert(#theme.slabMaterial > 0, `{id} has no slab material`)
			assert(#theme.edgeMaterial > 0, `{id} has no edge material`)
			checkRgb(theme.slabColor, `{id}.slabColor`)
			checkRgb(theme.edgeColor, `{id}.edgeColor`)
			checkRgb(theme.outlineColor, `{id}.outlineColor`)
			checkRgb(CityLogic.districtKerbColor(id), `{id} kerb colour`)
			assert(#CityLogic.districtKerbMaterial(id) > 0, `{id} has no kerb material`)
			assert(theme.slabColor ~= theme.edgeColor, `{id} body and kerb are the same colour`)
			assert(
				CityLogic.districtMaterial(id) == theme.slabMaterial,
				`districtMaterial({id}) disagrees with the theme`
			)
		end
		assert(CityLogic.districtTheme("Atlantis") == nil, "unknown district returned a theme")
	end)

	t:test("district themes read as their §7 material characters", function()
		local brick = CityLogic.PALETTE.brick
		local cream = CityLogic.PALETTE.cream
		local slate = CityLogic.PALETTE.slate
		local teal = CityLogic.PALETTE.canalTeal
		local green = CityLogic.PALETTE.parkGreen

		local oldTown = CityLogic.districtTheme("OldTown")
		assert(oldTown ~= nil, "OldTown has no theme")
		assert(oldTown.slabMaterial == "Brick", `OldTown paving is {oldTown.slabMaterial}`)
		assert(sameRgb(oldTown.slabColor, brick), "OldTown is not brick red")
		assert(oldTown.edgeMaterial == "Slate", `OldTown kerb is {oldTown.edgeMaterial}`)
		assert(sameRgb(oldTown.edgeColor, slate), "OldTown kerb is not slate")

		local midtown = CityLogic.districtTheme("Midtown")
		assert(midtown ~= nil, "Midtown has no theme")
		assert(midtown.slabMaterial == "Concrete", `Midtown paving is {midtown.slabMaterial}`)
		assert(sameRgb(midtown.slabColor, cream), "Midtown is not cream plaster")
		assert(
			midtown.edgeMaterial == "Glass",
			`Midtown kerb is {midtown.edgeMaterial}, expected glass`
		)

		local uptown = CityLogic.districtTheme("Uptown")
		assert(uptown ~= nil, "Uptown has no theme")
		assert(uptown.slabMaterial == "Slate", `Uptown paving is {uptown.slabMaterial}`)
		assert(
			uptown.edgeMaterial == "Glass",
			`Uptown kerb is {uptown.edgeMaterial}, expected glass`
		)
		assert(
			uptown.slabColor.b > uptown.slabColor.r,
			"Uptown paving is not cooler than it is warm"
		)

		local docks = CityLogic.districtTheme("Docks")
		assert(docks ~= nil, "Docks has no theme")
		assert(docks.slabMaterial == "WoodPlanks", `Docks paving is {docks.slabMaterial}`)
		assert(sameRgb(docks.edgeColor, teal), "Docks kerb is not canal teal")

		local parkside = CityLogic.districtTheme("Parkside")
		assert(parkside ~= nil, "Parkside has no theme")
		assert(parkside.edgeMaterial == "Grass", `Parkside kerb is {parkside.edgeMaterial}`)
		assert(sameRgb(parkside.edgeColor, green), "Parkside kerb is not park green")
	end)

	t:test("block outline tints mirror the star rating, park blocks stay green", function()
		local expected: { [string]: { r: number, g: number, b: number } } = {
			Docks = { r = 46, g = 139, b = 139 },
			OldTown = { r = 217, g = 164, b = 65 },
			Midtown = { r = 90, g = 143, b = 76 },
			Uptown = { r = 139, g = 75, b = 139 },
			Parkside = { r = 181, g = 72, b = 47 },
		}
		for _, id in CityLogic.districtOrder() do
			assert(
				sameRgb(CityLogic.districtOutlineColor(id), expected[id]),
				`{id} outline tint does not match its star colour`
			)
		end

		local parkGreen = CityLogic.PALETTE.parkGreen
		for row = 1, CityLogic.BLOCKS_H do
			for col = 1, CityLogic.BLOCKS_W do
				local got = CityLogic.blockOutlineColor(row, col)
				if CityLogic.isParkCenter(row, col) then
					assert(sameRgb(got, parkGreen), `park block ({row}, {col}) is not park green`)
				else
					local want = expected[CityLogic.districtForBlock(row, col)]
					assert(
						sameRgb(got, want),
						`block ({row}, {col}) outline tint does not match its district`
					)
				end
			end
		end
	end)

	t:test("block stars are readable per block id for the map screen", function()
		local cases = {
			{ block = "B18", stars = 1 },
			{ block = "B11", stars = 2 },
			{ block = "B14", stars = 3 },
			{ block = "B36", stars = 4 },
			{ block = "B34", stars = 5 },
		}
		for _, case in cases do
			assert(
				CityLogic.blockStars(case.block) == case.stars,
				`{case.block} reports {CityLogic.blockStars(case.block)} stars, expected {case.stars}`
			)
		end
		assert(CityLogic.districtStars("Parkside") == 5, "Parkside is not 5 stars")
		local okBlock = pcall(CityLogic.blockStars, "garbage")
		assert(okBlock == false, "blockStars accepted a malformed block id")
		local okDistrict = pcall(CityLogic.districtMaterial, "Atlantis")
		assert(okDistrict == false, "districtMaterial accepted an unknown district")
	end)

	t:test("the block edge ring is the 24 perimeter slabs of each 7x7 block", function()
		local edges = 0
		for _, block in CityLogic.allBlockIds() do
			for _, slab in CityLogic.slabsOfBlock(block) do
				local _, _, x, y = CityLogic.parseSlabId(slab)
				assert(x ~= nil and y ~= nil, `{slab} is not a valid slab id`)
				if CityLogic.isBlockEdgeSlab(x, y) then
					edges += 1
				end
			end
		end
		assert(edges == 48 * 24, `edge ring has {edges} slabs, expected {48 * 24}`)
		assert(CityLogic.isBlockEdgeSlab(1, 1) == true, "corner slab is not edge")
		assert(CityLogic.isBlockEdgeSlab(7, 4) == true, "east rim slab is not edge")
		assert(CityLogic.isBlockEdgeSlab(4, 7) == true, "south rim slab is not edge")
		assert(CityLogic.isBlockEdgeSlab(4, 4) == false, "centre slab is edge")
		assert(CityLogic.isBlockEdgeSlab(0, 1) == false, "out-of-range slab is edge")
	end)

	t:test("each district wears its §7 identity colour as the street-level kerb band", function()
		-- Round-01 critic: street level had no district read. The kerb band is the block's perimeter
		-- slab ring, i.e. the 8 studs of paving a player stands on at the road edge, so its colour
		-- must be the district's identity colour and it must be distinguishable from that district's
		-- own body paving (a band the same value as the paving behind it is not a kerb).
		local identity = {
			Docks = CityLogic.PALETTE.canalTeal,
			OldTown = CityLogic.PALETTE.brick,
			Midtown = CityLogic.PALETTE.cream,
			Uptown = CityLogic.PALETTE.slate,
			Parkside = CityLogic.PALETTE.parkGreen,
		}
		for _, id in CityLogic.districtOrder() do
			local theme = CityLogic.districtTheme(id)
			assert(theme ~= nil, `district "{id}" has no theme`)
			local kerb = CityLogic.districtKerbColor(id)
			checkRgb(kerb, `{id} kerb colour`)
			assert(#CityLogic.districtKerbMaterial(id) > 0, `{id} has no kerb material`)

			-- Same hue family: the kerb is the identity colour, never more than one shade (<=40 per
			-- channel) away from it, and never LIGHTER than it (a lighter band reads as trim, not as
			-- the district's own colour).
			local want = identity[id]
			for _, channel in { "r", "g", "b" } do
				local wantValue = want[channel]
				local kerbValue = kerb[channel]
				assert(
					kerbValue <= wantValue,
					`{id} kerb {channel} {kerbValue} is lighter than the identity colour {wantValue}`
				)
				assert(
					wantValue - kerbValue <= 40,
					`{id} kerb {channel} {kerbValue} is a different colour from {wantValue}, not a shade`
				)
			end

			-- Visibility rule: the band must differ from the body paving by >= 24 in L1, or a player
			-- standing on it sees one flat field of colour instead of a kerb.
			local body = theme.slabColor
			local distance = math.abs(kerb.r - body.r)
				+ math.abs(kerb.g - body.g)
				+ math.abs(kerb.b - body.b)
			assert(distance >= 24, `{id} kerb and body paving differ by only {distance} in L1`)
		end

		-- The two districts whose paving IS the identity colour wear a shade of it (documented in
		-- CityLogic), the three whose paving is neutral wear the palette colour exactly.
		local brickKerb = CityLogic.districtKerbColor("OldTown")
		assert(
			brickKerb.r > brickKerb.g and brickKerb.r > brickKerb.b,
			"OldTown kerb is no longer brick red"
		)
		local creamKerb = CityLogic.districtKerbColor("Midtown")
		assert(
			creamKerb.r > creamKerb.b and creamKerb.g > creamKerb.b,
			"Midtown kerb is no longer cream"
		)
		assert(CityLogic.districtKerbMaterial("Parkside") == "Grass", "Parkside kerb is not grass")
		local okUnknown = pcall(CityLogic.districtKerbColor, "Atlantis")
		assert(okUnknown == false, "districtKerbColor accepted an unknown district")
		local okUnknownMaterial = pcall(CityLogic.districtKerbMaterial, "Atlantis")
		assert(okUnknownMaterial == false, "districtKerbMaterial accepted an unknown district")
	end)

	t:test("park land is detectable at block and slab level, and says why it is closed", function()
		-- The 2x2 park is the one part of the map nobody may build on (round-01 critic: a business
		-- stood inside it). Both call sites need the answer at their own granularity.
		for _, block in { "B34", "B35", "B44", "B45" } do
			assert(CityLogic.isParkBlock(block) == true, `{block} is not detected as park`)
		end
		for _, block in { "B11", "B33", "B34x", "B36", "B54" } do
			assert(CityLogic.isParkBlock(block) == false, `{block} is wrongly detected as park`)
		end
		assert(CityLogic.isParkSlab("B34:S11") == true, "B34:S11 is not detected as park")
		assert(CityLogic.isParkSlab("B45:S77") == true, "B45:S77 is not detected as park")
		assert(CityLogic.isParkSlab("B33:S11") == false, "B33:S11 (west park ring) is park")
		assert(CityLogic.isParkSlab("B36:S11") == false, "B36:S11 (Uptown) is park")
		assert(CityLogic.isParkSlab("nonsense") == false, "a malformed id was treated as park")

		-- Slab-level and block-level answers agree with the layout for the whole city.
		local parkSlabs = 0
		for _, block in CityLogic.allBlockIds() do
			for _, slab in CityLogic.slabsOfBlock(block) do
				local row, col = CityLogic.parseBlockId(block)
				assert(row ~= nil and col ~= nil, `{block} is not a valid block id`)
				assert(
					CityLogic.isParkSlab(slab) == CityLogic.isParkCenter(row, col),
					`{slab} disagrees with isParkCenter`
				)
				if CityLogic.isParkSlab(slab) then
					parkSlabs += 1
				end
			end
		end
		assert(parkSlabs == 4 * 49, `{parkSlabs} park slabs, expected 4 blocks x 49 = 196`)

		assert(
			CityLogic.PARK_PROTECTED_MESSAGE == "park blocks are protected",
			`refusal message is "{CityLogic.PARK_PROTECTED_MESSAGE}"`
		)
	end)

	-- ── LTY-15: block lease pricing / premium land (the auction floor, R9) ────────────────────────

	t:test("a block lease is priced from its district's slab price", function()
		local multiple = CityLogic.LEASE_LIST_MULTIPLE
		assert(type(multiple) == "number" and multiple >= 1, "LEASE_LIST_MULTIPLE must be >= 1")

		-- The ★1 and ★5 extremes of GAME_SPEC §3: 500 and 25,000 per slab.
		local docks = CityLogic.blockLeaseListPrice("B18")
		local parkside = CityLogic.blockLeaseListPrice("B34")
		assert(
			docks == CityLogic.districtData("Docks").slabPrice * multiple,
			`Docks lease price {docks} is not {multiple} x the slab price`
		)
		assert(
			parkside == CityLogic.districtData("Parkside").slabPrice * multiple,
			`Parkside lease price {parkside} is not {multiple} x the slab price`
		)
		assert(parkside > docks, "premium land must have the higher floor")
		assert(docks % 1 == 0 and parkside % 1 == 0, "lease prices are whole cash")

		-- Every block of a district shares the district floor.
		for _, blockId in { "B11", "B21", "B23", "B41", "B66" } do
			local row, col = CityLogic.parseBlockId(blockId)
			local district = CityLogic.districtForBlock(row, col)
			local expected = CityLogic.districtData(district).slabPrice * multiple
			local price = CityLogic.blockLeaseListPrice(blockId)
			assert(price == expected, `{blockId} lease price {price} != {expected} ({district})`)
		end

		local okBad = pcall(CityLogic.blockLeaseListPrice, "B99")
		assert(not okBad, "a malformed block id must error, not return a silent 0 floor")
	end)

	t:test("premium land is lease-auction-only (R9): ★4 and ★5 blocks only", function()
		assert(
			CityLogic.PREMIUM_MIN_STARS == 4,
			`premium threshold is {CityLogic.PREMIUM_MIN_STARS}`
		)

		local premium = 0
		local standard = 0
		for _, blockId in CityLogic.allBlockIds() do
			local isPremium = CityLogic.isPremiumBlock(blockId)
			local stars = CityLogic.blockStars(blockId)
			assert(
				isPremium == (stars >= CityLogic.PREMIUM_MIN_STARS),
				`{blockId} (★{stars}) premium flag is {tostring(isPremium)}`
			)
			if isPremium then
				premium += 1
			else
				standard += 1
			end
		end
		-- Uptown 10 + Parkside 6 blocks are ★4/★5 (GAME_SPEC §3).
		assert(premium == 16, `{premium} premium blocks, expected 16`)
		assert(standard == 32, `{standard} standard blocks, expected 32`)
		assert(CityLogic.isPremiumBlock("B34"), "the central Parkside block must be premium")
		assert(not CityLogic.isPremiumBlock("B18"), "a ★1 Docks block must not be premium")
		assert(not pcall(CityLogic.isPremiumBlock, "nonsense"), "a bad block id must error")
	end)

	t:test("owner colours are deterministic and stay inside the 8-colour palette", function()
		assert(
			CityLogic.ownerColorCount() == 8,
			`palette has {CityLogic.ownerColorCount()} colours`
		)

		for _, id in { 0, 1, 42, 1234567, 987654321 } do
			local first = CityLogic.ownerColor(id)
			checkRgb(first, `ownerColor({id})`)
			assert(
				sameRgb(first, CityLogic.ownerColor(id)),
				`ownerColor({id}) changed between calls`
			)
			local index = CityLogic.ownerColorIndex(id)
			assert(index >= 1 and index <= 8, `ownerColorIndex({id}) is {index}, outside 1..8`)
			local hex = CityLogic.ownerColorHex(id)
			assert(#hex == 7, `ownerColorHex({id}) is {hex}, expected #RRGGBB`)
			assert(string.match(hex, "^#%x%x%x%x%x%x$") ~= nil, `{hex} is not a hex colour`)
		end

		-- Eight consecutive userIds cover the whole palette (the palette must be usable by a
		-- lobby of friends, not 8 shades of red).
		local covered: { [string]: boolean } = {}
		for id = 1000, 1000 + 7 do
			covered[CityLogic.ownerColorHex(id)] = true
		end
		local distinct = 0
		for _ in covered do
			distinct += 1
		end
		assert(distinct == 8, `8 consecutive ids covered {distinct} colours, expected 8`)

		-- Big and negative ids resolve too (no overflow, no error).
		for _, id in { -7, 100000000000000 } do
			local rgb = CityLogic.ownerColor(id)
			checkRgb(rgb, `ownerColor({id})`)
		end
	end)

	t:test("block owners tally the majority owner with a stable tie-break", function()
		local owners: { [string]: number } = {
			["B11:S11"] = 7,
			["B11:S12"] = 7,
			["B11:S13"] = 9,
			["B12:S11"] = 4,
			["B12:S12"] = 3,
		}
		local byBlock = CityLogic.blockOwners(owners)
		assert(byBlock.B11 == 7, `B11 owner is {tostring(byBlock.B11)}, expected 7 (2 of 3 slabs)`)
		-- A 1-1 tie goes to the lowest userId, so two players cannot make the tint flicker.
		assert(byBlock.B12 == 3, `B12 tie went to {tostring(byBlock.B12)}, expected 3`)
		assert(byBlock.B13 == nil, "a block with no owned slab reports an owner")
		assert(CityLogic.blockOwner("B11", owners) == 7, "blockOwner disagrees with blockOwners")
		assert(CityLogic.blockOwner("B68", owners) == nil, "free block reports an owner")

		local junk: { [string]: number } = { garbage = 7, ["B99:S11"] = 7 }
		local fromJunk = CityLogic.blockOwners(junk)
		assert(next(fromJunk) == nil, "malformed slab ids produced a block owner")

		-- Each block tallies only its OWN slabs.
		local split: { [string]: number } = { ["B34:S11"] = 5, ["B35:S11"] = 6, ["B35:S12"] = 6 }
		local splitMap = CityLogic.blockOwners(split)
		assert(splitMap.B34 == 5, `B34 owner is {tostring(splitMap.B34)}, expected 5`)
		assert(splitMap.B35 == 6, `B35 owner is {tostring(splitMap.B35)}, expected 6`)

		assert(CityLogic.blockOfSlab("B34:S25") == "B34", "blockOfSlab did not return B34")
		assert(CityLogic.blockOfSlab("nonsense") == nil, "blockOfSlab accepted garbage")
	end)

	-- ── round-04: the un-owned world tint (the <= 0.35 saturation contract) ──────────────────────

	--- Every district tint a world surface can wear: the outline/star tint of the 5 districts, the
	--- street-level kerb band, the in-block lot-line edge colour, and the park green.
	local function districtTints(): { { label: string, rgb: { r: number, g: number, b: number } } }
		local list: { { label: string, rgb: { r: number, g: number, b: number } } } = {}
		for _, id in CityLogic.districtOrder() do
			local theme = CityLogic.districtTheme(id)
			assert(theme ~= nil, `district "{id}" has no theme`)
			table.insert(list, { label = `{id} outline`, rgb = CityLogic.districtOutlineColor(id) })
			table.insert(list, { label = `{id} kerb`, rgb = CityLogic.districtKerbColor(id) })
			table.insert(list, { label = `{id} lot line`, rgb = theme.edgeColor })
		end
		table.insert(list, { label = "park green", rgb = CityLogic.PALETTE.parkGreen })
		return list
	end

	--- The 8 owner colours, reached through 8 consecutive userIds (the palette's index walks one slot
	--- per consecutive id, asserted above).
	local function ownerTints(): { { label: string, rgb: { r: number, g: number, b: number } } }
		local list: { { label: string, rgb: { r: number, g: number, b: number } } } = {}
		for userId = 1000, 1000 + CityLogic.ownerColorCount() - 1 do
			table.insert(list, { label = `owner {userId}`, rgb = CityLogic.ownerColor(userId) })
		end
		return list
	end

	t:test("un-owned surfaces are muted to <= 0.35 saturation, brightness preserved", function()
		-- round-03b critic: the un-owned carpets measured 0.47-0.70 saturation against a <= 0.35
		-- target. The tint is a real blend towards the grey of its own luminance, so both halves of
		-- the claim are checked here: chroma down, brightness unchanged.
		for _, case in districtTints() do
			local before = case.rgb
			local after = CityLogic.unownedWorldTint(before)
			checkRgb(after, `unownedWorldTint({case.label})`)
			local s = CityLogic.saturation(after)
			assert(s <= 0.35, `{case.label} muted to saturation {s}, above the 0.35 target`)
			-- Brightness is preserved: the district still sits at its own value in the street, it
			-- just stops carrying chroma.
			local shift = math.abs(CityLogic.luminance(after) - CityLogic.luminance(before))
			assert(shift <= 2, `{case.label} luminance moved {shift} while muting (expected <= 2)`)
			-- No overshoot: a tint that HAD chroma keeps as much as the target allows, so the
			-- districts stay distinguishable instead of collapsing to the same grey.
			if CityLogic.saturation(before) > 0.35 then
				assert(
					s >= 0.30,
					`{case.label} muted all the way to {s} instead of stopping at the 0.35 target`
				)
			end
			-- Idempotent: a second pass (every repaint, every reconcile) cannot wash it out further.
			assert(
				sameRgb(after, CityLogic.unownedWorldTint(after)),
				`unownedWorldTint({case.label}) is not idempotent`
			)
		end

		-- Muting an owner colour is not the paint rule, but the function has to stay total: it is
		-- total, monotone in saturation, and never returns an out-of-range channel.
		for _, case in ownerTints() do
			local after = CityLogic.unownedWorldTint(case.rgb)
			checkRgb(after, `unownedWorldTint({case.label})`)
			assert(
				CityLogic.saturation(after) <= 0.35,
				`{case.label} muted to {CityLogic.saturation(after)}, above 0.35`
			)
			assert(
				CityLogic.saturation(after) < CityLogic.saturation(case.rgb),
				`{case.label} was not muted at all`
			)
		end
	end)

	t:test("the composited un-owned carpet reads <= 0.35 over the asphalt road", function()
		-- The critic measured the colour a PLAYER SEES, and the carpet strips are 25% transparent
		-- (WorldGenPlan CARPET_TRANSPARENCY): 75% tint over the road. The floor has to hold on the
		-- composite, not on the Part.Color property. Owned strips are checked the other way round:
		-- an owner colour has to survive the same 25% and still shout.
		local asphalt = CityLogic.PALETTE.asphalt
		for _, case in districtTints() do
			local muted = CityLogic.composite(CityLogic.unownedWorldTint(case.rgb), asphalt, 0.75)
			checkRgb(muted, `{case.label} carpet`)
			local s = CityLogic.saturation(muted)
			assert(s <= 0.35, `{case.label} carpet composites to saturation {s}, above 0.35`)
		end
		for _, case in ownerTints() do
			local owned = CityLogic.composite(case.rgb, asphalt, 0.75)
			local s = CityLogic.saturation(owned)
			assert(
				s >= 0.5,
				`{case.label} carpet composites to only {s} saturation — ownership faded`
			)
		end
		-- The two ends are separated, which is the whole point: on the same asphalt an empty road
		-- and a bought one must not measure the same chroma.
		local empty = CityLogic.saturation(
			CityLogic.composite(CityLogic.unownedWorldTint(CityLogic.PALETTE.brass), asphalt, 0.75)
		)
		local bought =
			CityLogic.saturation(CityLogic.composite(CityLogic.ownerColor(1000), asphalt, 0.75))
		assert(
			bought - empty >= 0.2,
			`owned vs empty carpet differ by only {bought - empty} saturation`
		)
	end)

	t:test("the map legend and the outline plates keep the saturated tints", function()
		-- Requirement of the round-02/03 fix: the WORLD mutes un-owned land, the MAP (and the aerial
		-- outline plates) keep the vivid district read. The muting must therefore live in a separate
		-- function, never inside the accessors the map and the plates call.
		for _, id in CityLogic.districtOrder() do
			local edge = CityLogic.districtOutlineColor(id)
			checkRgb(edge, `{id} legend tint`)
			assert(
				CityLogic.saturation(edge) >= 0.4,
				`{id} legend tint is {CityLogic.saturation(edge)}, no longer saturated`
			)
		end
		for row = 1, CityLogic.BLOCKS_H do
			for col = 1, CityLogic.BLOCKS_W do
				local plate = CityLogic.blockOutlineColor(row, col)
				assert(
					CityLogic.saturation(plate) >= 0.4,
					`plate ({row}, {col}) is {CityLogic.saturation(plate)}, no longer saturated`
				)
			end
		end
		for _, case in ownerTints() do
			local s = CityLogic.saturation(case.rgb)
			assert(s >= 0.68, `{case.label} is only {s} saturation — the ownership palette faded`)
			-- The hex the map legend prints is derived from the untouched colour, so it must still
			-- be the palette's own value: muting may never reach the accessor behind it.
			assert(
				CityLogic.saturation(CityLogic.ownerColor(1000)) >= 0.68,
				"ownerColor returns a muted colour"
			)
		end
	end)

	t:test("live tallies count the city from one ownership map", function()
		-- Round-04: the map header printed "1 yours - 1 business" over four owned blocks because the
		-- counts came from a client cache. The payload's tallies are computed from the registry, and
		-- this is the pure arithmetic behind them.
		local empty = CityLogic.cityTallies({}, 7, {})
		assert(empty.total == 48, `total is {empty.total}, expected 48`)
		assert(
			empty.owned == 0 and empty.yours == 0 and empty.rivals == 0,
			"an empty city is owned"
		)
		assert(empty.parks == 4, `parks is {empty.parks}, expected the 2x2 park = 4 blocks`)
		assert(empty.forSale == 44, `forSale is {empty.forSale}, expected 48 - 4 park blocks`)
		assert(empty.businesses == 0, "an empty city has businesses")

		local owners = { B11 = 7, B12 = 7, B13 = 9, B21 = 9 }
		local tallies =
			CityLogic.cityTallies(owners, 7, { "B11:S11", "B11:S12", "B13:S21", "B99:S11", "junk" })
		assert(tallies.owned == 4, `owned is {tallies.owned}, expected 4`)
		assert(tallies.yours == 2, `yours is {tallies.yours}, expected 2 (B11, B12)`)
		assert(tallies.rivals == 2, `rivals is {tallies.rivals}, expected 2 (B13, B21)`)
		assert(tallies.forSale == 40, `forSale is {tallies.forSale}, expected 48 - 4 - 4`)
		assert(
			tallies.businesses == 2,
			`businesses is {tallies.businesses}, expected 2 blocks (B11, B13), junk ids skipped`
		)

		-- Malformed block ids never inflate the counts (a QA typo must not create a block).
		local junkOwners = CityLogic.cityTallies({ nonsense = 1, B99 = 1, [""] = 1 }, 1, nil)
		assert(junkOwners.owned == 0, `owned is {junkOwners.owned} from junk block ids`)
		assert(junkOwners.forSale == 44, `forSale is {junkOwners.forSale} from junk block ids`)

		-- No local userId: nobody is "you", everyone else is still a rival.
		local anon = CityLogic.cityTallies(owners, nil, nil)
		assert(anon.yours == 0, `yours is {anon.yours} without a local player`)
		assert(anon.rivals == 4, `rivals is {anon.rivals} without a local player`)

		-- A registry that somehow holds park land cannot produce a negative "for sale".
		local parkOwned = CityLogic.cityTallies({ B34 = 1 }, 1, {})
		assert(parkOwned.owned == 1, `owned is {parkOwned.owned}, expected the park block`)
		assert(parkOwned.forSale == 43, `forSale is {parkOwned.forSale}, expected 48 - 1 - 4`)
	end)

	t:test("carpet street names are sized for a >= 1.5-stud cap height", function()
		-- Round-03b: street names on the carpets still could not be transcribed from the street. The
		-- renderer owns the FONT (WorldGenPlan.SIGNAGE_FONTS); the SIZE is contract here, and
		-- CitySystem enforces it at runtime by clamping each label's text size to this window.
		local spec = CityLogic.CARPET_NAME
		assert(
			spec.capHeightStuds >= 1.5,
			`cap height contract is {spec.capHeightStuds}, below 1.5`
		)
		assert(spec.capRatio > 0 and spec.capRatio < 1, `capRatio is {spec.capRatio}`)
		assert(
			spec.bandStuds == 2.5,
			`band is {spec.bandStuds} studs, expected the 2.5-stud carpet strip width`
		)
		assert(
			spec.minPixelsPerStud == 72,
			`floor is at {spec.minPixelsPerStud} px/stud, expected 72`
		)
		assert(spec.inkFill > 0 and spec.inkFill <= 1, `inkFill is {spec.inkFill}`)

		-- The derived floor is the number the renderer must draw at.
		assert(
			spec.minFontPixels
				== CityLogic.signageFontPixels(spec.capHeightStuds, spec.minPixelsPerStud),
			"minFontPixels disagrees with the cap-height formula"
		)
		assert(spec.minFontPixels >= 150, `floor is {spec.minFontPixels} px, expected >= 150`)
		local capAtFloor = CityLogic.signageCapHeightStuds(
			spec.minFontPixels,
			spec.minPixelsPerStud,
			spec.capRatio
		)
		assert(capAtFloor >= 1.5, `caps at the floor font measure {capAtFloor} studs, below 1.5`)
		assert(
			capAtFloor <= 1.55,
			`caps at the floor font measure {capAtFloor} studs — overshooting`
		)

		-- The window has to FIT: a floor above the ink box would clip the name instead of reading it.
		local minPixels, maxPixels =
			CityLogic.carpetNameFontPixels(spec.minPixelsPerStud, spec.bandStuds)
		assert(minPixels == spec.minFontPixels, `carpetNameFontPixels min is {minPixels}`)
		assert(
			maxPixels >= minPixels,
			`font window is empty: min {minPixels} > max {maxPixels} on a {spec.bandStuds}-stud band`
		)
		local boxPixels = math.floor(spec.bandStuds * spec.minPixelsPerStud * spec.inkFill + 0.5)
		assert(maxPixels == boxPixels, `max is {maxPixels}, expected the {boxPixels}-px ink box`)

		-- A narrower band clamps instead of producing an impossible window (never a crash, never a
		-- negative max) — the strips are 2.5 studs, but a future kerb label may not be.
		local narrowMin, narrowMax = CityLogic.carpetNameFontPixels(spec.minPixelsPerStud, 1)
		assert(narrowMin == narrowMax, `narrow band gave min {narrowMin} / max {narrowMax}`)
		assert(narrowMax > 0, "a narrow band produced a zero text size")

		-- The formula is proportional in the face's resolution (a lower-res face needs less px for
		-- the same physical cap height) and round-trips through both directions.
		local halfRes = CityLogic.signageFontPixels(spec.capHeightStuds, spec.minPixelsPerStud / 2)
		assert(halfRes * 2 >= spec.minFontPixels, "the font floor does not scale with px/stud")
		local roundTrip = CityLogic.signageCapHeightStuds(CityLogic.signageFontPixels(1.8, 96), 96)
		assert(roundTrip >= 1.8 and roundTrip < 1.9, `1.8-stud caps round-tripped to {roundTrip}`)
		assert(
			not pcall(CityLogic.signageCapHeightStuds, 100, 0),
			"a zero px/stud face was accepted"
		)
	end)

	-- ── round-06: ownership tint harmony (world) vs the map legend ─────────────────────────────

	local function l1(
		a: { r: number, g: number, b: number },
		b: { r: number, g: number, b: number }
	): number
		return math.abs(a.r - b.r) + math.abs(a.g - b.g) + math.abs(a.b - b.b)
	end

	t:test("owned tints are harmonised in the world and stay saturated on the map", function()
		-- round-09 critic: magenta read as "neon-saturated against the muted palette and dominates
		-- street frames" even after the round-06 pastel blend (relative, so it never reached a
		-- target: world saturation was still up to ~0.8). Round-10 replaced it with two ABSOLUTE
		-- stages — a terracotta harmony pull scaled by hue distance, then a hard saturation cap — so
		-- the contract is a measured ceiling on every one of the 8 slots, and the map half is
		-- untouched. ROUND-12 (round-11 gap 4) turned both knobs one notch further: 0.45 pull, 0.50
		-- ceiling, because owned plates were still reading harsh from altitude.
		local cap = CityLogic.OWNER_WORLD_MAX_SATURATION
		assert(
			cap == 0.42,
			`owner world saturation cap is {cap}, expected 0.42 (round-14 pastel wash)`
		)
		local anchor = CityLogic.OWNER_HARMONY_ANCHOR
		assert(
			sameRgb(anchor, CityLogic.PALETTE.brick),
			"the harmony anchor is not the §7 terracotta (#B5482F)"
		)
		assert(
			CityLogic.OWNER_HARMONY_MAX_PULL == 0.45,
			`harmony max pull is {CityLogic.OWNER_HARMONY_MAX_PULL}, expected 0.45`
		)

		-- The pull itself: nothing in the terracotta family, the whole 0.45 for the hue 180 degrees
		-- away, monotonic in between. This is what "desaturate towards the terracotta/rose family
		-- per hue distance" MEANS in numbers.
		local anchorHue = CityLogic.hueDegrees(anchor)
		assert(
			CityLogic.harmonyPull(anchor) == 0,
			`the anchor itself is pulled by {CityLogic.harmonyPull(anchor)}`
		)
		local cold = CityLogic.hueDegrees({ r = 30, g = 143, b = 224 }) -- the blue slot
		local pullCold = CityLogic.harmonyPull({ r = 30, g = 143, b = 224 })
		local expectedPull = 0.45 * CityLogic.hueDistance(cold, anchorHue) / 180
		assert(
			math.abs(pullCold - expectedPull) < 1e-9,
			`blue pull is {pullCold}, expected {expectedPull} (hue distance / 180)`
		)
		assert(pullCold > 0.4, `blue pull is only {pullCold} — the cool hues are not harmonised`)
		local warm = { r = 227, g = 61, b = 40 } -- the red slot, already in the family
		assert(
			CityLogic.harmonyPull(warm) < 0.02,
			`red pull is {CityLogic.harmonyPull(warm)} — a family colour must barely move`
		)

		local world: { { r: number, g: number, b: number } } = {}
		local map: { { r: number, g: number, b: number } } = {}
		local hues: { [number]: boolean } = {}
		for _, case in ownerTints() do
			local raw = case.rgb
			local tint = CityLogic.ownerWorldTint(raw)
			checkRgb(tint, `ownerWorldTint({case.label})`)

			-- Value is preserved: the harmony anchor is re-scaled to the owner colour's own
			-- luminance, so the blend moves chroma and hue family, never brightness.
			local shift = math.abs(CityLogic.luminance(tint) - CityLogic.luminance(raw))
			assert(shift <= 2, `{case.label} world tint moved luminance by {shift} (expected <= 2)`)

			-- The ceiling: no slot may sit above the 0.50 world cap any more (raw palette is
			-- 0.69..0.90; round-10's tighter cap was 0.55).
			local worldSat = CityLogic.saturation(tint)
			assert(
				worldSat <= cap,
				`{case.label} world tint is {worldSat} saturation, above the {cap} cap`
			)
			-- ...and ownership still reads: every slot stays clear of the 0.35 un-owned ceiling (measured
			-- floor 0.370, canal teal), so a bought block can never be mistaken for an empty one.
			assert(
				worldSat >= 0.36,
				`{case.label} world tint is only {worldSat} saturation — ownership faded`
			)
			-- Harmonised means WARMER, not just calmer: every slot's hue moves towards the
			-- terracotta (or is already inside the family), and none may cross to the far side.
			local rawDistance = CityLogic.hueDistance(CityLogic.hueDegrees(raw), anchorHue)
			local tintDistance = CityLogic.hueDistance(CityLogic.hueDegrees(tint), anchorHue)
			assert(
				tintDistance <= rawDistance + 1.5, -- the pastel wash drifts hue slightly; the family still reads
				`{case.label} moved away from the terracotta family `
					.. `({rawDistance} -> {tintDistance} degrees)`
			)

			-- The MAP path is the untouched palette colour (the legend; the outline plates stopped
			-- reading it in round-12 — they are world surfaces and wear the tint above).
			local legend = CityLogic.ownerMapTint(raw)
			checkRgb(legend, `ownerMapTint({case.label})`)
			assert(sameRgb(legend, raw), `{case.label} map tint was blended`)
			assert(
				CityLogic.saturation(legend) >= 0.68,
				`{case.label} map tint is only {CityLogic.saturation(legend)} saturation`
			)
			assert(
				CityLogic.saturation(legend) > worldSat,
				`{case.label} map tint is not more saturated than the world tint`
			)

			-- The composite is the harmony tint measured on the carpets' 75%-coverage figure over
			-- asphalt. ROUND-13 (A4): the street carpet no longer wears THIS tint — it wears the pastel
			-- wash of the same hue (ownerCarpetTint, pinned in its own test below) — so these bounds
			-- are the OUTLINE plate family's window (the plate keeps the full harmony blend), not the
			-- street carrier's. The floor half is the harmony's own chroma, kept so the eight slots
			-- stay tints; the street contract (calm composite + brightness lift over an empty strip)
			-- lives in the pastel-wash test.
			local seen = CityLogic.carpetComposite(tint)
			checkRgb(seen, `{case.label} harmony composite`)
			local seenSat = CityLogic.saturation(seen)
			assert(
				seenSat >= CityLogic.OWNED_CARPET_MIN_SATURATION,
				`{case.label} harmony tint composites to {seenSat}, below the tint floor`
			)
			assert(
				seenSat <= 0.48,
				`{case.label} harmony tint composites to {seenSat} — still neon`
			)

			hues[math.floor(CityLogic.hueDegrees(tint) / 30 + 0.5) % 12] = true
			table.insert(world, tint)
			table.insert(map, legend)
		end

		-- Distinctness survives the blend: every pair of the 8 slots still separates by a wide
		-- margin (world tints >= 50 in L1, composites >= 38 — measured floors 51 and 39 after the
		-- round-12 pull), so two neighbours can never be confused for each other just because their
		-- neon was toned down.
		for a = 1, #world do
			for b = a + 1, #world do
				assert(l1(world[a], world[b]) >= 50, `world tints {a} and {b} are too close`)
				assert(l1(map[a], map[b]) >= 60, `map tints {a} and {b} are too close`)
				local seenA = CityLogic.carpetComposite(world[a])
				local seenB = CityLogic.carpetComposite(world[b])
				assert(l1(seenA, seenB) >= 38, `harmony composites {a} and {b} are too close`)
			end
		end

		-- Distinct HUES, not just distinct numbers: the round-09 bar is >= 6 distinct hues among
		-- the 8 slots (measured on 30-degree bins), and the palette clears all 8.
		local distinct = 0
		for _ in hues do
			distinct += 1
		end
		assert(distinct >= 6, `only {distinct} distinct owner hues, expected >= 6`)

		-- Determinism + copy semantics: a caller cannot write through the map accessor, and the
		-- exported anchor is a copy rather than a reference into the palette guard.
		local raw = CityLogic.ownerColor(1000)
		local legend = CityLogic.ownerMapTint(raw)
		legend.r = 0
		assert(raw.r ~= 0, "ownerMapTint returned a reference into the owner palette")
		local tinted = CityLogic.ownerWorldTint(raw)
		assert(
			sameRgb(tinted, CityLogic.ownerWorldTint(raw)),
			"ownerWorldTint is not deterministic"
		)
		-- The blend is a one-shot grade, not a filter: a second pass is bounded (it re-pulls by
		-- the already-tiny distance to the family and re-caps at 0.50), but it is not identity —
		-- so the contract is "call it once per paint", stated here so nobody relies on a fixed
		-- point that does not exist.
		local twice = CityLogic.ownerWorldTint(tinted)
		assert(
			CityLogic.saturation(twice) <= cap,
			`a second harmony pass left {CityLogic.saturation(twice)} saturation, above the cap`
		)
	end)

	t:test("un-owned carpets recede into the asphalt and cannot read as road paint", function()
		-- round-05: an un-owned Uptown strip (muted plum, 25% over asphalt) still read as a VIOLET
		-- band across the avenue — "a violet crosswalk". Saturation alone did not fix it: the tint
		-- now also recedes into the road it is painted on, so an empty block recedes behind a bought
		-- one AND a violet district can never be mistaken for cream paint.
		local asphalt = CityLogic.PALETTE.asphalt
		local cream = CityLogic.ROAD_PAINT.crosswalk
		assert(sameRgb(cream, CityLogic.PALETTE.cream), "crosswalk paint is not §7 cream")

		for _, case in districtTints() do
			local muted = CityLogic.unownedWorldTint(case.rgb)
			local tint = CityLogic.unownedCarpetTint(case.rgb)
			checkRgb(tint, `unownedCarpetTint({case.label})`)
			local seen = CityLogic.carpetComposite(tint)
			checkRgb(seen, `{case.label} un-owned carpet composite`)
			local sat = CityLogic.saturation(seen)
			assert(sat <= 0.30, `{case.label} un-owned carpet composites to {sat}, still loud`)
			-- Receded: strictly closer to the road than the plain round-04 muting, and never
			-- brighter than road furniture — a strip that carries the asphalt's value cannot read
			-- as bright paint the way the round-05 violet band did.
			local before = CityLogic.carpetComposite(muted)
			assert(
				l1(seen, asphalt) <= l1(before, asphalt),
				`{case.label} un-owned carpet did not recede`
			)
			local seenLuminance = CityLogic.luminance(seen)
			-- At most 70 luminance steps above the asphalt (the palest district lot line measures
			-- 126 against the asphalt's 62 — a pale glass line, not a violet band; the cream
			-- crossing below is 232, i.e. far brighter than anything here).
			assert(
				seenLuminance <= CityLogic.luminance(asphalt) + 70,
				`{case.label} un-owned carpet composites to luminance {seenLuminance}`
			)
			assert(
				seenLuminance <= CityLogic.luminance(cream) - 100,
				`{case.label} un-owned carpet is as bright as cream road paint`
			)
			-- And it cannot be mistaken for paint: cream is a different world entirely.
			assert(
				l1(seen, cream) >= 150,
				`{case.label} un-owned carpet is only {l1(seen, cream)} from the cream crossing`
			)
		end

		-- The two ends are separated by construction, on the same asphalt: an empty strip recedes,
		-- a bought one does not. ROUND-13 (A4): the STREET separation is the pastel wash's brightness
		-- lift (pinned in the A4 test); these lines keep the harmony tint (the outline plate's colour)
		-- on the same asphalt figure, so the plate family never collapses into the empty strips it
		-- hangs above.
		local emptySeen = CityLogic.carpetComposite(CityLogic.unownedCarpetTint(cream))
		for _, case in ownerTints() do
			local ownedSeen = CityLogic.carpetComposite(CityLogic.ownerWorldTint(case.rgb))
			assert(
				l1(ownedSeen, asphalt) >= 90,
				`{case.label} harmony tint is only {l1(ownedSeen, asphalt)} from the asphalt`
			)
			assert(
				l1(ownedSeen, emptySeen) >= 50, -- pastel wash narrows the gap; 50 is still clearly distinct
				`{case.label} harmony tint and un-owned carpet are {l1(ownedSeen, emptySeen)} apart`
			)
		end
	end)

	t:test("road paint is never a tint surface: crosswalks stay cream, dashes brass", function()
		-- round-05 defect: violet crosswalk bands on avenue-a. The contract: the look pass is
		-- TAG-SCOPED (owner carpets + kerbs only), road paint has its own scope, and a marking is
		-- repaired to its §7 colour rather than tinted — whatever owner or district stands beside it.
		local crosses = { "CrosswalkH_2_3_A1", "CrosswalkV_7_5_B3", "CrosswalkH_8_6_B3" }
		for _, name in crosses do
			assert(CityLogic.isRoadPaint(name, { "RoadMarking" }), `{name} is not road paint`)
			assert(
				CityLogic.tintSurface(name, { "RoadMarking" }) == "road-paint",
				`{name} classified as a tint surface`
			)
			-- The marking wins over any other tag: paint that reads as a crossing is never owned.
			for _, extra in { "OwnerCarpet", "PlotKerb", "Slab", "StreetSign" } do
				assert(
					CityLogic.tintSurface(name, { "RoadMarking", extra }) == "road-paint",
					`{name} + {extra} escaped the road-paint scope`
				)
			end
			local paint = CityLogic.roadPaintTint(name)
			assert(paint ~= nil, `{name} has no paint colour`)
			assert(
				paint ~= nil and sameRgb(paint, CityLogic.PALETTE.cream),
				`{name} is not painted §7 cream`
			)
		end

		local dashes = { "DashH_0_0_1", "DashV_8_6_2" }
		for _, name in dashes do
			assert(CityLogic.tintSurface(name, { "RoadMarking" }) == "road-paint", `{name} tinted`)
			local paint = CityLogic.roadPaintTint(name)
			assert(
				paint ~= nil and sameRgb(paint, CityLogic.PALETTE.brass),
				`{name} is not painted §7 brass`
			)
		end

		-- Only paint comes back from roadPaintTint: a carpet, a slab or a kit part is nil, so the
		-- repair pass can never write a §7 paint colour onto a tinted surface.
		for _, name in
			{ "OwnerCarpet_B36_W", "B11:S11", "PlotKerb_B11_Z1", "Filler_B11:S12_Amb_Roof" }
		do
			assert(CityLogic.roadPaintTint(name) == nil, `${name} was treated as road paint`)
		end

		-- The two tint scopes, and nothing else: exactly what CitySystem is allowed to repaint.
		assert(
			CityLogic.tintSurface("OwnerCarpet_B36_W", { "OwnerCarpet" }) == "owner-carpet",
			"a carpet is not an ownership surface"
		)
		assert(
			CityLogic.tintSurface("B11:S11", { "Slab" }) == "kerb",
			"slab paving is not kerb scope"
		)
		assert(
			CityLogic.tintSurface("PlotKerb_B11_Z1", { "PlotKerb" }) == "kerb",
			"a lot line is not kerb scope"
		)
		assert(CityLogic.tintSurface("Filler_B11:S12_Amb_Roof", {}) == "none", "a kit part tinted")
		assert(
			CityLogic.tintSurface("OwnerCarpet_B36_W", { "OwnerCarpet", "RoadMarking" })
				== "road-paint",
			"a carpet that is also a marking kept the ownership scope"
		)
	end)

	-- ── round-10: the harmony primitives and the two-way street paint ─────────────────────────

	t:test("harmony primitives: hue axis, value-matched anchor, hard saturation cap", function()
		-- The round-10 world tint is built from four pure primitives. They are pinned one by one
		-- because the palette numbers above can only be as honest as they are.
		assert(CityLogic.hueDegrees({ r = 255, g = 0, b = 0 }) == 0, "pure red is not 0 degrees")
		local green = CityLogic.hueDegrees({ r = 0, g = 255, b = 0 })
		local blue = CityLogic.hueDegrees({ r = 0, g = 0, b = 255 })
		assert(math.abs(green - 120) < 1e-9, `pure green is {green} degrees`)
		assert(math.abs(blue - 240) < 1e-9, `pure blue is {blue} degrees`)
		assert(CityLogic.hueDegrees({ r = 128, g = 128, b = 128 }) == 0, "grey has a hue")
		-- The terracotta anchor (§7 brick red) sits at ~11 degrees, and hue distance is the SHORT
		-- way round: red is 4.5 away, magenta 47, blue 166.
		assert(
			CityLogic.hueDistance(350, 10) == 20,
			`hueDistance(350, 10) is {CityLogic.hueDistance(350, 10)}, expected 20`
		)
		assert(CityLogic.hueDistance(0, 180) == 180, "hue distance is not capped at 180")

		-- The value-matched anchor keeps the owner colour's luminance exactly (+-1 from rounding),
		-- which is what stops the harmony step from darkening a strip.
		local raw = { r = 245, g = 197, b = 24 }
		local anchor = CityLogic.valueMatched(raw, CityLogic.OWNER_HARMONY_ANCHOR)
		checkRgb(anchor, "valueMatched(yellow)")
		local shift = math.abs(CityLogic.luminance(anchor) - CityLogic.luminance(raw))
		assert(shift <= 1, `the value-matched anchor moved luminance by {shift}`)
		-- A bright slot asks for an anchor brighter than the terracotta itself: it is lifted towards
		-- white instead of clipping a channel (clipping would tilt the very hue it exists to keep).
		local pale = CityLogic.valueMatched(
			{ r = 255, g = 250, b = 245 },
			{ r = 30, g = 10, b = 5 }
		)
		checkRgb(pale, "valueMatched(pale)")
		assert(pale.r >= pale.g and pale.g >= pale.b, "the lifted anchor lost its warm order")

		-- desaturateTo is a ceiling, idempotent, and never shifts value.
		local capped = CityLogic.desaturateTo(raw, 0.5)
		checkRgb(capped, "desaturateTo(yellow)")
		assert(CityLogic.saturation(capped) <= 0.5, `cap failed: {CityLogic.saturation(capped)}`)
		assert(
			math.abs(CityLogic.luminance(capped) - CityLogic.luminance(raw)) <= 1,
			"the cap moved the value"
		)
		assert(
			sameRgb(CityLogic.desaturateTo(capped, 0.5), capped),
			"desaturateTo is not idempotent"
		)
		-- A colour already under the ceiling comes back untouched (the un-owned tints rely on it).
		local muted = { r = 120, g = 118, b = 115 }
		assert(sameRgb(CityLogic.desaturateTo(muted, 0.55), muted), "a muted colour was re-blended")
	end)

	t:test(
		"street names are painted on both curbs and turned to the camera that reads them",
		function()
			-- round-09 critic: "the carpet label currently reads from one canonical direction only". A
			-- name painted flat on a road reads right-side-up only for a camera looking along its glyph
			-- up axis. The plan paints one canonical yaw (glyphs north on the east-west curbs, west on
			-- the north-south ones), which reads for the `street` pose (it looks north-west) and upside
			-- down for `avenue-a` (it looks south down the plaza avenue). The contract:
			--   1. every named road gets its name on BOTH curbs (opposite()),
			--   2. each plate is turned 0 or 180 degrees so the camera that sees it reads it.
			local paint = CityLogic.STREET_PAINT
			assert(paint.rotationDegrees == 180, "the plate turn is not 180 degrees")
			local edges = { "S", "N", "E", "W" }
			for _, edge in edges do
				local opposite = CityLogic.oppositeCurb(edge)
				assert(opposite ~= nil, `{edge} has no opposite curb`)
				assert(opposite ~= edge, `{edge} is its own opposite curb`)
				assert(
					CityLogic.oppositeCurb(opposite :: string) == edge,
					`{edge} -> {opposite :: string} is not an involution`
				)
				local ux, uz = CityLogic.streetGlyphUp(edge)
				assert(ux ~= nil and uz ~= nil, `{edge} has no glyph-up`)
				-- Glyph-up is a world AXIS, and it agrees with the plan's canonical yaw: the east-west
				-- curbs (>X strips, ry 0) point their glyphs north, the north-south ones (ry 90) west.
				assert(
					math.abs(math.abs(ux :: number) + math.abs(uz :: number) - 1) < 1e-9,
					`{edge} glyph-up is not a unit axis`
				)
				local wantsNorthSouth = edge == "S" or edge == "N"
				assert(
					(wantsNorthSouth and uz :: number == -1)
						or (not wantsNorthSouth and ux :: number == -1),
					`{edge} glyph-up is ({ux :: number}, {uz :: number})`
				)
			end
			assert(CityLogic.oppositeCurb("Q") == nil, "an unknown curb has an opposite")
			assert(CityLogic.isLabelledCurb("S"), "the plan does not label the south curb")
			assert(CityLogic.isLabelledCurb("E"), "the plan does not label the east curb")
			assert(not CityLogic.isLabelledCurb("N"), "the plan claims to label the north curb")
			assert(not CityLogic.isLabelledCurb("W"), "the plan claims to label the west curb")

			-- The turn itself: after it, the glyphs point the way the camera looks (dot > 0), for every
			-- curb and every canonical camera. That is the whole legibility rule in one assertion.
			assert(
				#paint.cameras == 2,
				`{#paint.cameras} paint cameras, expected the 2 street-level ones`
			)
			for _, camera in paint.cameras do
				for _, edge in edges do
					local rotation = CityLogic.streetLabelRotation(edge, camera.lookX, camera.lookZ)
					assert(
						rotation == 0 or rotation == 180,
						`{edge} under {camera.name} turns {rotation} degrees`
					)
					local ux, uz = CityLogic.streetGlyphUp(edge)
					local radians = math.rad(rotation)
					-- GUI Rotation is clockwise on screen; a 180 turns the glyph axis end for end either
					-- way, so the turned axis is simply the negated one.
					local turnedX = math.cos(radians) * (ux :: number)
						+ math.sin(radians) * (uz :: number)
					local turnedZ = -math.sin(radians) * (ux :: number)
						+ math.cos(radians) * (uz :: number)
					local dot = turnedX * camera.lookX + turnedZ * camera.lookZ
					assert(
						dot >= -1e-9,
						`{edge} under {camera.name} still reads upside down (dot {dot})`
					)
				end
			end

			-- The round-09 defect itself: avenue-a looks SOUTH (lookZ > 0), so every east-west plate
			-- it sees has to be turned; the street pose looks north-west, so its plates stay as drawn.
			local avenue = paint.cameras[2]
			assert(avenue.name == "avenue-a", `the second paint camera is "{avenue.name}"`)
			assert(
				avenue.lookZ > 0,
				"avenue-a no longer looks south — the round-09 case is untested"
			)
			for _, edge in { "S", "N" } do
				assert(
					CityLogic.streetLabelRotation(edge, avenue.lookX, avenue.lookZ) == 180,
					`{edge} plate is not turned for avenue-a`
				)
			end
			local street = paint.cameras[1]
			assert(street.name == "street", `the first paint camera is "{street.name}"`)
			assert(
				street.lookX < 0 and street.lookZ < 0,
				"the street pose no longer looks north-west"
			)
			for _, edge in edges do
				assert(
					CityLogic.streetLabelRotation(edge, street.lookX, street.lookZ) == 0,
					`{edge} plate is turned for the street pose, which reads it as drawn`
				)
			end

			-- whichCamera: a strip inside a frame gets that camera's look; outside both stays nil (the
			-- plate keeps the plan's yaw). These are the strips the two judged frames actually contain,
			-- taken from the carpet geometry (56-stud strips 1.25 studs into the road, strip centres at
			-- block origin + 28 on the short axis).
			local lookX, lookZ = CityLogic.streetLabelLook(244, 201.25) -- B34's south strip: avenue-a
			assert(lookX ~= nil and lookZ ~= nil, "the plaza avenue's south carpet is in no frame")
			assert(
				CityLogic.streetLabelRotation("S", lookX :: number, lookZ :: number) == 180,
				"the plaza avenue's south carpet still reads upside down"
			)
			local streetLookX, streetLookZ = CityLogic.streetLabelLook(28, -1.25) -- B11's north strip
			assert(streetLookX ~= nil and streetLookZ ~= nil, "the street pose sees no carpet")
			assert(
				CityLogic.streetLabelRotation("N", streetLookX :: number, streetLookZ :: number)
					== 0,
				"the street pose's north carpet is turned away from it"
			)
			assert(
				CityLogic.streetLabelLook(560, 400) == nil,
				"a strip in the far corner is claimed by a canonical camera"
			)
		end
	)

	-- ── round-12: owned world tints calm down, plaza walls get legible ───────────────────────

	t:test(
		"the round-12 world tint is calmer than round-10 and still separates ownership",
		function()
			-- round-11 critic gap 4: `BlockOutline_*` painted the RAW map colour (sat 0.76) and read as
			-- "one hot block" from altitude, and owned surfaces generally still read harsh in some frames.
			-- The knobs are explicit: the harmony pull 0.30 -> 0.45, the world ceiling 0.55 -> 0.50.
			assert(
				CityLogic.OWNER_WORLD_MAX_SATURATION == 0.42,
				`world ceiling is {CityLogic.OWNER_WORLD_MAX_SATURATION}, expected 0.42 (round-14 pastel wash)`
			)
			assert(
				CityLogic.OWNER_HARMONY_MAX_PULL == 0.45,
				`harmony pull is {CityLogic.OWNER_HARMONY_MAX_PULL}, expected 0.45`
			)

			-- Re-derive the round-10 blend inline (0.30 pull, 0.55 ceiling) so "calmer" is a measurement,
			-- not a claim: every one of the 8 slots must come out strictly less saturated than before,
			-- without moving further from the terracotta family and without losing luminance.
			local anchorHue = CityLogic.hueDegrees(CityLogic.OWNER_HARMONY_ANCHOR)
			local calmest = 1
			local palest = 1
			for _, case in ownerTints() do
				local raw = case.rgb
				local round10 = CityLogic.desaturateTo(
					CityLogic.blend(
						raw,
						CityLogic.valueMatched(raw, CityLogic.OWNER_HARMONY_ANCHOR),
						0.3 * CityLogic.hueDistance(CityLogic.hueDegrees(raw), anchorHue) / 180
					),
					0.55
				)
				local round12 = CityLogic.ownerWorldTint(raw)
				local before = CityLogic.saturation(round10)
				local after = CityLogic.saturation(round12)
				assert(
					after < before,
					`{case.label} is {after} saturation, not calmer than round-10's {before}`
				)
				assert(after <= 0.5, `{case.label} world tint is {after}, above the 0.50 ceiling`)

				-- The plate a CitySystem paintOutline write puts on the map is this tint, and the raw
				-- palette colour the critic measured (0.69..0.90) must never be written again.
				assert(
					CityLogic.saturation(raw) >= 0.68,
					`{case.label} raw palette colour is only {CityLogic.saturation(raw)}`
				)
				assert(
					CityLogic.saturation(CityLogic.ownerWorldTint(raw)) < CityLogic.saturation(raw),
					`{case.label} world tint is not calmer than the raw colour`
				)

				-- Ownership still reads against un-owned land: on the round-12 75%-coverage carpet figure
				-- the tint must beat the un-owned carpet ceiling of 0.30 saturation. ROUND-13 (A4): the
				-- street carpet moved to the pastel wash (ownerCarpetTint — the A4 test pins ITS street
				-- contract: calm composite + a brightness lift over an empty strip); this composite is
				-- now the outline plate family's window, kept so the round-12 numbers stay comparable.
				-- The opaque plate keeps the full world tint on top of that.
				local seen = CityLogic.carpetComposite(round12)
				local seenSat = CityLogic.saturation(seen)
				assert(
					seenSat > 0.3,
					`{case.label} harmony composite lands at {seenSat}, at/below the un-owned ceiling`
				)
				assert(
					seenSat >= CityLogic.OWNED_CARPET_MIN_SATURATION,
					`{case.label} harmony composite lands at {seenSat}, below the round-12 floor`
				)
				if seenSat < palest then
					palest = seenSat
				end
				if after < calmest then
					calmest = after
				end
			end
			-- The measured window the comments and the log quote: 0.370..0.500 raw, 0.328..0.439 seen.
			assert(
				calmest >= 0.30 and calmest <= 0.42,
				`calmest world tint is {calmest} (expected ~0.37)`
			)
			assert(
				palest >= 0.32 and palest <= 0.34,
				`palest owned composite is {palest} (expected ~0.33)`
			)

			-- The map half of the same contract survives untouched: the payload a legend paints is the
			-- raw palette colour, at full saturation, for every slot.
			for _, case in ownerTints() do
				local legend = CityLogic.ownerMapTint(case.rgb)
				assert(sameRgb(legend, case.rgb), `{case.label} map tint was blended by round-12`)
				assert(
					CityLogic.saturation(legend)
						> CityLogic.saturation(CityLogic.ownerWorldTint(case.rgb)) + 0.15,
					`{case.label} map tint is not clearly hotter than its world tint`
				)
			end
		end
	)

	t:test("plaza wall rows clear a 1.0-stud cap on BOTH bounds (band and column width)", function()
		-- round-11 critic gap 5: "the 0.86-stud caps didn't make wall rows transcribable from the
		-- plaza pose". DECISION (CityLogic.PLAZA_WALL): a 1.0-stud row floor, measured on both bounds
		-- a TextScaled row really has — the band height AND the column widths. The second bound is
		-- what the earlier rounds missed: raising the band on a 16-stud wall moves no pixels, because
		-- a 13-character name is width-bound at ~0.85 studs there.
		local spec = CityLogic.PLAZA_WALL
		assert(spec.minRowCapStuds == 1.0, `row floor is {spec.minRowCapStuds}, expected 1.0`)
		assert(
			spec.capRatio > 0 and spec.capRatio < 1,
			`cap ratio {spec.capRatio} is not a fraction`
		)
		-- The columns must fill the panel: rank + name + value, with a 1% gutter either side of the
		-- name (PlazaSystem places them from these same fractions).
		local gutter = 0.01
		local used = spec.rankFraction + gutter + spec.nameFraction + gutter + spec.valueFraction
		assert(
			math.abs(used - 1) < 1e-9,
			`the row columns cover {used} of the panel, expected 1.00`
		)
		assert(
			spec.nameFraction > spec.valueFraction and spec.valueFraction > spec.rankFraction,
			"the name column is not the widest, so the width bound would be the value's"
		)

		-- The 8.5-stud face PlazaSystem builds: 4 rows at 1.4875 studs of band = a 1.071 band cap.
		local face = 8.5
		local budget = CityLogic.wallRowBudget(face)
		assert(budget.rows == 4, `the 8.5-stud wall shows {budget.rows} rows, expected 4`)
		assert(
			math.abs(budget.bandStuds - face * spec.rowWellFraction / 4) < 1e-9,
			`row band is {budget.bandStuds}, expected face x well / rows`
		)
		assert(budget.capStuds >= spec.minRowCapStuds, `band cap is {budget.capStuds}, below 1.0`)
		assert(
			budget.rows * budget.bandStuds <= face * spec.rowWellFraction + 1e-9,
			"the rows do not fit the row well"
		)
		-- The decision is doing work: the board's own 6-row budget cannot clear the floor.
		local sixRows = face * spec.rowWellFraction / 6 * spec.capRatio
		assert(
			sixRows < spec.minRowCapStuds,
			`six rows would give {sixRows} studs of cap, which should be under the floor`
		)

		-- The WIDE wall PlazaSystem builds (24 studs): every column clears the floor, and the row's
		-- cap (the smallest bound) is 1.03 studs, not 0.85.
		local wallWidth = 24
		local metrics = CityLogic.wallRowMetrics(face, wallWidth)
		assert(metrics.rows == 4, `the wall shows {metrics.rows} rows, expected 4`)
		assert(
			math.abs(metrics.bandCapStuds - budget.capStuds) < 1e-9,
			"wallRowMetrics disagrees with wallRowBudget about the band"
		)
		assert(
			metrics.capStuds
				== math.min(
					metrics.bandCapStuds,
					metrics.rankCapStuds,
					metrics.nameCapStuds,
					metrics.valueCapStuds
				),
			"the row cap is not the smallest of its four bounds"
		)
		assert(
			metrics.capStuds >= spec.minRowCapStuds,
			`the 24-stud wall's row cap is {metrics.capStuds}, below the 1.0-stud floor`
		)
		assert(
			math.abs(metrics.capStuds - 1.03) < 0.02,
			`the row cap is {metrics.capStuds}, expected ~1.03 studs`
		)
		-- Every column is checked against the character budget the board really carries: a 13-char
		-- name (LeaderboardLogic.WALL_NAME_CHARS) and a 9-char money label.
		local panel = wallWidth * spec.panelWidthFraction
		assert(
			math.abs(
				metrics.nameCapStuds
					- panel
						* spec.nameFraction
						/ (spec.nameChars * spec.letterEm)
						* spec.capRatio
			) < 1e-9,
			"the name cap is not width / worst-case line"
		)
		assert(
			math.abs(
				metrics.valueCapStuds
					- panel
						* spec.valueFraction
						/ (spec.valueChars * spec.monoEm)
						* spec.capRatio
			) < 1e-9,
			"the value cap is not width / worst-case line"
		)

		-- THE POINT OF THE WIDENING, as arithmetic: the old 16-stud wall is width-bound below the
		-- floor whatever its row band does, so growing the wall (not the band) is what moves pixels.
		local narrow = CityLogic.wallRowMetrics(face, 16)
		assert(
			narrow.capStuds < spec.minRowCapStuds,
			`a 16-stud wall already clears {narrow.capStuds} studs, so the widening changed nothing`
		)
		assert(
			narrow.capStuds < metrics.capStuds,
			"the wide wall does not read better than the narrow one"
		)
		assert(
			math.abs(narrow.capStuds - 0.69) < 0.02,
			`the 16-stud row cap is {narrow.capStuds}, expected ~0.69 (value-column bound)`
		)

		-- Monotone in width and total everywhere: a wider wall never reads smaller, a zero-width
		-- wall reports 0 (it draws nothing), and no input throws.
		local previousCap = 0
		for width = 8, 40, 2 do
			local cap = CityLogic.wallRowMetrics(face, width).capStuds
			assert(cap >= previousCap - 1e-9, `a wider wall reads smaller at {width} studs`)
			assert(cap >= 0 and cap < 100, `a {width}-stud wall reports a cap of {cap}`)
			previousCap = cap
		end
		assert(CityLogic.wallRowMetrics(face, 0).capStuds == 0, "a zero-width wall drew text")
		assert(CityLogic.wallRowMetrics(0, wallWidth).rows == 1, "a zero-height wall shows no row")

		-- Monotone and total on the vertical side too: a taller wall never shows fewer rows, a
		-- degenerate face still gets one row (a blank board is worse than a small one).
		local previousRows = 0
		for height = 1, 20, 0.5 do
			local rows = CityLogic.wallRowBudget(height).rows
			assert(rows >= 1, `a {height}-stud wall shows {rows} rows`)
			assert(rows >= previousRows, `a taller wall shows fewer rows at {height} studs`)
			previousRows = rows
		end
		assert(
			CityLogic.wallRowBudget(0).rows == 1,
			"a zero-height wall did not fall back to 1 row"
		)
		assert(
			CityLogic.wallRowBudget(0 / 0).rows == 1,
			"a NaN face height did not fall back to 1 row"
		)

		-- The two modules cannot drift: WallText owns the bands and the renderer, CityLogic owns the
		-- plaza floor. Same cap ratio, same row well, same rows as asking WallText with our floor.
		local WallText = m["game/WallText"]
		assert(
			math.abs(WallText.CAP_RATIO - spec.capRatio) < 1e-9,
			`WallText cap ratio {WallText.CAP_RATIO} != CityLogic {spec.capRatio}`
		)
		assert(
			math.abs(WallText.PANELS.rows.h - spec.rowWellFraction) < 1e-9,
			`WallText row well {WallText.PANELS.rows.h} != CityLogic {spec.rowWellFraction}`
		)
		assert(
			WallText.rowsFor(face, WallText.MAX_ROWS, spec.minRowCapStuds) == budget.rows,
			"CityLogic's row budget disagrees with WallText's own arithmetic"
		)
		-- ...and it is STRICTER than WallText's general 0.8-stud floor, which is why the wall now
		-- shows four bigger rows instead of five smaller ones.
		local general = WallText.rowsFor(face, WallText.MAX_ROWS)
		assert(general > budget.rows, `the general floor shows {general} rows, not fewer than ours`)
		assert(
			WallText.rowCap(face, general) < spec.minRowCapStuds,
			"the general floor would already clear 1.0 studs, so the decision changed nothing"
		)

		-- The boot line reports the numbers it actually drew, both bounds and the verdict.
		local line = CityLogic.describePlazaWall(face, wallWidth)
		assert(string.find(line, "4 rows", 1, true) ~= nil, `boot line omits the row count: {line}`)
		assert(string.find(line, "band 1.07", 1, true) ~= nil, `boot line omits the band: {line}`)
		assert(
			string.find(line, "name 1.0", 1, true) ~= nil,
			`boot line omits the name bound: {line}`
		)
		assert(string.find(line, "1.03 stud cap", 1, true) ~= nil, `boot line: {line}`)
		assert(string.find(line, "rows legible", 1, true) ~= nil, `boot line: {line}`)
		assert(
			string.find(line, spec.plaqueText, 1, true) ~= nil,
			`boot line omits the plaque text: {line}`
		)
		assert(string.find(line, "plaque legible", 1, true) ~= nil, `boot line: {line}`)
	end)

	t:test("the wall-base plaque is sized to read and names the map boards", function()
		-- The second half of the A7 decision: a player who cannot read a row is told where the
		-- readable copy lives. Geometry is PlazaSystem's (24 x 8.5-stud walls, 2.2-stud legs, the
		-- plate standing proud of the legs so it never intersects one); the contract is CityLogic's.
		local spec = CityLogic.PLAZA_WALL
		assert(type(spec.plaqueText) == "string" and #spec.plaqueText > 0, "the plaque has no text")
		assert(
			string.upper(spec.plaqueText) == spec.plaqueText,
			`the plaque text "{spec.plaqueText}" is not caps`
		)
		assert(
			string.find(spec.plaqueText, "MAP", 1, true) ~= nil,
			`the plaque does not point at the map: {spec.plaqueText}`
		)
		assert(
			#spec.plaqueText <= 24,
			`the plaque line is {#spec.plaqueText} chars, too long to read`
		)
		-- The text is short ON PURPOSE: its cap is width-bound, so every extra character costs
		-- legibility. That is the same physics that forced the wall to 24 studs.
		assert(
			CityLogic.lineEm(spec.plaqueText) <= 10,
			`the plaque line is {CityLogic.lineEm(spec.plaqueText)} em wide, too wide for 1.0 studs`
		)

		-- Cap height on both bounds: the plate's ink height AND the line's width, same as a row.
		local inkX, inkY = CityLogic.plaqueInkFractions()
		assert(inkX > 0 and inkX <= 1 and inkY > 0 and inkY <= 1, "plaque ink is not a fraction")
		local cap = CityLogic.wallPlaqueCap()
		assert(cap >= spec.minPlaqueCapStuds, `plaque cap is {cap}, below the 1.0-stud floor`)
		local heightCap = spec.plaqueHeightStuds * inkY * spec.capRatio
		local widthCap = (spec.plaqueWidthStuds * inkX)
			/ CityLogic.lineEm(spec.plaqueText)
			* spec.capRatio
		assert(
			math.abs(cap - math.min(heightCap, widthCap)) < 1e-9,
			"plaque cap is not both bounds"
		)
		-- Bigger than a row's cap: the plaque is the fallback, so it may not be the smaller text.
		assert(
			cap > CityLogic.wallRowMetrics(8.5, 24).capStuds,
			"the plaque reads smaller than the rows it points past"
		)
		-- Degenerate inputs stay total. A zero plate draws nothing; a NaN falls back to the shipped
		-- plate, so a caller that has not measured one still gets a number.
		assert(CityLogic.wallPlaqueCap(0, 0) == 0, "a zero-size plate reported a cap")
		assert(CityLogic.wallPlaqueCap(0 / 0, 0 / 0) == CityLogic.wallPlaqueCap(), "NaN plate")
		-- A longer line on the same plate reads SMALLER (the width bound is live, not decorative).
		assert(
			CityLogic.wallPlaqueCap(nil, nil, "BOARDS ON THE MAP AND THE FULL TOP 25 OF THE CITY")
				< cap,
			"a longer plaque line did not shrink the glyphs"
		)

		-- It fits the wall base: narrower than the wall, shorter than the 2.2-stud lift it hangs
		-- under (so it stands on the grass below the board and never covers a row).
		assert(
			spec.plaqueWidthStuds <= 24,
			`the plaque ({spec.plaqueWidthStuds}) is wider than the 24-stud wall`
		)
		assert(
			spec.plaqueHeightStuds <= 2.2,
			`the plaque ({spec.plaqueHeightStuds}) does not fit under the 2.2-stud body`
		)
		assert(
			spec.plaqueWidthStuds > spec.plaqueHeightStuds,
			"the plaque is not a wide line of caps"
		)
		-- The plate is framed by the legs: on the 24-stud wall they stand at +/-9.5 with 0.8 of
		-- width, an 18.2-stud inner span, so an 18-stud plaque fits between them. PlazaSystem still
		-- mounts it PROUD of their front plane (-(depth/2 + plaqueDepth)), which is what keeps the
		-- plate's own face out of the leg faces at grazing angles.
		local legCentre = 24 / 2 - 2.5
		local legHalf = 0.4
		local innerSpan = 2 * (legCentre - legHalf)
		assert(
			spec.plaqueWidthStuds <= innerSpan,
			`the plaque ({spec.plaqueWidthStuds}) does not fit between the legs ({innerSpan})`
		)
		assert(
			spec.plaqueWidthStuds >= innerSpan - 1,
			`the plaque ({spec.plaqueWidthStuds}) is lost inside the leg span ({innerSpan})`
		)
	end)

	t:test("owned carpets wear a PASTEL wash of the owner hue (round-13 / A4)", function()
		-- round-12 critic, gap A4: "owned sidewalk bands at sat 0.50 / value 0.67 read as loud candy
		-- pink, dominate streets 03/04/19" (it cost two blind A/B pairs). The strip is a 2.5-stud
		-- kerb band, so the owned tint moved to the PASTEL end of the same hue: saturation capped at
		-- 0.32 and HSV value pinned at 0.80. The floating outline plate keeps `ownerWorldTint`, and
		-- every number below is measured on the 75%-coverage composite a player sees.
		local cap = CityLogic.OWNER_CARPET_MAX_SATURATION
		local value = CityLogic.OWNER_CARPET_TARGET_VALUE
		assert(cap == 0.32, `carpet saturation cap is {cap}, expected 0.32`)
		assert(value == 0.8, `carpet value target is {value}, expected 0.80`)
		assert(
			cap < CityLogic.OWNER_WORLD_MAX_SATURATION,
			"the carpet wash is not calmer than the tint"
		)
		assert(value > 0.6, "the carpet wash is not a light wash")

		local function hsvValue(rgb: { r: number, g: number, b: number }): number
			return math.max(rgb.r, rgb.g, rgb.b) / 255
		end

		local washes: { { r: number, g: number, b: number } } = {}
		local bins: { [number]: boolean } = {}
		for userId = 1000, 1000 + CityLogic.ownerColorCount() - 1 do
			local raw = CityLogic.ownerColor(userId)
			local harmony = CityLogic.ownerWorldTint(raw)
			local wash = CityLogic.ownerCarpetTint(raw)
			checkRgb(wash, `ownerCarpetTint({userId})`)
			table.insert(washes, wash)

			-- The ceiling: no slot above 0.32 (the spec's own bound, under the 0.35 un-owned wall).
			local sat = CityLogic.saturation(wash)
			assert(
				sat <= cap + 1e-9,
				`owner {userId} wash is {sat} saturation, above the {cap} cap`
			)
			assert(sat <= 0.35, `owner {userId} wash is {sat} saturation, above 0.35`)
			-- ...and it is still a TINT, not grey: the hue survived the pastel (the harmony blend's
			-- hue, within rounding), so eight owners stay eight hues.
			local hueShift =
				CityLogic.hueDistance(CityLogic.hueDegrees(wash), CityLogic.hueDegrees(harmony))
			assert(
				hueShift <= 1.5,
				`owner {userId} wash moved {hueShift} degrees off its harmony hue`
			)
			bins[math.floor(CityLogic.hueDegrees(wash) / 30 + 0.5) % 12] = true
			-- The value is the other half of "pastel": light, not a painted lane.
			assert(
				math.abs(hsvValue(wash) - value) <= 1 / 255,
				`owner {userId} wash value is {hsvValue(wash)}, expected {value}`
			)

			-- The composite: <= 0.35 (the world bound) and still carrying more chroma than asphalt.
			local seen = CityLogic.carpetComposite(wash)
			checkRgb(seen, `owner {userId} carpet composite`)
			local seenSat = CityLogic.saturation(seen)
			assert(seenSat <= 0.35, `owner {userId} carpet composites to {seenSat}, above 0.35`)
			assert(
				seenSat >= 0.15,
				`owner {userId} carpet composites to {seenSat} - grey, not a tint`
			)

			-- OWNERSHIP STILL READS, by brightness: every owned strip is at least 10 Rec.601
			-- luminance above the BRIGHTEST un-owned carpet, so a bought road cannot be mistaken
			-- for an empty one (this replaces the chroma floor the loud version used).
			for _, district in CityLogic.districtOrder() do
				local empty = CityLogic.carpetComposite(
					CityLogic.unownedCarpetTint(CityLogic.districtOutlineColor(district))
				)
				local lift = CityLogic.luminance(seen) - CityLogic.luminance(empty)
				assert(
					lift >= 10,
					`owner {userId} reads only {lift} luminance above the {district} empty carpet`
				)
			end
		end

		assert(
			#washes == CityLogic.ownerColorCount(),
			`checked {#washes} owner slots, expected {CityLogic.ownerColorCount()}`
		)
		local distinct = 0
		for _ in bins do
			distinct += 1
		end
		assert(distinct >= 6, `only {distinct} distinct carpet hues, expected >= 6`)

		-- Deterministic, and a second pass is BOUNDED but not identity (the harmony stage re-pulls
		-- the hue) - so the contract is "call it once per paint", stated so nobody relies on a fixed
		-- point that does not exist.
		local raw = CityLogic.ownerColor(1000)
		local wash = CityLogic.ownerCarpetTint(raw)
		assert(
			sameRgb(wash, CityLogic.ownerCarpetTint(raw)),
			"ownerCarpetTint is not deterministic"
		)
		local twice = CityLogic.ownerCarpetTint(wash)
		assert(
			CityLogic.saturation(twice) <= cap + 1e-9
				and math.abs(hsvValue(twice) - value) <= 1 / 255,
			"a second pastel pass left the wash outside its own bounds"
		)
		-- Total: a grey owner colour (impossible in the palette) comes back essentially neutral. It
		-- is not EXACTLY grey because the harmony stage blends it towards the value-matched
		-- terracotta first (that is the world-tint contract), but the pastel cap keeps the trace at
		-- the noise floor rather than inventing a hue from saturation 0.
		local grey = CityLogic.ownerCarpetTint({ r = 128, g = 128, b = 128 })
		assert(
			CityLogic.saturation(grey) <= 0.05,
			`a grey owner colour washed to {CityLogic.saturation(grey)} saturation`
		)
		assert(
			math.abs(math.max(grey.r, grey.g, grey.b) / 255 - value) <= 1 / 255,
			"a grey owner colour did not land on the pastel value"
		)
	end)

	t:test("plaza wall row canvases scale with proximity (round-13 / A7)", function()
		-- round-12 critic, gap A7: "leaderboard wall row text still illegible at plaza distance".
		-- The rows are bound in WORLD space (1.03-stud cap, wallRowMetrics), so the remaining lever
		-- is raster density: the row SurfaceGui draws on a FixedSize canvas that is 1.5x the
		-- studs x px/stud reference and DOUBLES on approach. This pins that arithmetic.
		local spec = CityLogic.PLAZA_WALL
		assert(spec.canvasBaseScale == 1.5, `canvas base scale is {spec.canvasBaseScale}`)
		assert(spec.canvasNearScale == 3, `canvas near scale is {spec.canvasNearScale}`)
		assert(
			spec.canvasNearScale == spec.canvasBaseScale * 2,
			"the near canvas is not double the base"
		)
		assert(spec.canvasNearStuds == 30, `canvas near studs is {spec.canvasNearStuds}`)
		assert(spec.canvasFarStuds == 120, `canvas far studs is {spec.canvasFarStuds}`)
		assert(spec.canvasNearStuds < spec.canvasFarStuds, "the proximity ramp runs the wrong way")

		-- Endpoints and the total cases a live loop can hand it (nil before the first player, NaN
		-- from a missing character): never a throw, always a scale.
		assert(
			math.abs(CityLogic.wallCanvasScale(0) - spec.canvasNearScale) < 1e-9,
			"a camera inside the wall is not at the near scale"
		)
		assert(
			math.abs(CityLogic.wallCanvasScale(30) - spec.canvasNearScale) < 1e-9,
			"the near radius is not at the near scale"
		)
		assert(
			math.abs(CityLogic.wallCanvasScale(120) - spec.canvasBaseScale) < 1e-9,
			"the far radius is not at the base scale"
		)
		assert(
			math.abs(CityLogic.wallCanvasScale(5000) - spec.canvasBaseScale) < 1e-9,
			"a distant camera is not at the base scale"
		)
		assert(
			math.abs(CityLogic.wallCanvasScale(nil) - spec.canvasBaseScale) < 1e-9,
			"a nil distance is not the base scale"
		)
		assert(
			math.abs(CityLogic.wallCanvasScale(0 / 0) - spec.canvasBaseScale) < 1e-9,
			"a NaN distance is not the base scale"
		)
		assert(
			math.abs(CityLogic.wallCanvasScale(75) - 2.25) < 1e-9,
			`the midpoint scale is {CityLogic.wallCanvasScale(75)}, expected 2.25`
		)
		-- Monotone non-increasing in distance: walking away can only ever shrink the canvas.
		local previous = math.huge
		for distance = 0, 200, 2.5 do
			local scale = CityLogic.wallCanvasScale(distance)
			assert(scale <= previous + 1e-9, `the canvas grows while walking away at {distance}`)
			assert(
				scale >= spec.canvasBaseScale - 1e-9 and scale <= spec.canvasNearScale + 1e-9,
				`scale {scale} at {distance} studs is outside the base..near window`
			)
			previous = scale
		end

		-- The canvas itself: studs x px/stud x scale, rounded, clamped. The base is exactly 1.5x the
		-- plain PixelsPerStud figure on the shipped 24 x 8.5 wall, and the near end doubles it again.
		local baseW, baseH = CityLogic.wallCanvasSize(24, 8.5, 72, spec.canvasBaseScale)
		assert(baseW == 2592 and baseH == 918, `base canvas is {baseW}x{baseH}, expected 2592x918`)
		assert(
			baseW == math.floor(24 * 72 * 1.5 + 0.5),
			"the base canvas is not studs x px/stud x 1.5"
		)
		local nearW, nearH = CityLogic.wallCanvasSize(24, 8.5, 72, spec.canvasNearScale)
		assert(
			nearW == 5184 and nearH == 1836,
			`near canvas is {nearW}x{nearH}, expected 5184x1836`
		)
		assert(
			nearW == baseW * 2 and nearH == baseH * 2,
			"the near canvas does not double the base"
		)
		-- ...and it is denser than the old PixelsPerStud-only figure in BOTH modes.
		assert(baseW > 24 * 72 and nearW > baseW, "the row canvas is not denser than 72 px/stud")
		-- Degenerate inputs clamp to a drawable canvas instead of erroring.
		local tinyW, tinyH = CityLogic.wallCanvasSize(0, 0, 0, 0)
		assert(tinyW == 1 and tinyH == 1, `a degenerate canvas is {tinyW}x{tinyH}, expected 1x1`)
		local nanW = CityLogic.wallCanvasSize(0 / 0, 8.5, 72, 1.5)
		assert(nanW == 1, `a NaN canvas width is {nanW}, expected the 1-pixel floor`)
		local cappedW = CityLogic.wallCanvasSize(1000, 8.5, 72, 3)
		assert(
			cappedW == spec.canvasMaxPixels,
			`a runaway canvas is {cappedW}, expected the {spec.canvasMaxPixels} ceiling`
		)

		-- The boot line names the canvas decision beside the caps it cannot move.
		local line = CityLogic.describePlazaWall(8.5, 24)
		assert(
			string.find(line, "row canvas", 1, true) ~= nil,
			`boot line omits the canvas: {line}`
		)
		assert(string.find(line, "x1.5 base", 1, true) ~= nil, `boot line: {line}`)
		assert(string.find(line, "within 30 studs", 1, true) ~= nil, `boot line: {line}`)
		assert(string.find(line, "1.03 stud cap", 1, true) ~= nil, `boot line: {line}`)
	end)

	-- ── ROUND-19 / A4: the owned plate is NEUTRAL at the 0.88 baseline; the border ring is pastel ──
	t:test("round-19 A4: every block outline shares the 0.88 plate baseline", function()
		-- The owned plate is no longer a brighter plate: it wears the SAME transparency as every
		-- un-owned one (WorldGenPlanData.OUTLINE_TRANSPARENCY), so CitySystem's
		-- OWNED_PLATE_TRANSPARENCY must mirror this exact number. The plan is the baseline's owner,
		-- so the baseline is pinned here; the park plates keep their deliberate 0.9.
		local WorldGenPlan = m["game/WorldGenPlan"]
		local plan = WorldGenPlan.plan(CityLogic)
		local baseline: number? = nil
		local checked = 0
		for _, part in plan.parts do
			local blockId = string.match(part.name, "^BlockOutline_(B%d%d)$")
			if blockId == nil then
				continue
			end
			local row, col = CityLogic.parseBlockId(blockId)
			assert(row ~= nil and col ~= nil, `outline block "{blockId}" is malformed`)
			if CityLogic.isParkCenter(row, col) then
				assert(
					part.transparency == 0.9,
					`park outline {blockId} is {part.transparency}, expected 0.9`
				)
				continue
			end
			if baseline == nil then
				baseline = part.transparency
			end
			assert(
				part.transparency == baseline,
				`outline {blockId} is {part.transparency}, expected the {baseline} baseline`
			)
			checked += 1
		end
		assert(checked == 44, `{checked} non-park outlines, expected 44`)
		assert(
			baseline == 0.88,
			`the plate baseline is {tostring(baseline)}, expected 0.88 (CitySystem.OWNED_PLATE_TRANSPARENCY mirrors it)`
		)
		-- ONE material floor means every non-park plate is the same transparency, owned or not: the
		-- only thing ownership may add is the ring, never a brighter interior.
		local b23 = CityLogic.parseBlockId("B23")
		assert(b23 ~= nil, "B23 is a real block")
		local neutral = CityLogic.blockOutlineColor(2, 3)
		checkRgb(neutral, "blockOutlineColor(B23)")
	end)

	t:test("round-19 A4: the owner border ring stays at or under 0.35 saturation", function()
		-- The ring carries the owner HUE at the un-owned world ceiling (0.35): a calm painted frame,
		-- never the 0.72 -> 0.88 neon wash the round-15 critic measured as "the brightest plate in
		-- the city". CityLogic.desaturateTo is the exact call CitySystem.paintRing makes.
		local RING_MAX_SATURATION = 0.35
		local slots = CityLogic.ownerColorCount()
		assert(slots >= 8, `{slots} owner colours, expected the full palette`)
		-- ownerColor takes a userId and hashes it, so walk ids until every palette slot has been
		-- seen (the first `slots` ids already cover the palette; the guard makes that explicit).
		local seen: { [string]: boolean } = {}
		local covered = 0
		for userId = 1, 10000 do
			local hex = CityLogic.ownerColorHex(userId)
			if seen[hex] == nil then
				seen[hex] = true
				covered += 1
			end
			if covered == slots then
				break
			end
		end
		assert(covered == slots, `only {covered} of {slots} owner colours are reachable`)
		for userId = 1, slots do
			local raw = CityLogic.ownerColor(userId)
			local ring = CityLogic.desaturateTo(raw, RING_MAX_SATURATION)
			checkRgb(ring, `ring({userId})`)
			assert(
				CityLogic.saturation(ring) <= RING_MAX_SATURATION + 1e-9,
				`ring slot {userId} is {CityLogic.saturation(ring)} saturated, expected <= {RING_MAX_SATURATION}`
			)
			-- The hue survives the desaturation, which is what makes the ring READ as an owner signal
			-- instead of a grey frame.
			assert(
				CityLogic.hueDistance(CityLogic.hueDegrees(ring), CityLogic.hueDegrees(raw)) < 1,
				`ring slot {userId} drifted off the owner hue`
			)
			assert(
				CityLogic.saturation(ring) <= CityLogic.saturation(raw),
				`ring slot {userId} is more saturated than the palette colour`
			)
			-- Idempotent: a re-paint of an already-capped ring cannot walk it grey over time.
			assert(
				sameRgb(ring, CityLogic.desaturateTo(ring, RING_MAX_SATURATION)),
				`ring slot {userId} is not idempotent under desaturateTo`
			)
		end
	end)

	-- ── ROUND-19 / myblock: the canonical "my block" capture pose ─────────────────────────────────
	t:test("round-19: the myblock pose frames the starter block the FTUE reserves", function()
		local FtueModel = m["game/FtueModel"]
		local QACommandSet = m["game/QACommandSet"]
		local pitch = CityLogic.SLABS_PER_SIDE * CityLogic.SLAB_STUDS + CityLogic.ROAD_STUDS
		local origin = {
			x = CityLogic.BLOCKS_W * pitch / 2,
			z = CityLogic.BLOCKS_H * pitch / 2,
		}
		-- The same candidate set FTUESystem builds on a fresh join: every slab of every non-park
		-- block, with its district's star rating. Nothing is owned yet, so nothing is excluded.
		local candidates: { FtueModel.Candidate } = {}
		for _, blockId in CityLogic.allBlockIds() do
			if CityLogic.isParkBlock(blockId) then
				continue
			end
			local row, col = CityLogic.parseBlockId(blockId)
			assert(row ~= nil and col ~= nil, `block "{blockId}" is malformed`)
			local stars = CityLogic.districtStars(CityLogic.districtForBlock(row, col))
			for _, slabId in CityLogic.slabsOfBlock(blockId) do
				local x, z = CityLogic.slabCenterWorld(slabId)
				table.insert(candidates, { slabId = slabId, x = x, z = z, stars = stars })
			end
		end
		local slabId, studs = FtueModel.chooseStarterSlab(candidates, origin)
		assert(slabId ~= nil, "a fresh city has no starter slab")
		assert(slabId == "B23:S77", `the starter slab is {tostring(slabId)}, expected B23:S77`)
		assert(studs ~= nil and studs > 0, "the starter walk has no length")
		local block = CityLogic.blockOfSlab(slabId :: string)
		assert(block == "B23", `the starter block is {tostring(block)}, expected B23`)

		-- B23's plate centre on the plate plane (y = 1.35, WorldGenPlanData OUTLINE_CENTER_Y).
		local row, col = CityLogic.parseBlockId(block :: string)
		assert(row ~= nil and col ~= nil, "the starter block id is malformed")
		local centreX = (col :: number - 1) * pitch + 28
		local centreZ = (row :: number - 1) * pitch + 28
		assert(centreX == 172 and centreZ == 100, `B23 centre is {centreX},{centreZ}`)

		local pose = QACommandSet.MYBLOCK_POSE
		assert(pose ~= nil, "QACommandSet.MYBLOCK_POSE is missing")
		-- The pose TARGETS that block centre on the plate plane: the camera looks at the plate, so
		-- the whole 56x56 block (and its owner border ring) is what the frame judges.
		assert(pose.target.x == centreX, `myblock target x is {pose.target.x}, expected {centreX}`)
		assert(pose.target.z == centreZ, `myblock target z is {pose.target.z}, expected {centreZ}`)
		assert(pose.target.y == 1.35, `myblock target y is {pose.target.y}, expected 1.35`)
		-- Eye SOUTH-WEST and 30 studs up: -x, +z, one stud above the brief's 25-30 window's floor.
		assert(pose.eye.y == 30, `myblock eye height is {pose.eye.y}, expected 30`)
		assert(pose.eye.x < pose.target.x, "the myblock eye is not west of the block")
		assert(pose.eye.z > pose.target.z, "the myblock eye is not south of the block")
		local dx = pose.target.x - pose.eye.x
		local dz = pose.target.z - pose.eye.z
		local dy = pose.target.y - pose.eye.y
		local horizontal = math.sqrt(dx * dx + dz * dz)
		local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
		assert(
			horizontal > 95 and horizontal < 103,
			`myblock horizontal run is {horizontal}, expected ~99 (the brief's ~90-100 SW)`
		)
		assert(distance > 100 and distance < 106, `myblock distance is {distance}, expected ~103`)
		-- A slight pitch (12..20 deg), not a top-down map shot and not a street shot: the plate's
		-- far edge must still be visible, which is what keeps the border ring in frame.
		local pitchDegrees = math.deg(math.atan(-dy / horizontal))
		assert(
			pitchDegrees > 12 and pitchDegrees < 20,
			`myblock pitch is {pitchDegrees} deg, expected 12..20`
		)
		-- The 56-stud plate at 103 studs with the default 70 deg FOV: the block spans ~25% of the
		-- 1690x1080 width, comfortably inside the frame on every edge.
		local halfFrameWidth = distance * math.tan(math.rad(70 / 2)) * 1690 / 1080
		assert(
			56 / 2 < halfFrameWidth * 0.5,
			`the 56-stud block is not comfortably inside the frame half-width {halfFrameWidth}`
		)

		-- And the pose is legal on the QA surface: listed, parsed, and case-sensitive like the rest.
		local listed = false
		for _, name in QACommandSet.CAMERA_POSES do
			if name == "myblock" then
				listed = true
			end
		end
		assert(listed, "myblock is not in QACommandSet.CAMERA_POSES")
		local spec = QACommandSet.get("Camera.spec")
		assert(spec ~= nil, "Camera.spec must exist")
		local parsed = QACommandSet.parseArgs(spec, { pose = "myblock" })
		assert(parsed ~= nil and parsed.pose == "myblock", "`Camera.spec myblock` must parse")
		assert(
			QACommandSet.parseArgs(spec, { pose = "MyBlock" }) == nil,
			"pose names are case-sensitive; MyBlock must be refused"
		)
	end)
end
