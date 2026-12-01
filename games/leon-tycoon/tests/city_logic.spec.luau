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
end
