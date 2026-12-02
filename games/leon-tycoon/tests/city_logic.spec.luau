--!strict
-- tests/city_logic.spec.luau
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
end
