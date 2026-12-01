--!strict
-- tests/world_gen_plan.spec.luau
-- Contract for src/shared/WorldGenPlan.luau: the deterministic city blockout (CORE-06,
-- GAME_SPEC §7). Counts 2,352 slabs + 16 roads + canal + 2 bridges + plaza pad + spawn +
-- 4,312 filler parts (2 per sellable slab) + 48 block outlines, pins slab placement to
-- CityLogic's grid, checks the district palette, the road/canal colours, the filler and outline
-- rules (park + plaza clearance), and proves the plan is deterministic.
--
-- Runs headless via `lune run tools/test.luau leon-tycoon`. WorldGen (the part-creating
-- engine half) has no spec on purpose: it needs Instances, so it is a Studio playtest.

type Rgb = { r: number, g: number, b: number }

type PartSpec = {
	name: string,
	x: number,
	y: number,
	z: number,
	sx: number,
	sy: number,
	sz: number,
	color: Rgb,
	material: string,
	tags: { string },
	transparency: number?,
}

type Plan = {
	parts: { PartSpec },
	meta: {
		slabCount: number,
		roadCount: number,
		fillerCount: number,
		outlineCount: number,
		total: number,
	},
}

return function(t, m)
	local CityLogic = m["game/CityLogic"]
	local WorldGenPlan = m["game/WorldGenPlan"]

	local plan: Plan = WorldGenPlan.plan(CityLogic)
	local parts = plan.parts

	local function hasTag(part: PartSpec, tag: string): boolean
		for _, value in part.tags do
			if value == tag then
				return true
			end
		end
		return false
	end

	local function tagged(tag: string): { PartSpec }
		local out: { PartSpec } = {}
		for _, part in parts do
			if hasTag(part, tag) then
				table.insert(out, part)
			end
		end
		return out
	end

	local function findByTag(tag: string): PartSpec?
		for _, part in parts do
			if hasTag(part, tag) then
				return part
			end
		end
		return nil
	end

	local function isRgb(color: Rgb, r: number, g: number, b: number): boolean
		return color.r == r and color.g == g and color.b == b
	end

	-- One line per part: name already encodes identity (slab id / RoadH_0 / Bridge4 ...).
	local function signature(part: PartSpec): string
		return table.concat({
			part.name,
			tostring(part.x),
			tostring(part.y),
			tostring(part.z),
			tostring(part.sx),
			tostring(part.sy),
			tostring(part.sz),
			tostring(part.color.r),
			tostring(part.color.g),
			tostring(part.color.b),
			part.material,
			table.concat(part.tags, ","),
			tostring(part.transparency),
		}, "|")
	end

	-- 48 blocks x 49 slabs; the 2x2 central park (rows 3-4, cols 4-5) stays green and empty.
	local function isParkBlock(row: number, col: number): boolean
		return row >= 3 and row <= 4 and col >= 4 and col <= 5
	end

	t:test("meta counts the whole blockout: 2352 slabs, 16 roads, 6733 parts", function()
		assert(plan.meta.slabCount == 2352, `slabCount is {plan.meta.slabCount}, expected 2352`)
		assert(plan.meta.roadCount == 16, `roadCount is {plan.meta.roadCount}, expected 16`)
		-- 44 sellable blocks x 49 slabs x 2 parts (body + roof).
		assert(
			plan.meta.fillerCount == 4312,
			`fillerCount is {plan.meta.fillerCount}, expected 4312`
		)
		assert(
			plan.meta.outlineCount == 48,
			`outlineCount is {plan.meta.outlineCount}, expected 48`
		)
		assert(plan.meta.total == 6733, `total is {plan.meta.total}, expected 6733`)
		assert(#parts == plan.meta.total, `{plan.meta.total} in meta, {#parts} parts in the list`)
		assert(#tagged("Slab") == plan.meta.slabCount, "Slab-tagged parts disagree with meta")
		assert(#tagged("Road") == plan.meta.roadCount, "Road-tagged parts disagree with meta")
		assert(#tagged("Filler") == plan.meta.fillerCount, "Filler-tagged parts disagree with meta")
		assert(
			#tagged("BlockOutline") == plan.meta.outlineCount,
			"BlockOutline-tagged parts disagree with meta"
		)
		assert(
			#parts == 2352 + 16 + 1 + 2 + 1 + 1 + 4312 + 48,
			`expected slabs + roads + canal + bridges + pad + spawn + fillers + outlines, got {#parts}`
		)
	end)

	t:test("every sellable slab carries one 7x(8..20)x7 filler plus a roof", function()
		local fillers = tagged("Filler")
		assert(#fillers == plan.meta.fillerCount, "filler parts disagree with meta")

		local bodies: { [string]: PartSpec } = {}
		local roofs: { [string]: PartSpec } = {}
		for _, filler in fillers do
			local bodyId = string.match(filler.name, "^Filler_(B%d%d:S%d%d)$")
			local roofId = string.match(filler.name, "^Filler_(B%d%d:S%d%d)_Roof$")
			if bodyId ~= nil then
				bodies[bodyId] = filler
			elseif roofId ~= nil then
				roofs[roofId] = filler
			else
				assert(false, `filler part "{filler.name}" is not Filler_<slabId>[_Roof]`)
			end
		end

		local bodyCount = 0
		for slabId, body in bodies do
			bodyCount += 1
			local roof = roofs[slabId]
			assert(roof ~= nil, `filler {slabId} has a body but no roof`)
			assert(
				body.sx == 7 and body.sz == 7,
				`filler {slabId} footprint is {body.sx}x{body.sz}, expected 7x7`
			)
			assert(
				body.sy >= 8 and body.sy <= 20,
				`filler {slabId} height is {body.sy}, expected 8..20`
			)
			-- Body stands on the slab top (y = 1) and is centred on its slab.
			local slabX, slabZ = CityLogic.slabCenterWorld(slabId)
			assert(
				body.x == slabX and body.z == slabZ,
				`filler {slabId} is not centred on its slab`
			)
			assert(
				math.abs(body.y - (1 + body.sy / 2)) < 1e-9,
				`filler {slabId} is not standing on the slab top`
			)
			assert(
				roof.sx == 7.4 and roof.sy == 0.5 and roof.sz == 7.4,
				`filler roof of {slabId} is {roof.sx}x{roof.sy}x{roof.sz}, expected 7.4x0.5x7.4`
			)
			assert(roof.y > body.y, `filler roof of {slabId} is not above its body`)
		end
		assert(bodyCount == #fillers / 2, `{bodyCount} bodies for {#fillers} filler parts`)

		-- Every non-park slab got one: 44 blocks x 49 slabs.
		assert(bodyCount == 2156, `{bodyCount} filler buildings, expected 2156`)
		assert(
			plan.meta.fillerCount > 2200,
			`fillerCount is {plan.meta.fillerCount}, expected more than 2200 filler parts`
		)

		for slabId in bodies do
			local row, col = CityLogic.parseSlabId(slabId)
			assert(row ~= nil and col ~= nil, `filler "{slabId}" is not a slab id`)
			assert(not isParkBlock(row, col), `park slab "{slabId}" has a filler building`)
		end
	end)

	t:test("fillers keep the central plaza clear (20 studs around 280, 208)", function()
		for _, filler in tagged("Filler") do
			local dx = filler.x - 280
			local dz = filler.z - 208
			local distance = math.sqrt(dx * dx + dz * dz)
			assert(
				distance >= 20,
				`filler "{filler.name}" is {distance} studs from the plaza centre, expected >= 20`
			)
		end
		-- Sanity: the fillers really do surround the centre (the 2x2 park keeps it clear, so the
		-- nearest building is a few slabs out, not the whole city away).
		local nearest = math.huge
		for _, filler in tagged("Filler") do
			nearest = math.min(nearest, math.sqrt((filler.x - 280) ^ 2 + (filler.z - 208) ^ 2))
		end
		assert(nearest < 120, `the nearest filler is {nearest} studs out: the city centre is bare`)
	end)

	t:test("filler heights and roof colours vary per slab but are stable", function()
		local heights: { [number]: boolean } = {}
		local roofColours: { [number]: number } = {}
		for _, filler in tagged("Filler") do
			if string.find(filler.name, "_Roof$") == nil then
				heights[filler.sy] = true
			else
				local key = filler.color.r * 65536 + filler.color.g * 256 + filler.color.b
				roofColours[key] = (roofColours[key] or 0) + 1
			end
		end
		local distinctHeights = 0
		for _ in heights do
			distinctHeights += 1
		end
		assert(
			distinctHeights >= 8,
			`fillers only use {distinctHeights} distinct heights, expected a varied skyline`
		)

		-- Roofs alternate between the two palette colours by seed, so both must be present.
		local slateKey = 74 * 65536 + 85 * 256 + 104
		local brickKey = 181 * 65536 + 72 * 256 + 47
		local slate = roofColours[slateKey] or 0
		local brick = roofColours[brickKey] or 0
		assert(slate > 0 and brick > 0, `roofs: {slate} slate, {brick} brick, expected both`)
		assert(
			slate + brick == 2156,
			`{slate + brick} roofs use the palette colours, expected 2156`
		)
	end)

	t:test("one transparent neon block outline per block, tinted by district stars", function()
		local outlines = tagged("BlockOutline")
		assert(#outlines == 48, `{#outlines} outlines, expected 48`)
		local starColors: { [number]: { r: number, g: number, b: number } } = {
			[1] = { r = 46, g = 139, b = 139 }, -- teal #2E8B8B
			[2] = { r = 217, g = 164, b = 65 }, -- yellow #D9A441
			[3] = { r = 90, g = 143, b = 76 }, -- green #5A8F4C
			[4] = { r = 139, g = 75, b = 139 }, -- purple #8B4B8B
			[5] = { r = 181, g = 72, b = 47 }, -- red #B5482F
		}
		local seen: { [string]: boolean } = {}
		for _, outline in outlines do
			local blockId = string.match(outline.name, "^BlockOutline_(B%d%d)$")
			assert(blockId ~= nil, `outline "{outline.name}" is not BlockOutline_<blockId>`)
			assert(not seen[blockId], `block {blockId} has two outlines`)
			seen[blockId] = true

			local row, col = CityLogic.parseBlockId(blockId)
			assert(row ~= nil and col ~= nil, `outline block "{blockId}" is malformed`)
			local data = CityLogic.districtData(CityLogic.districtForBlock(row, col))
			assert(data ~= nil, `no district data for block {blockId}`)
			local want = starColors[data.stars]
			assert(want ~= nil, `no star colour for {data.stars} stars`)
			assert(
				isRgb(outline.color, want.r, want.g, want.b),
				`outline {blockId} is ({outline.color.r}, {outline.color.g}, {outline.color.b}), expected the {data.stars}-star tint`
			)

			assert(
				outline.sx == 56 and outline.sy == 0.15 and outline.sz == 56,
				`outline {blockId} is {outline.sx}x{outline.sy}x{outline.sz}, expected 56x0.15x56`
			)
			assert(outline.y == 2.2, `outline {blockId} sits at y {outline.y}, expected 2.2`)
			-- Block centre: block origin + half a block (56 / 2).
			assert(
				outline.x == (col - 1) * 72 + 28 and outline.z == (row - 1) * 72 + 28,
				`outline {blockId} is not centred on its block`
			)
			assert(
				outline.material == "Neon",
				`outline {blockId} is {outline.material}, expected Neon`
			)
			assert(
				outline.transparency == 0.75,
				`outline {blockId} transparency is {outline.transparency}, expected 0.75`
			)
		end
		for _, blockId in CityLogic.allBlockIds() do
			assert(seen[blockId], `block {blockId} has no outline`)
		end
	end)

	t:test("the slab run starts with B11:S11 at (4, 0.5, 4), 8x1x8", function()
		local first = parts[1]
		assert(first ~= nil, "the plan is empty")
		assert(first.name == "B11:S11", `first part is {first.name}, expected B11:S11`)
		assert(hasTag(first, "Slab"), "the first part is not tagged Slab")
		assert(
			first.x == 4 and first.y == 0.5 and first.z == 4,
			`first slab at ({first.x}, {first.y}, {first.z}), expected (4, 0.5, 4)`
		)
		assert(
			first.sx == 8 and first.sy == 1 and first.sz == 8,
			`first slab is {first.sx}x{first.sy}x{first.sz}, expected 8x1x8`
		)
		local worldX, worldZ = CityLogic.slabCenterWorld("B11:S11")
		assert(
			first.x == worldX and first.z == worldZ,
			"the plan disagrees with CityLogic on B11:S11"
		)
	end)

	t:test("the slab run ends with B68:S77 at (556, 0.5, 412)", function()
		local last = parts[plan.meta.slabCount]
		assert(last.name == "B68:S77", `last slab is {last.name}, expected B68:S77`)
		-- col 8 starts at (8-1)*72 = 504, slab x = 7 adds (7-1)*8 = 48, centre adds 4 -> 556.
		-- row 6 starts at (6-1)*72 = 360, slab y = 7 adds 48, centre adds 4 -> 412.
		local worldX, worldZ = CityLogic.slabCenterWorld("B68:S77")
		assert(worldX == 556 and worldZ == 412, `CityLogic puts B68:S77 at ({worldX}, {worldZ})`)
		assert(
			last.x == 556 and last.y == 0.5 and last.z == 412,
			`last slab at ({last.x}, {last.y}, {last.z}), expected (556, 0.5, 412)`
		)
	end)

	t:test("every part is a positive-size box", function()
		for index, part in parts do
			assert(
				part.sx > 0 and part.sy > 0 and part.sz > 0,
				`part {index} ({part.name}) has a non-positive size`
			)
			assert(part.name ~= "", `part {index} has no name`)
			assert(#part.tags >= 1, `part {index} ({part.name}) has no tags`)
			assert(part.material ~= "", `part {index} ({part.name}) has no material`)
			assert(
				part.color.r >= 0
					and part.color.r <= 255
					and part.color.g >= 0
					and part.color.g <= 255
					and part.color.b >= 0
					and part.color.b <= 255,
				`part {index} ({part.name}) has an out-of-range colour`
			)
		end
	end)

	t:test("slab colours follow the district palette from GAME_SPEC §7", function()
		local expected: { [string]: { r: number, g: number, b: number } } = {
			Docks = { r = 242, g = 232, b = 213 }, -- cream #F2E8D5
			OldTown = { r = 181, g = 72, b = 47 }, -- brick #B5482F
			Midtown = { r = 242, g = 232, b = 213 }, -- cream #F2E8D5
			Uptown = { r = 74, g = 85, b = 104 }, -- slate #4A5568
			Parkside = { r = 90, g = 143, b = 76 }, -- park green #5A8F4C
		}
		local counts: { [string]: number } = {}
		for _, slab in tagged("Slab") do
			local row, col = CityLogic.parseSlabId(slab.name)
			assert(row ~= nil and col ~= nil, `slab part "{slab.name}" is not a slab id`)
			local district = CityLogic.districtForBlock(row, col)
			local want = expected[district]
			assert(want ~= nil, `slab "{slab.name}" is in unknown district "{district}"`)
			assert(
				isRgb(slab.color, want.r, want.g, want.b),
				`{district} slab "{slab.name}" is ({slab.color.r}, {slab.color.g}, {slab.color.b}), expected ({want.r}, {want.g}, {want.b})`
			)
			if district == "Parkside" then
				assert(
					slab.material == "Grass",
					`park slab "{slab.name}" is {slab.material}, expected Grass`
				)
			else
				assert(
					slab.material == "Concrete",
					`slab "{slab.name}" is {slab.material}, expected Concrete`
				)
			end
			counts[district] = (counts[district] or 0) + 1
		end
		-- 49 slabs per block: Docks 8, Old Town 12, Midtown 12, Uptown 10, Parkside 6.
		local expectedCounts: { [string]: number } = {
			Docks = 392,
			OldTown = 588,
			Midtown = 588,
			Uptown = 490,
			Parkside = 294,
		}
		for district, want in expectedCounts do
			local got = counts[district] or 0
			assert(got == want, `{district} has {got} slabs, expected {want}`)
		end
	end)

	t:test("roads are 16 asphalt strips per block boundary", function()
		local roads = tagged("Road")
		assert(#roads == 16, `{#roads} road parts, expected 16`)
		local seen: { [string]: boolean } = {}
		for _, road in roads do
			assert(
				isRgb(road.color, 58, 63, 70),
				`road "{road.name}" is ({road.color.r}, {road.color.g}, {road.color.b}), expected asphalt (58, 63, 70)`
			)
			assert(road.y == 0.25 and road.sy == 1, `road "{road.name}" is not a 1-stud street`)
			assert(not seen[road.name], `road "{road.name}" is duplicated`)
			seen[road.name] = true
		end
		for row = 0, 6 do
			assert(seen[`RoadH_{row}`], `missing east-west road RoadH_{row}`)
		end
		for col = 0, 8 do
			assert(seen[`RoadV_{col}`], `missing north-south road RoadV_{col}`)
		end
	end)

	t:test("one teal canal with two bridges east of the city", function()
		local canal = findByTag("Canal")
		assert(canal ~= nil, "no part is tagged Canal")
		assert(canal.name == "Canal", `canal part is named {canal.name}`)
		assert(
			isRgb(canal.color, 46, 139, 139),
			`canal is ({canal.color.r}, {canal.color.g}, {canal.color.b}), expected teal (46, 139, 139)`
		)
		assert(canal.x > 560, `canal centre x is {canal.x}, expected east of the 560-stud city`)

		local bridges = tagged("Bridge")
		assert(#bridges == 2, `{#bridges} bridges, expected 2`)
		assert(bridges[1].name == "Bridge1", `first bridge is {bridges[1].name}, expected Bridge1`)
		assert(bridges[2].name == "Bridge4", `second bridge is {bridges[2].name}, expected Bridge4`)
		for _, bridge in bridges do
			assert(bridge.x == canal.x, `bridge "{bridge.name}" does not cross the canal centre`)
		end
	end)

	t:test("a plaza pad and spawn share the city centre", function()
		local spawn: PartSpec? = nil
		local pad: PartSpec? = nil
		for _, part in tagged("PlazaSpawn") do
			if part.name == "SpawnLocation" then
				spawn = part
			elseif part.name == "PlazaPad" then
				pad = part
			end
		end
		assert(spawn ~= nil, "no SpawnLocation part is tagged PlazaSpawn")
		assert(pad ~= nil, "no PlazaPad part is tagged PlazaSpawn")
		assert(spawn.sx == 12 and spawn.sz == 12, `spawn is {spawn.sx}x{spawn.sz}, expected 12x12`)
		assert(pad.sx == 24 and pad.sz == 24, `plaza pad is {pad.sx}x{pad.sz}, expected 24x24`)
		-- City span x 560 -> centre 280; span z 416 -> centre 208 (8 blocks wide, 6 tall).
		assert(
			spawn.x == 280 and spawn.z == 208,
			`spawn at ({spawn.x}, {spawn.z}), expected (280, 208)`
		)

		assert(
			isRgb(pad.color, 217, 164, 65),
			`plaza pad is ({pad.color.r}, {pad.color.g}, {pad.color.b}), expected brass (217, 164, 65)`
		)
		assert(pad.x == spawn.x and pad.z == spawn.z, "spawn is not on the plaza pad")
		assert(spawn.y > pad.y, "spawn does not sit above the plaza pad")
	end)

	t:test("the plan is deterministic: two calls give identical parts", function()
		local again: Plan = WorldGenPlan.plan(CityLogic)
		assert(
			#again.parts == #parts,
			`{#again.parts} parts on the second call, {#parts} on the first`
		)
		for index = 1, #parts do
			assert(
				signature(again.parts[index]) == signature(parts[index]),
				`part {index} differs between calls`
			)
		end
		assert(
			again.meta.slabCount == plan.meta.slabCount
				and again.meta.roadCount == plan.meta.roadCount
				and again.meta.total == plan.meta.total,
			"meta differs between calls"
		)
	end)
end
