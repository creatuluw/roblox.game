--!strict
-- tests/world_gen_plan.spec.luau
-- Contract for src/shared/WorldGenPlan.luau: the deterministic city blockout (CORE-06 / LTY-26,
-- GAME_SPEC §7) AFTER the plots-first revision (design/DECISIONS.md 2026-12-01b) AND the round-03
-- aerial pass (per-slab roof dressing, a skyline that clears the roofline, a real clock face, and a
-- horizon ring that stops the city reading as a board game on a teal void).
--
-- What this pins:
--   * the part census and the budget: 7,121 parts without a kit source and ~15,900 with a real
--     BuildingKit plan on every ambience slab and every quadrant landmark (the live game's rung of
--     WorldGen's kit ladder), against the 18,000-part ceiling raised in round-03;
--   * round-03 AERIAL READ: every ambience shop wears one of three roof families (slate cap /
--     terracotta shingle crown / dark tar-gravel deck) plus a 2-4-part cluster (AC unit, chimney,
--     parapet lip, water tank, vent) and a skylight on every third roof, and its roof/footprint is
--     yawed ±15° off the street
--     grid by a per-slab hash — the checkerboard of identical boxes is gone;
--   * round-03 SKYLINE: all five landmarks clear the 8..20-stud roofline by 20+ studs (44..56), a
--     squat kit tower is refused rather than shrunk into the skyline, and the OldTown tower carries
--     a real clock face on each side (black ring, 4-stud white dial, two black hands);
--   * round-03 CONTEXT: a 32-part hill/tree-line horizon ring 1,200-1,600 studs out and 14 sand/clay
--     rims along both canal banks;
--   * ~90% of the sellable slabs are EMPTY PLOTS: district paving, a district kerb grid, one
--     small brass, non-glowing for-sale plate at the road corner (tag ForSaleSign, Plot tag on
--     the slab itself);
--   * ~10% carry one permanent NPC AMBIENCE shop per slab, spread by district quota, never in the
--     2x2 park, never in the spawn ring, never beside a landmark and never a run of three;
--   * five LANDMARKS: one 35+ stud tower per city quadrant plus the slender OldTown clock tower;
--   * ownership CARPET strips in the road along all four block edges, district-tinted, tagged
--     OwnerCarpet with a blockId attribute, and 96 street names lying flat on the south and east
--     strips (the round-01 kerbside posts are gone);
--   * block outlines sunk to a map hint, and the V2 streetscape (paint, park, docks, station)
--     unchanged;
--   * both injected sources (fillerSpec boxes, planFor kit buildings) are optional and hostile-
--     proof: the city always builds, falling back to this module's own seeded boxes.
--
-- Runs headless via `lune run tools/test.luau leon-tycoon`. WorldGen (the engine half) needs
-- Instances, so it is covered by the Studio playtest, not here.

type Rgb = { r: number, g: number, b: number }

type LabelSpec = {
	text: string,
	pixelsPerStud: number?,
	face: string?,
	ink: Rgb?,
}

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
	collide: boolean?,
	shape: string?,
	ry: number?,
	rx: number?,
	rz: number?,
	label: LabelSpec?,
	attributes: { [string]: string }?,
}

type PlanMeta = {
	slabCount: number,
	roadCount: number,
	plotCount: number,
	plotPartCount: number,
	kerbCount: number,
	ambienceCount: number,
	ambiencePartCount: number,
	ambienceKitCount: number,
	ambienceFallbackCount: number,
	landmarkCount: number,
	landmarkPartCount: number,
	landmarkKitCount: number,
	carpetCount: number,
	carpetLabelCount: number,
	outlineCount: number,
	markingCount: number,
	dashCount: number,
	crosswalkCount: number,
	signCount: number,
	parkPartCount: number,
	treeCount: number,
	benchCount: number,
	dockCount: number,
	roofDetailCount: number,
	roofCapCount: number,
	roofClusterCount: number,
	roofSlateCount: number,
	roofShingleCount: number,
	roofTarCount: number,
	roofYawCount: number,
	horizonCount: number,
	shorelineCount: number,
	total: number,
}

type Plan = {
	parts: { PartSpec },
	meta: PlanMeta,
}

type KitPart = {
	name: string,
	x: number,
	y: number,
	z: number,
	sx: number,
	sy: number,
	sz: number,
	color: Rgb,
	material: string,
	shape: string?,
	ry: number?,
	transparency: number?,
	collide: boolean?,
}

return function(t, m)
	local CityLogic = m["game/CityLogic"]
	local WorldGenPlan = m["game/WorldGenPlan"]
	local BuildingKit = m["game/BuildingKit"]

	-- The default plan: no injected sources, so every ambience shop and landmark falls back to the
	-- module's own seeded box (the "no BuildingKit at all" server).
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

	-- One line per part: name already encodes identity (slab id / PlotKerb_B11_Z1 / ...). Every
	-- field a downstream Instance cares about is in here, so determinism covers the whole spec.
	local function signature(part: PartSpec): string
		local attributes = {}
		if part.attributes ~= nil then
			for key, value in part.attributes do
				table.insert(attributes, `{key}={value}`)
			end
			table.sort(attributes)
		end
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
			tostring(part.collide),
			tostring(part.shape),
			tostring(part.ry),
			tostring(part.rx),
			tostring(part.rz),
			if part.label ~= nil then part.label.text else "-",
			if part.label ~= nil then tostring(part.label.face) else "-",
			table.concat(attributes, ","),
		}, "|")
	end

	-- 48 blocks x 49 slabs; the 2x2 central park (rows 3-4, cols 4-5) stays green and empty.
	local function isParkBlock(row: number, col: number): boolean
		return row >= 3 and row <= 4 and col >= 4 and col <= 5
	end

	-- Junction centres sit at (n * 72 - 8) on both axes; the nearest one to a coordinate is
	-- found by rounding, which is how the carriageway/junction assertions below stay readable.
	local function nearestJunction(value: number): number
		return math.floor((value + 8) / 72 + 0.5) * 72 - 8
	end

	-- Every sellable slab: non-park blocks, minus the slabs under the 20-stud plaza clearance.
	-- 2,352 - 196 park slabs = 2,156 candidates. The composition splits all of them.
	local function sellableSlabs(): { string }
		local out: { string } = {}
		for _, block in CityLogic.allBlockIds() do
			local row, col = CityLogic.parseBlockId(block)
			if row ~= nil and col ~= nil and not isParkBlock(row, col) then
				for _, slab in CityLogic.slabsOfBlock(block) do
					local x, z = CityLogic.slabCenterWorld(slab)
					local dx = x - 280
					local dz = z - 208
					if dx * dx + dz * dz >= 20 * 20 then
						table.insert(out, slab)
					end
				end
			end
		end
		return out
	end

	-- The slab a part belongs to ("Filler_B11:S22_Amb_3_Body" -> "B11:S22"), when it has one.
	local function slabOf(part: PartSpec): string?
		return string.match(part.name, "^Filler_(B%d%d:S%d%d)_")
	end

	-- World-space half extents of a part's footprint under ANY yaw (round-03 turns ambience roofs by
	-- ±15°, so the old 90-degree-only shortcut is not enough): the axis-aligned box around a rotated
	-- rectangle is (sx·|cos| + sz·|sin|, sx·|sin| + sz·|cos|).
	local function halfExtents(part: PartSpec): (number, number)
		local radians = math.rad(part.ry or 0)
		local cos = math.abs(math.cos(radians))
		local sin = math.abs(math.sin(radians))
		return (part.sx * cos + part.sz * sin) / 2, (part.sx * sin + part.sz * cos) / 2
	end

	-- True when the part sticks out of its 8x8 slab (the kit's footprint invariant).
	local function insideSlab(part: PartSpec, slabId: string): boolean
		local centerX, centerZ = CityLogic.slabCenterWorld(slabId)
		local halfX, halfZ = halfExtents(part)
		return math.abs(part.x - centerX) + halfX <= 4 + 1e-6
			and math.abs(part.z - centerZ) + halfZ <= 4 + 1e-6
	end

	local function countOf(set: { [string]: boolean }): number
		local total = 0
		for _ in set do
			total += 1
		end
		return total
	end

	local SLAB_LIMIT = 60 -- the plan's skyline ceiling (a 48-stud Hotel + its roof crown)

	t:test("census: 7121 parts, 1935 plots, 216 shops, 5 landmarks, 96 street names", function()
		assert(plan.meta.slabCount == 2352, `slabCount is {plan.meta.slabCount}, expected 2352`)
		assert(plan.meta.roadCount == 16, `roadCount is {plan.meta.roadCount}, expected 16`)
		assert(plan.meta.plotCount == 1935, `plotCount is {plan.meta.plotCount}, expected 1935`)
		assert(
			plan.meta.plotPartCount == plan.meta.plotCount,
			"every plot needs exactly one for-sale plate"
		)
		assert(plan.meta.kerbCount == 528, `kerbCount is {plan.meta.kerbCount}, expected 528`)
		assert(
			plan.meta.ambienceCount == 216,
			`ambienceCount is {plan.meta.ambienceCount}, expected 216`
		)
		assert(
			plan.meta.landmarkCount == 5,
			`landmarkCount is {plan.meta.landmarkCount}, expected 5`
		)
		assert(plan.meta.carpetCount == 192, `carpetCount is {plan.meta.carpetCount}, expected 192`)
		assert(
			plan.meta.carpetLabelCount == 96,
			`carpetLabelCount is {plan.meta.carpetLabelCount}, expected 96`
		)
		assert(plan.meta.signCount == 96, `signCount is {plan.meta.signCount}, expected 96`)
		assert(
			plan.meta.outlineCount == 48,
			`outlineCount is {plan.meta.outlineCount}, expected 48`
		)
		assert(plan.meta.dashCount == 218, `dashCount is {plan.meta.dashCount}, expected 218`)
		assert(
			plan.meta.crosswalkCount == 408,
			`crosswalkCount is {plan.meta.crosswalkCount}, expected 408`
		)
		assert(
			plan.meta.markingCount == plan.meta.dashCount + plan.meta.crosswalkCount,
			"markingCount is not dashes + crosswalk bars"
		)
		assert(plan.meta.treeCount == 20, `treeCount is {plan.meta.treeCount}, expected 20`)
		assert(plan.meta.benchCount == 12, `benchCount is {plan.meta.benchCount}, expected 12`)
		assert(
			plan.meta.parkPartCount == plan.meta.treeCount * 3 + plan.meta.benchCount * 4,
			"parkPartCount disagrees with 3 parts per tree + 4 per bench"
		)
		assert(plan.meta.dockCount == 33, `dockCount is {plan.meta.dockCount}, expected 33`)
		-- Round-03 aerial pass: one roof cap + a 2-4-part cluster per ambience shop (935 parts),
		-- five 44+ stud landmarks (39 parts), the 32-part horizon ring and the 14 canal rims.
		assert(plan.meta.roofCapCount == 216, `roofCapCount is {plan.meta.roofCapCount}`)
		assert(plan.meta.roofCapCount == plan.meta.ambienceCount, "every shop needs one roof cap")
		assert(
			plan.meta.roofDetailCount == plan.meta.roofCapCount + plan.meta.roofClusterCount,
			"roofDetailCount is not caps + cluster parts"
		)
		assert(
			plan.meta.roofClusterCount >= plan.meta.ambienceCount * 2,
			"every roof cluster needs at least two parts"
		)
		assert(
			plan.meta.roofSlateCount + plan.meta.roofShingleCount + plan.meta.roofTarCount
				== plan.meta.ambienceCount,
			"the three roof families do not add up to the ambience shops"
		)
		assert(
			plan.meta.horizonCount == 32,
			`horizonCount is {plan.meta.horizonCount}, expected 32`
		)
		assert(
			plan.meta.shorelineCount == 14,
			`shorelineCount is {plan.meta.shorelineCount}, expected 14`
		)
		assert(plan.meta.total == 7121, `total is {plan.meta.total}, expected 7121`)
		assert(#parts == plan.meta.total, `{plan.meta.total} in meta, {#parts} parts in the list`)

		-- The filler carpet is gone: no part may be tagged Filler any more.
		assert(#tagged("Filler") == 0, "the old filler pass still runs")
		-- Every tag agrees with meta, so no builder can drift out of the counters.
		assert(#tagged("Slab") == plan.meta.slabCount, "Slab-tagged parts disagree with meta")
		assert(#tagged("Road") == plan.meta.roadCount, "Road-tagged parts disagree with meta")
		assert(
			#tagged("ForSaleSign") == plan.meta.plotPartCount,
			"for-sale plates disagree with meta"
		)
		assert(#tagged("PlotKerb") == plan.meta.kerbCount, "kerb strips disagree with meta")
		assert(
			#tagged("Ambience") == plan.meta.ambiencePartCount,
			"ambience parts disagree with meta"
		)
		assert(
			#tagged("Landmark") == plan.meta.landmarkPartCount,
			"landmark parts disagree with meta"
		)
		assert(#tagged("OwnerCarpet") == plan.meta.carpetCount, "carpet strips disagree with meta")
		assert(
			#tagged("StreetSign") == plan.meta.signCount,
			"labelled strips disagree with signCount"
		)
		assert(
			#tagged("BlockOutline") == plan.meta.outlineCount,
			"BlockOutline-tagged parts disagree with meta"
		)
		assert(
			#tagged("RoadMarking") == plan.meta.markingCount,
			"RoadMarking-tagged parts disagree with the marking count"
		)
		assert(#tagged("ParkTree") == plan.meta.treeCount * 3, "each tree is 3 parts")
		assert(#tagged("ParkBench") == plan.meta.benchCount * 4, "each bench is 4 parts")
		assert(#tagged("Pier") == 15, "three piers of three planks + two mooring posts")
		assert(
			#tagged("Horizon") == plan.meta.horizonCount,
			"Horizon-tagged parts disagree with meta"
		)
		assert(
			#tagged("Shoreline") == plan.meta.shorelineCount,
			"Shoreline-tagged parts disagree with meta"
		)
		assert(#tagged("RailStation") == 18, "rail station parts disagree with dockCount")

		-- The plot city (7,121 parts) is still far below the 18,000 ceiling in WorldGen.luau's header,
		-- even with the round-03 roof dressing and the horizon ring.
		assert(#parts <= 8000, `the plot city costs {#parts} parts, over the 8000-part ceiling`)
	end)

	t:test("composition: ~90% plots / ~10% shops / 5 landmarks over every sellable slab", function()
		local sellable = sellableSlabs()
		assert(#sellable == 2156, `{#sellable} sellable slabs, expected 2156`)
		local counted = plan.meta.plotCount + plan.meta.ambienceCount + plan.meta.landmarkCount
		assert(counted == #sellable, `{counted} classified slabs for {#sellable} sellable slabs`)

		local plotShare = plan.meta.plotCount / #sellable
		assert(
			plotShare >= 0.85 and plotShare <= 0.93,
			`plots are {math.floor(plotShare * 1000) / 10}% of the sellable slabs, expected ~90%`
		)

		-- Slabs are exclusive: no slab may be a plot, an ambience shop and a landmark at once.
		local plotSlabs: { [string]: boolean } = {}
		for _, slab in tagged("Plot") do
			if not hasTag(slab, "ForSaleSign") then
				assert(slabOf(slab) == nil, `plot slab part "{slab.name}" is Filler-named`)
				assert(not plotSlabs[slab.name], `slab {slab.name} is tagged Plot twice`)
				plotSlabs[slab.name] = true
			end
		end
		assert(countOf(plotSlabs) == plan.meta.plotCount, "the Plot tag misses plot slabs")

		local ambienceSlabs: { [string]: boolean } = {}
		local landmarkSlabs: { [string]: boolean } = {}
		for _, part in tagged("Ambience") do
			local slab = slabOf(part)
			assert(slab ~= nil, `ambience part "{part.name}" carries no slab id`)
			ambienceSlabs[slab] = true
		end
		for _, part in tagged("Landmark") do
			local slab = slabOf(part)
			assert(slab ~= nil, `landmark part "{part.name}" carries no slab id`)
			landmarkSlabs[slab] = true
		end
		assert(countOf(ambienceSlabs) == plan.meta.ambienceCount, "ambience slab count drifted")
		assert(countOf(landmarkSlabs) == plan.meta.landmarkCount, "landmark slab count drifted")
		for slab in ambienceSlabs do
			assert(not plotSlabs[slab], `{slab} is both a plot and an ambience shop`)
			assert(not landmarkSlabs[slab], `{slab} is both a landmark and an ambience shop`)
		end
		for slab in landmarkSlabs do
			assert(not plotSlabs[slab], `{slab} is both a plot and a landmark`)
		end

		-- Spread: every district gets its 10% share, so no district is a shop desert.
		local ambiencePerDistrict: { [string]: number } = {}
		for slab in ambienceSlabs do
			local row, col = CityLogic.parseSlabId(slab)
			assert(row ~= nil and col ~= nil, `{slab} is not a slab id`)
			assert(not isParkBlock(row, col), `ambience shop {slab} sits in the protected park`)
			local district = CityLogic.districtForBlock(row, col)
			ambiencePerDistrict[district] = (ambiencePerDistrict[district] or 0) + 1
		end
		local districtBlocks: { [string]: number } = {
			Docks = 8,
			OldTown = 12,
			Midtown = 12,
			Uptown = 10,
			Parkside = 6,
		}
		for district, blocks in districtBlocks do
			local got = ambiencePerDistrict[district] or 0
			assert(got > 0, `district {district} (${blocks} blocks) has no ambience shops`)
			if district ~= "Parkside" then
				-- ~10% of the district's sellable slabs, within the quota rounding + constraints.
				local expected = blocks * 49 * 0.1
				assert(
					got >= expected * 0.7 and got <= expected * 1.2,
					`district {district} has {got} shops, expected around {expected}`
				)
			end
		end

		-- No run of three: at most two shops may share an edge (each in-block 4-neighbourhood).
		local offsets = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
		for slab in ambienceSlabs do
			local row, col, x, y = CityLogic.parseSlabId(slab)
			assert(row ~= nil and col ~= nil and x ~= nil and y ~= nil, `{slab} is malformed`)
			local neighbours = 0
			for _, offset in offsets do
				local nx = x + offset[1]
				local ny = y + offset[2]
				if nx >= 1 and nx <= 7 and ny >= 1 and ny <= 7 then
					if ambienceSlabs[`B{row}{col}:S{nx}{ny}`] then
						neighbours += 1
					end
				end
			end
			assert(neighbours <= 2, `ambience shop {slab} has {neighbours} shop neighbours`)
		end

		-- Landmarks stand in a clearing: no shop within one slab (Chebyshev) of a landmark.
		for landmarkSlab in landmarkSlabs do
			local lrow, lcol, lx, ly = CityLogic.parseSlabId(landmarkSlab)
			assert(lrow ~= nil and lcol ~= nil and lx ~= nil and ly ~= nil, "bad landmark slab")
			for slab in ambienceSlabs do
				local row, col, x, y = CityLogic.parseSlabId(slab)
				if row == lrow and col == lcol and x ~= nil and y ~= nil then
					assert(
						math.abs(x - lx) > 1 or math.abs(y - ly) > 1,
						`ambience shop {slab} crowds landmark {landmarkSlab}`
					)
				end
			end
		end

		-- The spawn ring stays free for the FTUE plot (ADR-012).
		for slab in ambienceSlabs do
			local x, z = CityLogic.slabCenterWorld(slab)
			local distance = math.sqrt((x - 280) ^ 2 + (z - 208) ^ 2)
			assert(distance >= 60, `ambience shop {slab} is {distance} studs from the spawn`)
		end
	end)

	t:test("plots: one small brass, non-glowing for-sale plate on the road corner", function()
		local plates: { [string]: PartSpec } = {}
		for _, plate in tagged("ForSaleSign") do
			local slab = slabOf(plate)
			assert(slab ~= nil, `plate "{plate.name}" carries no slab id`)
			assert(string.find(plate.name, "_ForSale$") ~= nil, `plate "{plate.name}" is misnamed`)
			assert(plates[slab] == nil, `plot {slab} has two for-sale plates`)
			plates[slab] = plate

			assert(hasTag(plate, "Plot"), `plate "{plate.name}" is not tagged Plot`)
			-- Brass METAL, never Neon: the round-01 critic read every glowing accent as cheap.
			assert(
				isRgb(plate.color, 217, 164, 65),
				`plate "{plate.name}" is not brass (217, 164, 65)`
			)
			assert(plate.material == "Metal", `plate "{plate.name}" is {plate.material}, not Metal`)
			assert(plate.transparency == nil, `plate "{plate.name}" is see-through`)
			assert(plate.collide == false, `plate "{plate.name}" collides with players`)
			assert(
				plate.sx == 2.2 and plate.sz == 2.2 and plate.sy == 0.12,
				`plate "{plate.name}" is {plate.sx}x{plate.sy}x{plate.sz}, expected 2.2x0.12x2.2`
			)
			-- On the slab (not floating above it): the plate sits on the 1.05 sidewalk ledge.
			assert(
				math.abs(plate.y - 1.12) < 1e-9,
				`plate "{plate.name}" sits at y {plate.y}, expected 1.12`
			)

			local row, col, x, y = CityLogic.parseSlabId(slab)
			assert(row ~= nil and col ~= nil and x ~= nil and y ~= nil, "bad plot slab id")
			assert(not isParkBlock(row, col), `plot {slab} is inside the park`)

			-- The plate stands at the corner of the slab that points at the nearest block edge,
			-- 2.8 studs from the slab centre on both axes.
			local centerX, centerZ = CityLogic.slabCenterWorld(slab)
			local dirX = if x <= 3.5 then -1 else 1
			local dirZ = if y <= 3.5 then -1 else 1
			assert(
				math.abs(plate.x - (centerX + dirX * 2.8)) < 1e-9,
				`plate "{plate.name}" is not on its slab's x corner`
			)
			assert(
				math.abs(plate.z - (centerZ + dirZ * 2.8)) < 1e-9,
				`plate "{plate.name}" is not on its slab's z corner`
			)
			assert(insideSlab(plate, slab), `plate "{plate.name}" leaves its slab`)
			-- The plaza pad owns the centre; no plot plate may hide under it.
			local dx = plate.x - 280
			local dz = plate.z - 208
			assert(
				math.sqrt(dx * dx + dz * dz) >= 20,
				`plate "{plate.name}" is under the plaza pad`
			)
		end
		assert(
			countOf(plates) == plan.meta.plotCount,
			`{countOf(plates)} plates for {plan.meta.plotCount} plots`
		)
		for _, slab in sellableSlabs() do
			local x, z = CityLogic.slabCenterWorld(slab)
			local dx = x - 280
			local dz = z - 208
			if dx * dx + dz * dz >= 20 * 20 then
				local isPlot = false
				for _, part in tagged("Plot") do
					if part.name == slab then
						isPlot = true
					end
				end
				if isPlot then
					assert(plates[slab] ~= nil, `plot {slab} has no for-sale plate`)
				end
			end
		end
	end)

	t:test("lot-line kerbs grid every non-park block in the district kerb colour", function()
		local kerbs = tagged("PlotKerb")
		assert(#kerbs == plan.meta.kerbCount, "kerb parts disagree with meta")
		local perBlock: { [string]: number } = {}
		local blocksSeen: { [string]: boolean } = {}
		for _, kerb in kerbs do
			local block = string.match(kerb.name, "^PlotKerb_(B%d%d)_[XZ]%d$")
			assert(block ~= nil, `kerb "{kerb.name}" is not PlotKerb_<block>_<axis><n>`)
			local row, col = CityLogic.parseBlockId(block)
			assert(row ~= nil and col ~= nil, `kerb block "{block}" is malformed`)
			assert(not isParkBlock(row, col), `block {block} is planted, not a plot grid`)
			perBlock[block] = (perBlock[block] or 0) + 1
			blocksSeen[block] = true

			local district = CityLogic.districtForBlock(row, col)
			local theme = CityLogic.districtTheme(district)
			assert(theme ~= nil, `no district theme for {district}`)
			local edge = theme :: { edgeColor: Rgb, edgeMaterial: string }
			assert(
				isRgb(kerb.color, edge.edgeColor.r, edge.edgeColor.g, edge.edgeColor.b),
				`kerb "{kerb.name}" is not the {district} kerb colour`
			)
			assert(
				kerb.material == edge.edgeMaterial,
				`kerb "{kerb.name}" is {kerb.material}, expected {edge.edgeMaterial}`
			)
			assert(
				kerb.y == 1.085 and kerb.sy == 0.16,
				`kerb "{kerb.name}" sits at y {kerb.y}, expected a 0.16 kerb on the slab top`
			)
			assert(kerb.collide == false, `kerb "{kerb.name}" would trip characters`)
			-- One axis is the 56-stud block span, the other the 0.35 kerb width.
			local long, wide = math.max(kerb.sx, kerb.sz), math.min(kerb.sx, kerb.sz)
			assert(long == 56 and wide == 0.35, `kerb "{kerb.name}" is {kerb.sx}x{kerb.sz}`)
		end
		local nonPark = 0
		for _, block in CityLogic.allBlockIds() do
			local row, col = CityLogic.parseBlockId(block)
			if row ~= nil and col ~= nil and not isParkBlock(row, col) then
				nonPark += 1
				assert(blocksSeen[block], `block {block} has no lot kerbs`)
				assert(
					perBlock[block] == 12,
					`block {block} has {perBlock[block]} kerbs, expected 12`
				)
			end
		end
		assert(nonPark == 44, `${nonPark} non-park blocks, expected 44`)
		assert(plan.meta.kerbCount == nonPark * 12, "kerb count is not 12 per non-park block")
	end)

	t:test("ownership carpet: 4 district-tinted strips per block, laid in the roads", function()
		local carpets = tagged("OwnerCarpet")
		assert(#carpets == 192, `{#carpets} carpet strips, expected 48 blocks x 4`)

		local edges: { [string]: boolean } = {}
		for _, carpet in carpets do
			local block, edge = string.match(carpet.name, "^OwnerCarpet_(B%d%d)_([SNEW])$")
			assert(block ~= nil and edge ~= nil, `carpet "{carpet.name}" is misnamed`)
			edges[block .. edge] = true

			local row, col = CityLogic.parseBlockId(block)
			assert(row ~= nil and col ~= nil, `carpet block "{block}" is malformed`)
			-- District tint: the same colour the outline plate and the 2D CityMap use, with the
			-- park blocks staying park green.
			local want = if isParkBlock(row, col)
				then { r = 90, g = 143, b = 76 }
				else CityLogic.districtOutlineColor(CityLogic.districtForBlock(row, col))
			assert(
				isRgb(carpet.color, want.r, want.g, want.b),
				`carpet "{carpet.name}" is ({carpet.color.r}, {carpet.color.g}, {carpet.color.b}), expected the district tint`
			)
			-- Flat, translucent, non-colliding: it is road paint, not a wall.
			assert(carpet.transparency == 0.25, `carpet "{carpet.name}" transparency`)
			assert(carpet.collide == false, `carpet "{carpet.name}" collides`)
			assert(carpet.y == 0.775 and carpet.sy == 0.04, `carpet "{carpet.name}" is not flat`)
			assert(
				carpet.material == "SmoothPlastic",
				`carpet "{carpet.name}" is {carpet.material}`
			)
			-- The strip lies in the ROAD, 1.25 studs out from the block edge, 2.5 studs wide, and
			-- its long axis runs with the street it names (ry 0 along X, 90 along Z).
			local originX = (col - 1) * 72
			local originZ = (row - 1) * 72
			local long = math.max(carpet.sx, carpet.sz)
			local wide = math.min(carpet.sx, carpet.sz)
			assert(long == 56 and wide == 2.5, `carpet "{carpet.name}" is {carpet.sx}x{carpet.sz}`)
			assert(
				carpet.attributes ~= nil and carpet.attributes.blockId == block,
				`carpet "{carpet.name}" has no blockId attribute`
			)
			assert(
				carpet.attributes ~= nil
					and carpet.attributes.districtId == CityLogic.districtForBlock(row, col),
				`carpet "{carpet.name}" has no districtId attribute`
			)
			if edge == "S" then
				-- South edge = the block's max-z side, in the east-west road below it.
				assert(carpet.ry == 0, `carpet "{carpet.name}" is rotated`)
				assert(
					math.abs(carpet.z - (originZ + 56 + 1.25)) < 1e-9,
					`carpet "{carpet.name}" is not in the road south of its block`
				)
				assert(math.abs(carpet.x - (originX + 28)) < 1e-9, "south carpet is off-centre")
			elseif edge == "N" then
				assert(carpet.ry == 0, `carpet "{carpet.name}" is rotated`)
				assert(
					math.abs(carpet.z - (originZ - 1.25)) < 1e-9,
					`carpet "{carpet.name}" is not in the road north of its block`
				)
			elseif edge == "E" then
				assert(carpet.ry == 90, `carpet "{carpet.name}" ry is {carpet.ry}, expected 90`)
				assert(
					math.abs(carpet.x - (originX + 56 + 1.25)) < 1e-9,
					`carpet "{carpet.name}" is not in the road east of its block`
				)
			else
				assert(carpet.ry == 90, `carpet "{carpet.name}" ry is {carpet.ry}, expected 90`)
				assert(
					math.abs(carpet.x - (originX - 1.25)) < 1e-9,
					`carpet "{carpet.name}" is not in the road west of its block`
				)
			end
		end
		assert(countOf(edges) == 192, "every block needs four carpet strips")
		-- No carpet may sit on the block's paving: the strip is in the road, past the kerb.
		for _, carpet in carpets do
			local block = string.match(carpet.name, "^OwnerCarpet_(B%d%d)_")
			assert(block ~= nil, "bad carpet name")
			local row, col = CityLogic.parseBlockId(block)
			assert(row ~= nil and col ~= nil, "bad carpet block")
			local originX = (col - 1) * 72
			local originZ = (row - 1) * 72
			local onPaving = carpet.x > originX
				and carpet.x < originX + 56
				and carpet.z > originZ
				and carpet.z < originZ + 56
			assert(not onPaving, `carpet "{carpet.name}" lies on the block paving`)
		end
	end)

	t:test("street names lie flat on the south and east carpet strips", function()
		local names: { PartSpec } = {}
		for _, part in tagged("StreetSign") do
			assert(
				hasTag(part, "OwnerCarpet"),
				`"{part.name}" is tagged StreetSign but is not a carpet strip`
			)
			assert(part.label ~= nil, `"{part.name}" is tagged StreetSign without text`)
			table.insert(names, part)
		end
		assert(#names == 96, `{#names} labelled strips, expected 96`)

		local south, east = 0, 0
		local seen: { [string]: boolean } = {}
		for _, strip in names do
			assert(strip.label ~= nil, "labelled strip without a label")
			local label = strip.label :: LabelSpec
			assert(label.face == "Top", `"{strip.name}" label is not flat on the carpet`)
			assert(label.ink ~= nil, `"{strip.name}" has no ink`)
			if label.ink ~= nil then
				assert(
					isRgb(label.ink, 242, 232, 213),
					`"{strip.name}" ink is not the cream palette role`
				)
			end
			assert(
				(label.pixelsPerStud or 0) >= 18,
				`"{strip.name}" renders at {label.pixelsPerStud} px/stud, expected >= 18`
			)
			assert(#label.text > 0, `"{strip.name}" has empty text`)

			local block, edge = string.match(strip.name, "^OwnerCarpet_(B%d%d)_([SNEW])$")
			assert(block ~= nil and edge ~= nil, `"{strip.name}" is misnamed`)
			assert(not seen[strip.name], `"{strip.name}" is labelled twice`)
			seen[strip.name] = true
			local row, col = CityLogic.parseBlockId(block)
			assert(row ~= nil and col ~= nil, "bad labelled block")

			if edge == "S" then
				-- South strip names the east-west street on the block's max-z side.
				south += 1
				local wanted: { [number]: string } = {
					[1] = "NORTH RIDGE",
					[2] = "GRAND PARADE",
					[3] = "PARK PROMENADE",
					[4] = "MARKET AVENUE",
					[5] = "HARBOUR WAY",
					[6] = "SOUTH QUAY",
				}
				assert(label.text == wanted[row], `south strip of {block} reads "{label.text}"`)
			elseif edge == "E" then
				-- East strip names the north-south street on the block's max-x side.
				east += 1
				local wanted: { [number]: string } = {
					[1] = "WEST GATE",
					[2] = "FISH QUAY",
					[3] = "TIMBER LANE",
					[4] = "OLD TOWN AVE",
					[5] = "CANAL STREET",
					[6] = "MARKET ROW",
					[7] = "BRASS WAY",
					[8] = "QUAY STREET",
				}
				assert(label.text == wanted[col], `east strip of {block} reads "{label.text}"`)
			else
				assert(false, `"{strip.name}" is labelled on a north/west edge`)
			end
		end
		assert(south == 48, `{south} south labels, expected 8 blocks x 6 rows`)
		assert(east == 48, `{east} east labels, expected 8 cols x 6 rows`)

		-- The round-01 kerbside posts are gone: every StreetSign part is a carpet strip.
		for _, part in parts do
			if hasTag(part, "StreetSign") then
				assert(hasTag(part, "OwnerCarpet"), `street-sign post "{part.name}" survived`)
			end
		end
		assert(plan.meta.signCount == #names, "signCount is not the number of named strips")
	end)

	t:test("ambience: one low-rise NPC shop per ambience slab, seeded box without a kit", function()
		local bySlab: { [string]: { PartSpec } } = {}
		for _, part in tagged("Ambience") do
			local slab = slabOf(part)
			assert(slab ~= nil, `ambience part "{part.name}" carries no slab id`)
			assert(
				string.find(part.name, "^Filler_") == 1,
				`ambience part "{part.name}" is not Filler_-prefixed (FillerClear cannot clear it)`
			)
			assert(
				string.find(part.name, `^Filler_{slab}_Amb`) == 1,
				`ambience part "{part.name}" does not start with its slab id`
			)
			-- Ambience is NOT a business: the kit's own tags (Building/Door/Sign/...) are stripped,
			-- so no gameplay code can mistake an NPC shop for a placed business.
			assert(#part.tags == 1 and hasTag(part, "Ambience"), "ambience carries extra tags")
			local bucket = bySlab[slab]
			if bucket == nil then
				bucket = {}
				bySlab[slab] = bucket
			end
			table.insert(bucket, part)
		end
		assert(
			countOf(bySlab) == plan.meta.ambienceCount,
			"ambience slab count disagrees with meta"
		)
		assert(
			plan.meta.ambienceKitCount == 0
				and plan.meta.ambienceFallbackCount == plan.meta.ambienceCount,
			"without a kit source every ambience shop must be a box"
		)

		for slab, bucket in bySlab do
			-- Box fallback plus the round-03 roof dressing: body (+ a window band on every third),
			-- one roof cap, a 2-4-part cluster and a skylight on every third roof.
			assert(
				#bucket >= 4 and #bucket <= 8,
				`ambience {slab} has {#bucket} parts, expected 4..8`
			)
			local body: PartSpec? = nil
			local roof: PartSpec? = nil
			local clusters, skylights = 0, 0
			for _, part in bucket do
				if string.find(part.name, "_Body$") ~= nil then
					body = part
				elseif string.find(part.name, "_Roof$") ~= nil then
					roof = part
				elseif string.find(part.name, "^Filler_B%d%d:S%d%d_Amb_Roof%u") ~= nil then
					clusters += 1
					if string.find(part.name, "_RoofSkylight$") ~= nil then
						skylights += 1
					end
				end
				assert(insideSlab(part, slab), `ambience part "{part.name}" leaves its slab`)
			end
			assert(body ~= nil and roof ~= nil, `ambience {slab} has no body/roof`)
			assert(
				clusters >= 2 and clusters <= 5,
				`ambience {slab} has {clusters} roof cluster parts, expected 2..4 (+ a skylight)`
			)
			assert(skylights <= 1, `ambience {slab} has {skylights} skylights`)
			local box = body :: PartSpec
			assert(
				box.sy >= 8 and box.sy <= 20,
				`ambience {slab} is {box.sy} studs tall, expected the low-rise 8..20 band`
			)
			assert(
				math.abs(box.y - (1 + box.sy / 2)) < 1e-9,
				`ambience {slab} does not stand on the slab top`
			)
			local cap = roof :: PartSpec
			assert(cap.y > box.y, `ambience {slab} roof is not above its body`)
			assert(
				cap.material == "Slate"
					or cap.material == "RoofShingles"
					or cap.material == "SmoothPlastic",
				`ambience {slab} roof is {cap.material}, expected a slate/shingle/tar cap`
			)
			assert(
				cap.sx <= 6.4 and cap.sz <= 6.4,
				`ambience {slab} roof cap is wider than its slab`
			)
			local centerX, centerZ = CityLogic.slabCenterWorld(slab)
			assert(box.x == centerX and box.z == centerZ, `ambience {slab} is not centred`)
		end
	end)

	-- The street a shop faces (the plan's facingFor): nearest block edge, ties to the south edge.
	local function facingOf(slabId: string): number
		local _, _, x, y = CityLogic.parseSlabId(slabId)
		local toWest = x
		local toEast = 7 + 1 - x
		local toNorth = y
		local toSouth = 7 + 1 - y
		local best = toSouth
		local yaw = 0
		if toWest < best then
			best = toWest
			yaw = 270
		end
		if toEast < best then
			best = toEast
			yaw = 90
		end
		if toNorth < best then
			yaw = 180
		end
		return yaw
	end

	t:test(
		"roof dressing: three roof families, 2-4-part clusters and a ±15° yaw spread",
		function()
			local caps: { [string]: number } = {}
			local shops: { [string]: boolean } = {}
			local clusterParts = 0
			local yawCounts: { [number]: number } = {}
			local yawed = 0
			for _, part in tagged("Ambience") do
				local slab = slabOf(part)
				assert(slab ~= nil, `ambience part "{part.name}" carries no slab id`)
				if string.find(part.name, "_Roof$") ~= nil then
					assert(not shops[slab], `ambience {slab} has two roof caps`)
					shops[slab] = true
					caps[part.material] = (caps[part.material] or 0) + 1
				elseif string.find(part.name, "^Filler_B%d%d:S%d%d_Amb_Roof%u") ~= nil then
					clusterParts += 1
				end
			end
			assert(countOf(shops) == plan.meta.ambienceCount, "not every shop has a roof cap")
			assert(
				caps["Slate"] == plan.meta.roofSlateCount,
				"slate roof count disagrees with meta"
			)
			assert(
				caps["RoofShingles"] == plan.meta.roofShingleCount,
				"terracotta shingle count disagrees with meta"
			)
			assert(
				caps["SmoothPlastic"] == plan.meta.roofTarCount,
				"tar-gravel roof count disagrees with meta"
			)
			assert(
				clusterParts == plan.meta.roofClusterCount,
				`{clusterParts} cluster parts, meta says {plan.meta.roofClusterCount}`
			)

			-- Variety, not a token one: each family covers at least a fifth of the shops and none
			-- dominates (the round-02 critic: "colour applied at district scale, not per plot").
			for _, family in { "Slate", "RoofShingles", "SmoothPlastic" } do
				local count = caps[family] or 0
				assert(
					count >= math.floor(plan.meta.ambienceCount * 0.2),
					`roof family {family} covers only {count} of {plan.meta.ambienceCount} shops`
				)
				assert(
					count <= math.ceil(plan.meta.ambienceCount * 0.5),
					`roof family {family} covers {count} shops — too dominant to read as variety`
				)
			end

			-- The yaw jitter is a real ±15°, deterministic per slab, and most shops take it: a city where
			-- every roof is axis-aligned is exactly the grid the critic called artificial.
			for _, part in tagged("Ambience") do
				if string.find(part.name, "_Roof$") ~= nil then
					local slab = slabOf(part) :: string
					local delta = ((part.ry or 0) - facingOf(slab) + 720) % 360
					local jitter = if delta > 180 then delta - 360 else delta
					assert(
						jitter == 0 or jitter == 15 or jitter == -15,
						`ambience {slab} roof yaw is {jitter}° off its street, expected -15/0/+15`
					)
					yawCounts[jitter] = (yawCounts[jitter] or 0) + 1
					if jitter ~= 0 then
						yawed += 1
					end
				end
			end
			assert(
				yawed == plan.meta.roofYawCount,
				`{yawed} yawed roofs, meta says {plan.meta.roofYawCount}`
			)
			assert(
				(yawCounts[15] or 0) > 0 and (yawCounts[-15] or 0) > 0,
				"the yaw jitter only ever leans one way"
			)
			assert(
				yawed >= plan.meta.ambienceCount * 0.4,
				`only {yawed} of {plan.meta.ambienceCount} roofs are yawed — the grid survives`
			)

			-- Cluster furniture varies too: all five kinds appear somewhere on the map.
			local kinds: { [string]: number } = {}
			for _, part in tagged("Ambience") do
				local kind = string.match(part.name, "_Roof(%a+)%d+$")
				if kind ~= nil then
					kinds[kind] = (kinds[kind] or 0) + 1
				end
			end
			for _, kind in { "AC", "Chimney", "Parapet", "Vent", "Tank" } do
				assert((kinds[kind] or 0) > 0, `no ambience roof carries a {kind}`)
			end
		end
	)

	-- The game injects BuildingKit.planFor; here the same contract is exercised with a real
	-- BuildingKit building (BuildingKit.plan on the slab), which is what planFor returns.
	local function makeKitSource(
		calls: { { archetypeId: string, slabId: string, maxStuds: number } }?
	)
		return function(archetypeId: string, slabId: string, maxStuds: number)
			if calls ~= nil then
				table.insert(
					calls,
					{ archetypeId = archetypeId, slabId = slabId, maxStuds = maxStuds }
				)
			end
			local ok, built = pcall(
				BuildingKit.plan,
				{ id = archetypeId, name = archetypeId, window = "day" },
				slabId,
				3,
				CityLogic
			)
			if not ok or built == nil then
				return nil
			end
			local kitParts: { KitPart } = {}
			for _, part in built.parts do
				table.insert(kitParts, part)
			end
			return kitParts
		end
	end

	t:test("a kit source builds every ambience shop and the four quadrant towers", function()
		local calls: { { archetypeId: string, slabId: string, maxStuds: number } } = {}
		local kitPlan: Plan =
			WorldGenPlan.plan(CityLogic, BuildingKit.fillerSpec, makeKitSource(calls))
		assert(
			kitPlan.meta.ambienceKitCount == kitPlan.meta.ambienceCount,
			`{kitPlan.meta.ambienceKitCount} of {kitPlan.meta.ambienceCount} shops came from the kit`
		)
		assert(
			kitPlan.meta.ambienceFallbackCount == 0,
			"the kit source silently fell back to boxes"
		)
		assert(kitPlan.meta.landmarkKitCount == 4, "the four quadrant landmarks are not kit-built")
		assert(
			kitPlan.meta.ambienceCount == plan.meta.ambienceCount,
			"injecting a kit changed the ambience slab selection"
		)
		assert(
			kitPlan.meta.plotCount == plan.meta.plotCount,
			"injecting a kit changed the plot selection"
		)
		assert(
			kitPlan.meta.total > plan.meta.total,
			"kit buildings must add parts over the box fallback"
		)
		-- CEILING — raised from 16,000 to 18,000 in round-03, deliberately and with the accounting in
		-- meta (planCapacity carries the same growth): the round-03 aerial pass adds the per-slab roof
		-- dressing to every ambience shop (216 caps + 634 cluster parts + skylights ≈ +950 on the kit
		-- rung) plus the 32-part horizon ring and 14 canal rims. That is +996 real parts on a rung that
		-- already stood at ~14,944, and it leaves ~2,000 studs of headroom for the BuildingKit detail
		-- pass landing in parallel. Everything above is counted in meta, so the ceiling cannot drift
		-- silently: roofDetailCount + horizonCount + shorelineCount are asserted against the tags.
		assert(
			kitPlan.meta.total <= 18000,
			`the kit city costs {kitPlan.meta.total} parts, over the 18000-part ceiling`
		)
		assert(
			kitPlan.meta.roofDetailCount
					== kitPlan.meta.roofCapCount + kitPlan.meta.roofClusterCount
				and kitPlan.meta.roofCapCount == kitPlan.meta.ambienceCount,
			"the kit rung's roof accounting is not honest"
		)

		-- The kit is asked for one low-rise shop per ambience slab and a tall tower per landmark.
		local ambienceNames: { [string]: boolean } = {
			Cafe = true,
			Newsstand = true,
			Florist = true,
			Barbershop = true,
			BookStore = true,
			Deli = true,
		}
		local shopCalls, towerCalls = 0, 0
		for _, call in calls do
			if call.maxStuds == 24 then
				shopCalls += 1
				assert(
					ambienceNames[call.archetypeId] == true,
					`ambience asked for unknown archetype "{call.archetypeId}"`
				)
			elseif call.maxStuds == 48 then
				towerCalls += 1
				assert(call.archetypeId == "Hotel", `landmark asked for "{call.archetypeId}"`)
			else
				assert(false, `unexpected kit call with maxStuds {call.maxStuds}`)
			end
		end
		assert(shopCalls == kitPlan.meta.ambienceCount, `{shopCalls} shop calls`)
		assert(towerCalls == 4, `{towerCalls} tower calls, expected one per quadrant`)

		-- Every kit part stays on its slab, stands on the slab top and is Filler_-named.
		local bottomBySlab: { [string]: number } = {}
		for _, part in kitPlan.parts do
			local slab = slabOf(part)
			if slab ~= nil and (hasTag(part, "Ambience") or hasTag(part, "Landmark")) then
				assert(insideSlab(part, slab), `kit part "{part.name}" hangs off {slab}`)
				local bottom = part.y - part.sy / 2
				local known = bottomBySlab[slab]
				if known == nil or bottom < known then
					bottomBySlab[slab] = bottom
				end
				assert(
					string.find(part.name, `^Filler_{slab}_`) == 1,
					`kit part "{part.name}" does not start with its slab id`
				)
			end
		end
		for slab, bottom in bottomBySlab do
			assert(
				bottom >= 1 - 1e-6,
				`the building on {slab} starts at y {bottom}, below the slab top`
			)
		end

		-- Kit parts are tagged Ambience/Landmark only (never Building: ambience is not gameplay).
		for _, part in kitPlan.parts do
			if hasTag(part, "Ambience") then
				assert(#part.tags == 1, `kit ambience part "{part.name}" carries extra tags`)
			end
		end

		-- Same source, same city.
		local again: Plan = WorldGenPlan.plan(CityLogic, BuildingKit.fillerSpec, makeKitSource(nil))
		assert(#again.parts == #kitPlan.parts, "two kit runs disagree on the part count")
		for index = 1, #kitPlan.parts do
			assert(
				signature(again.parts[index]) == signature(kitPlan.parts[index]),
				`kit part {index} differs between two runs`
			)
		end
	end)

	t:test("four 44+ stud quadrant towers and the slender OldTown clock tower", function()
		local landmarkSlabs: { [string]: boolean } = {}
		local quadrantSlabs: { [string]: boolean } = {}
		local tops: { [string]: number } = {}
		local clockSlab: string? = nil
		for _, part in tagged("Landmark") do
			local slab = slabOf(part)
			assert(slab ~= nil, `landmark part "{part.name}" carries no slab id`)
			landmarkSlabs[slab] = true
			tops[slab] = math.max(tops[slab] or 0, part.y + part.sy / 2)
			if string.find(part.name, "_Clock_") ~= nil then
				clockSlab = slab
			else
				quadrantSlabs[slab] = true
			end
		end
		assert(countOf(landmarkSlabs) == 5, "{count} landmark slabs, expected 5")
		assert(countOf(quadrantSlabs) == 4, "expected four quadrant landmarks beside the clock")

		-- One quadrant tower per city quadrant (rows 1-3 / 4-6 x cols 1-4 / 5-8).
		local quadrants: { [string]: number } = {}
		for slab in quadrantSlabs do
			local row, col = CityLogic.parseSlabId(slab)
			assert(row ~= nil and col ~= nil, `landmark {slab} is not a slab id`)
			local key = `{if row <= 3 then "N" else "S"}{if col <= 4 then "W" else "E"}`
			quadrants[key] = (quadrants[key] or 0) + 1
		end
		for _, key in { "NW", "NE", "SW", "SE" } do
			assert(quadrants[key] == 1, `quadrant {key} has {quadrants[key] or 0} landmarks`)
		end

		-- Every landmark is a real skyline anchor in the 35..48-stud band (revision 2026-12-01b).
		-- The band is the BODY height; the roof crown/finial on top is trim.
		local bodies: { [string]: number } = {}
		for _, part in tagged("Landmark") do
			local slab = slabOf(part)
			if slab ~= nil then
				bodies[slab] = math.max(bodies[slab] or 0, part.sy)
			end
		end
		for slab, top in tops do
			assert(top <= 56, `landmark {slab} tops out at {top} studs, expected <= 56`)
			assert(top <= SLAB_LIMIT, `landmark {slab} breaks the city skyline ceiling`)
			-- Round-03 skyline rule: the surrounding roofline runs 8..20 studs, so a landmark must
			-- clear it by 20 studs — 40 is the floor and 44 the target the plan actually delivers, on
			-- the box fallback AND on the kit rung (a squat kit tower is refused, see the test below).
			assert(
				top >= 44,
				`landmark {slab} tops out at {top} studs, under the 44-stud skyline target`
			)
			if slab ~= clockSlab then
				local body = bodies[slab] or 0
				assert(
					body >= 35 and body <= 48,
					`landmark {slab} body is {body} studs, expected the 35..48 landmark band`
				)
			end
		end

		-- Landmarks stay CARDINAL: the round-03 yaw jitter is ambience-only, so no quadrant tower or
		-- clock part may carry a footprint yaw (the clock's dial hands use rx/rz in a face plane,
		-- which is a different thing and is checked with the clock below).
		for _, part in tagged("Landmark") do
			if string.find(part.name, "_Clock_") == nil then
				local yaw = (part.ry or 0) % 360
				assert(
					yaw == 0 or yaw == 90 or yaw == 180 or yaw == 270,
					`landmark part "{part.name}" has a non-cardinal yaw of {part.ry}`
				)
				assert(part.rx == nil and part.rz == nil, `landmark part "{part.name}" is rolled`)
			end
		end

		-- The clock tower: slender, 40+ studs, a real clock face on each side, in OldTown.
		assert(clockSlab ~= nil, "no clock tower")
		local clock = clockSlab :: string
		local row, col = CityLogic.parseSlabId(clock)
		assert(row ~= nil and col ~= nil, "bad clock slab")
		assert(
			CityLogic.districtForBlock(row, col) == "OldTown",
			`the clock tower is in {CityLogic.districtForBlock(row, col)}, expected OldTown`
		)
		local clockParts: { PartSpec } = {}
		for _, part in tagged("Landmark") do
			if slabOf(part) == clock then
				table.insert(clockParts, part)
			end
		end
		-- 7 structure parts (plinth, shaft, band, stage, spire, cap, finial) + 4 faces x 4 dial parts.
		assert(#clockParts == 23, `{#clockParts} clock parts, expected 7 + 4 x 4`)

		local rings, dials, hands = 0, 0, 0
		local ringDiameter, dialDiameter = 0, 0
		local handRotated = 0
		local shaft: PartSpec? = nil
		local top = 0
		for _, part in clockParts do
			assert(insideSlab(part, clock), `clock part "${part.name}" leaves its slab`)
			top = math.max(top, part.y + part.sy / 2)
			if string.find(part.name, "_Shaft$") ~= nil then
				shaft = part
			end
			if string.find(part.name, "_Face%a+_Ring$") ~= nil then
				rings += 1
				-- A round black ring behind the dial: a cylinder disc facing out of its side.
				assert(
					isRgb(part.color, 26, 27, 30),
					`clock ring "{part.name}" is not black (26, 27, 30)`
				)
				assert(part.shape == "Cylinder", `clock ring "{part.name}" is not a disc`)
				ringDiameter = math.max(part.sy, part.sz)
				assert(
					ringDiameter == 4.4,
					`clock ring "{part.name}" is {ringDiameter} studs across`
				)
				assert(math.min(part.sx, part.sz) == 0.16, `clock ring "{part.name}" is too thick`)
			elseif string.find(part.name, "_Face%a+_Dial$") ~= nil then
				dials += 1
				-- The white face plate: 4 studs across, high on the tower (the stage is at y 39.4).
				assert(
					isRgb(part.color, 247, 244, 236),
					`clock dial "{part.name}" is not white (247, 244, 236)`
				)
				assert(part.shape == "Cylinder", `clock dial "{part.name}" is not a disc`)
				dialDiameter = math.max(part.sy, part.sz)
				assert(
					dialDiameter == 4,
					`clock dial "{part.name}" is {dialDiameter} studs, expected 4`
				)
				assert(
					part.y >= 30,
					`clock dial "{part.name}" sits at y {part.y}, expected high on the tower`
				)
			elseif
				string.find(part.name, "_Face%a+_Hour$") ~= nil
				or string.find(part.name, "_Face%a+_Minute$") ~= nil
			then
				hands += 1
				assert(
					isRgb(part.color, 26, 27, 30),
					`clock hand "{part.name}" is not black (26, 27, 30)`
				)
				assert(part.collide == false, `clock hand "{part.name}" collides`)
				assert(
					part.y >= 30,
					`clock hand "{part.name}" sits at y {part.y}, expected high on the tower`
				)
				-- A hand has to lie IN its face plane, so it is rotated about the face normal: rz for
				-- the ±Z faces, rx for the ±X faces. Either way it must not be axis-aligned.
				local rolled = (part.rz ~= nil and math.abs(part.rz) > 1e-6)
					or (part.rx ~= nil and math.abs(part.rx) > 1e-6)
				assert(rolled, `clock hand "{part.name}" is not rotated`)
				handRotated += 1
			end
		end
		assert(rings == 4, `{rings} clock rings, expected one per face`)
		assert(dials == 4, `{dials} clock dials, expected one per face`)
		assert(hands == 8, `{hands} clock hands, expected an hour + a minute per face`)
		assert(handRotated == hands, "a clock hand is not rotated in its face plane")
		assert(
			ringDiameter > dialDiameter,
			"the black ring is not wider than the white dial it surrounds"
		)
		assert(top >= 44, `the clock tower tops out at {top} studs, expected >= 44`)
		assert(shaft ~= nil, "the clock tower has no shaft")
		local tower = shaft :: PartSpec
		assert(tower.sx <= 4, `the clock tower shaft is {tower.sx} wide, expected a slender tower`)
		assert(tower.sy >= 30, `the clock tower shaft is only {tower.sy} studs tall`)
		assert(tower.material == "Brick", `the clock tower shaft is {tower.material}`)
	end)

	t:test("a kit tower under the skyline floor is refused, not shrunk into the skyline", function()
		-- A kit that answers every ask with the same squat three-part box (6.8 studs of roof deck).
		-- Ambience may wear it (a shop is low-rise by definition), but a quadrant landmark may not:
		-- the plan must throw the squat answer away and stand its own 44..48-stud tower instead.
		local function squat(): { KitPart }?
			return {
				{
					name = "SquatBody",
					x = 0,
					y = 3,
					z = 0,
					sx = 6,
					sy = 6,
					sz = 6,
					color = { r = 200, g = 196, b = 186 },
					material = "Concrete",
				},
				{
					name = "SquatBand",
					x = 0,
					y = 6.2,
					z = 0,
					sx = 6.2,
					sy = 0.4,
					sz = 6.2,
					color = { r = 74, g = 85, b = 104 },
					material = "Slate",
				},
				{
					name = "SquatRoof",
					x = 0,
					y = 6.6,
					z = 0,
					sx = 5.6,
					sy = 0.4,
					sz = 5.6,
					color = { r = 74, g = 85, b = 104 },
					material = "Slate",
				},
			}
		end

		local squatPlan: Plan = WorldGenPlan.plan(CityLogic, nil, squat)
		assert(
			squatPlan.meta.ambienceKitCount == squatPlan.meta.ambienceCount,
			"shops refused a squat kit"
		)
		assert(squatPlan.meta.landmarkKitCount == 0, "a 6.8-stud box was accepted as a landmark")
		assert(squatPlan.meta.landmarkCount == 5, "the plan lost a landmark over a squat kit")

		local tops: { [string]: number } = {}
		for _, part in squatPlan.parts do
			if hasTag(part, "Landmark") then
				local slab = slabOf(part)
				assert(slab ~= nil, `landmark part "{part.name}" carries no slab id`)
				tops[slab] = math.max(tops[slab] or 0, part.y + part.sy / 2)
			end
		end
		assert(countOf(tops) == 5, `${countOf(tops)} landmark slabs, expected 5`)
		for slab, top in tops do
			assert(
				top >= 44,
				`landmark {slab} tops out at {top} studs after a squat kit — the skyline rule failed`
			)
		end
	end)

	t:test(
		"horizon: 32 non-colliding hills and tree-lines ring the city 1200-1600 studs out",
		function()
			local horizon = tagged("Horizon")
			assert(
				#horizon == plan.meta.horizonCount,
				`{#horizon} horizon parts, meta says {plan.meta.horizonCount}`
			)
			assert(#horizon >= 24 and #horizon <= 40, `{#horizon} horizon parts, expected 24..40`)

			local wedges: { [number]: number } = {}
			for _, part in horizon do
				assert(part.collide == false, `horizon part "{part.name}" collides`)
				assert(
					#part.tags == 1 and hasTag(part, "Horizon"),
					`"{part.name}" carries extra tags`
				)
				-- 30..80 studs of ridge, standing on the city's ground plane (base at y 0).
				assert(
					part.sy >= 30 and part.sy <= 80,
					`horizon part "{part.name}" is {part.sy} studs tall, expected 30..80`
				)
				assert(
					math.abs(part.y - part.sy / 2) < 1e-9,
					`horizon part "{part.name}" does not stand on the ground plane`
				)
				-- Distant, and green: a dark park-green mass, never a bright block.
				local dx = part.x - 280
				local dz = part.z - 208
				local radius = math.sqrt(dx * dx + dz * dz)
				assert(
					radius >= 1200 - 1 and radius <= 1600 + 1,
					`horizon part "{part.name}" is {radius} studs out, expected 1200..1600`
				)
				assert(
					part.color.g > part.color.r and part.color.g > part.color.b,
					`horizon part "{part.name}" is not green`
				)
				assert(
					part.color.g <= 130,
					`horizon part "{part.name}" is too bright for a distant ridge`
				)
				assert(
					part.material == "Grass" or part.material == "LeafyGrass",
					`horizon part "{part.name}" is {part.material}`
				)
				-- The ring has to wrap ALL the way round: count the compass wedge each mass sits in.
				local angle = math.atan2(dz, dx)
				local wedge = math.floor(((angle + math.pi) / (math.pi * 2)) * 8) % 8
				wedges[wedge] = (wedges[wedge] or 0) + 1
			end
			for wedge = 0, 7 do
				assert(
					(wedges[wedge] or 0) >= 2,
					`compass wedge {wedge} of the horizon ring is empty — the city has a bald skyline`
				)
			end
		end
	)

	t:test("shoreline: sand and clay rims blend both canal banks into the paving", function()
		local rims = tagged("Shoreline")
		assert(
			#rims == plan.meta.shorelineCount,
			`{#rims} shoreline parts, meta says {plan.meta.shorelineCount}`
		)
		assert(#rims >= 12 and #rims <= 20, `{#rims} shoreline rims, expected 12..20`)

		local west, east = 0, 0
		local materials: { [string]: number } = {}
		for _, rim in rims do
			assert(rim.collide == false, `shoreline "{rim.name}" collides with characters`)
			assert(#rim.tags == 1 and hasTag(rim, "Shoreline"), `"{rim.name}" carries extra tags`)
			assert(
				rim.material == "Sand" or rim.material == "Ground",
				`shoreline "{rim.name}" is {rim.material}, expected a sand/clay rim`
			)
			materials[rim.material] = (materials[rim.material] or 0) + 1
			-- Straddles a canal bank (canal x 576..608): half on the land, half in the water.
			local bank = if rim.x < 592 then 576 else 608
			if bank == 576 then
				west += 1
			else
				east += 1
			end
			assert(
				math.abs(rim.x - bank) < 1e-6,
				`shoreline "{rim.name}" at x {rim.x} is not on a canal bank`
			)
			assert(rim.sx == 3.4, `shoreline "{rim.name}" is {rim.sx} wide, expected 3.4`)
			-- Top 5 cm proud of the water surface (0.75), bottom below it: a wet rim, not a wall.
			assert(
				math.abs((rim.y + rim.sy / 2) - 0.8) < 1e-6,
				`shoreline "{rim.name}" top is at {rim.y + rim.sy / 2}, expected 0.8`
			)
			assert(
				rim.y - rim.sy / 2 < 0.75,
				`shoreline "{rim.name}" floats above the water instead of meeting it`
			)
			-- Inside the canal's own run, and clear of every pier / bridge deck / forecourt.
			assert(
				rim.z - rim.sz / 2 > -8 and rim.z + rim.sz / 2 < 424,
				`shoreline "{rim.name}" runs past the end of the canal`
			)
			local noGo = if bank == 576 then { 28, 96, 168, 244, 336 } else { 28, 244 }
			for _, z in noGo do
				assert(
					math.abs(rim.z - z) > rim.sz / 2 + 4,
					`shoreline "{rim.name}" grows through the dockwork at z {z}`
				)
			end
			if bank == 608 then
				-- The station forecourt owns the east bank at z 4..52.
				assert(
					rim.z - rim.sz / 2 > 52,
					`shoreline "{rim.name}" grows through the station forecourt`
				)
			end
		end
		assert(west >= 4, `{west} rims on the city bank, expected the water edge to be dressed`)
		assert(east >= 4, `{east} rims on the station bank`)
		-- Two tones, both present: a single tone would read as a painted line, not a shoreline.
		assert((materials["Sand"] or 0) >= 4, "the shoreline has too few pale sand rims")
		assert((materials["Ground"] or 0) >= 4, "the shoreline has too few wet clay rims")
	end)

	t:test("a broken, lying or absent kit source degrades to the seeded box", function()
		-- nil / throwing / garbage parts all fall back; the composition never changes.
		local function throwing(): { KitPart }?
			error("kit exploded")
		end
		local function nothing(): { KitPart }?
			return nil
		end
		local function garbage(): { KitPart }?
			return {
				{
					name = "Huge",
					x = 0,
					y = 5,
					z = 0,
					sx = 40,
					sy = 40,
					sz = 40,
					color = { r = 1, g = 2, b = 3 },
					material = "Plastic",
				},
				{
					name = "Tiny",
					x = 0,
					y = -20,
					z = 0,
					sx = -1,
					sy = 0,
					sz = 0,
					color = { r = 1, g = 2, b = 3 },
					material = "Plastic",
				},
			}
		end
		local function outside(): { KitPart }?
			return {
				{
					name = "Runaway",
					x = 40,
					y = 5,
					z = 40,
					sx = 2,
					sy = 2,
					sz = 2,
					color = { r = 9, g = 9, b = 9 },
					material = "Plastic",
				},
			}
		end

		for _, source in { throwing, nothing, garbage, outside } do
			local hostile: Plan = WorldGenPlan.plan(CityLogic, nil, source)
			assert(
				hostile.meta.total == plan.meta.total,
				`a hostile kit changed the part total ({hostile.meta.total} vs {plan.meta.total})`
			)
			assert(
				hostile.meta.ambienceFallbackCount == hostile.meta.ambienceCount,
				"a hostile kit did not fall back to boxes"
			)
			assert(hostile.meta.landmarkKitCount == 0, "a hostile kit built a landmark")
			assert(hostile.meta.plotCount == plan.meta.plotCount, "a hostile kit moved the plots")
			assert(hostile.meta.landmarkCount == 5, "a hostile kit lost a landmark")
		end
	end)

	t:test("block outlines are sunk and faded to a map hint", function()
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
		local parkOutlines = 0
		for _, outline in outlines do
			local blockId = string.match(outline.name, "^BlockOutline_(B%d%d)$")
			assert(blockId ~= nil, `outline "{outline.name}" is not BlockOutline_<blockId>`)
			assert(not seen[blockId], `block {blockId} has two outlines`)
			seen[blockId] = true

			local row, col = CityLogic.parseBlockId(blockId)
			assert(row ~= nil and col ~= nil, `outline block "{blockId}" is malformed`)
			if isParkBlock(row, col) then
				parkOutlines += 1
				assert(
					isRgb(outline.color, 90, 143, 76),
					`park outline {blockId} is not park green`
				)
				assert(
					outline.transparency == 0.9,
					`park outline {blockId} transparency is {outline.transparency}, expected 0.9`
				)
			else
				local data = CityLogic.districtData(CityLogic.districtForBlock(row, col))
				assert(data ~= nil, `no district data for block {blockId}`)
				local want = starColors[data.stars]
				assert(want ~= nil, `no star colour for {data.stars} stars`)
				assert(
					isRgb(outline.color, want.r, want.g, want.b),
					`outline {blockId} is not the {data.stars}-star tint`
				)
				assert(
					outline.transparency == 0.88,
					`outline {blockId} transparency is {outline.transparency}, expected 0.88`
				)
			end

			assert(
				outline.sx == 56 and outline.sy == 0.15 and outline.sz == 56,
				`outline {blockId} is {outline.sx}x{outline.sy}x{outline.sz}, expected 56x0.15x56`
			)
			-- Sunk onto the block floor (the round-01 plate floated at y 2.2 and read as a slab).
			assert(outline.y == 1.35, `outline {blockId} sits at y {outline.y}, expected 1.35`)
			assert(
				outline.x == (col - 1) * 72 + 28 and outline.z == (row - 1) * 72 + 28,
				`outline {blockId} is not centred on its block`
			)
			assert(outline.material == "Neon", `outline {blockId} is {outline.material}`)
			assert(
				outline.transparency ~= nil and outline.transparency >= 0.85,
				"outline is visible"
			)
		end
		assert(parkOutlines == 4, `{parkOutlines} park outlines, expected 4`)
		for _, blockId in CityLogic.allBlockIds() do
			assert(seen[blockId], `block {blockId} has no outline`)
		end
	end)

	t:test("the slab run starts with B11:S11 at (4, 0.5, 4) and ends with B68:S77", function()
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
		-- B11:S11 is a corner slab: a plot, so the paving part carries the Plot tag too.
		assert(hasTag(first, "Plot"), "the first slab is not a plot")

		local last = parts[plan.meta.slabCount]
		assert(last.name == "B68:S77", `last slab is {last.name}, expected B68:S77`)
		assert(
			last.x == 556 and last.y == 0.5 and last.z == 412,
			`last slab at ({last.x}, {last.y}, {last.z}), expected (556, 0.5, 412)`
		)
	end)

	t:test(
		"every part is a positive-size box with a bounded colour, material and height",
		function()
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
				if part.shape ~= nil then
					-- Cylinder arrived in round-03 with the round clock dials and the roof water tanks.
					assert(
						part.shape == "Block" or part.shape == "Ball" or part.shape == "Cylinder",
						`part {index} has unknown shape "{part.shape}"`
					)
				end
				if part.transparency ~= nil and part.transparency > 0 then
					assert(
						part.collide == nil or part.collide == false,
						`see-through part {index} ({part.name}) would still collide`
					)
				end
				if part.label ~= nil then
					assert(#part.label.text > 0, `part {index} ({part.name}) has an empty label`)
					assert(
						part.label.face == nil or part.label.face == "Top",
						`part {index} has unknown label face "{part.label.face}"`
					)
				end
				assert(part.y > 0, `part {index} ({part.name}) sits at y {part.y}`)
				assert(
					part.y < SLAB_LIMIT,
					`part {index} ({part.name}) is far above the city (y {part.y})`
				)
			end
		end
	)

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
				`{district} slab "{slab.name}" is the wrong colour`
			)
			if district == "Parkside" then
				assert(slab.material == "Grass", `park slab "{slab.name}" is not Grass`)
			else
				assert(slab.material == "Concrete", `slab "{slab.name}" is not Concrete`)
			end
			counts[district] = (counts[district] or 0) + 1
		end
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
			assert(isRgb(road.color, 58, 63, 70), `road "{road.name}" is not asphalt (58, 63, 70)`)
			assert(road.y == 0.25 and road.sy == 1, `road "{road.name}" is not a 1-stud street`)
			assert(road.material == "Asphalt", `road "{road.name}" is {road.material}`)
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
		assert(isRgb(canal.color, 46, 139, 139), `canal is not teal (46, 139, 139)`)
		assert(canal.x > 560, `canal centre x is {canal.x}, expected east of the 560-stud city`)

		local bridges = tagged("Bridge")
		assert(#bridges == 2, `{#bridges} bridges, expected 2`)
		assert(bridges[1].name == "Bridge1", `first bridge is {bridges[1].name}`)
		assert(bridges[2].name == "Bridge4", `second bridge is {bridges[2].name}`)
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
		local spawnPart = spawn :: PartSpec
		local padPart = pad :: PartSpec
		assert(
			spawnPart.sx == 12 and spawnPart.sz == 12,
			`spawn is {spawnPart.sx}x{spawnPart.sz}, expected 12x12`
		)
		assert(
			padPart.sx == 24 and padPart.sz == 24,
			`plaza pad is {padPart.sx}x{padPart.sz}, expected 24x24`
		)
		assert(
			spawnPart.x == 280 and spawnPart.z == 208,
			`spawn at ({spawnPart.x}, {spawnPart.z}), expected (280, 208)`
		)
		assert(isRgb(padPart.color, 217, 164, 65), "plaza pad is not brass")
		assert(spawnPart.y > padPart.y, "spawn does not sit above the plaza pad")
	end)

	t:test("lane dashes are painted on every through road, never inside a junction", function()
		local dashes = 0
		local horizontal, vertical = 0, 0
		for _, part in tagged("RoadMarking") do
			if string.match(part.name, "^Dash") ~= nil then
				dashes += 1
				assert(part.y == 0.77, `dash "{part.name}" sits at y {part.y}, expected 0.77`)
				assert(part.sy == 0.06, `dash "{part.name}" is {part.sy} thick, expected 0.06`)
				assert(isRgb(part.color, 217, 164, 65), `dash "{part.name}" is not brass paint`)
				assert(part.material == "SmoothPlastic", `dash "{part.name}" is {part.material}`)
				assert(part.collide == false, `dash "{part.name}" collides with characters`)

				if string.match(part.name, "^DashH") ~= nil then
					horizontal += 1
					assert(part.sx == 14 and part.sz == 1.1, `dash "{part.name}" is rotated wrong`)
					local roadZ = nearestJunction(part.z)
					assert(math.abs(part.z - roadZ) < 1e-9, `dash "{part.name}" is off the roadway`)
					assert(
						math.abs(part.x - nearestJunction(part.x)) >= 15,
						`dash "{part.name}" is painted inside a junction`
					)
				elseif string.match(part.name, "^DashV") ~= nil then
					vertical += 1
					assert(part.sx == 1.1 and part.sz == 14, `dash "{part.name}" is rotated wrong`)
					local roadX = nearestJunction(part.x)
					assert(math.abs(part.x - roadX) < 1e-9, `dash "{part.name}" is off the roadway`)
					assert(
						math.abs(part.z - nearestJunction(part.z)) >= 15,
						`dash "{part.name}" is painted inside a junction`
					)
				else
					assert(false, `road marking "{part.name}" is neither a dash nor a crossing`)
				end
			end
		end
		assert(dashes == plan.meta.dashCount, `{dashes} dashes, meta says {plan.meta.dashCount}`)
		assert(horizontal == 111, `{horizontal} east-west dashes, expected 111`)
		assert(vertical == 107, `{vertical} north-south dashes, expected 107`)
	end)

	t:test("crosswalks give every interior intersection four three-bar crossings", function()
		local bars = 0
		local crossings: { [string]: number } = {}
		for _, part in tagged("RoadMarking") do
			if string.match(part.name, "^Crosswalk") ~= nil then
				bars += 1
				assert(part.collide == false, `crosswalk bar "{part.name}" collides`)
				assert(part.sy == 0.06, `crosswalk bar "{part.name}" is {part.sy} thick`)
				assert(
					isRgb(part.color, 242, 232, 213),
					`crosswalk bar "{part.name}" is not cream road paint`
				)
				local colKey, rowKey = string.match(part.name, "^Crosswalk[HV]_(%d+)_(%d+)_")
				assert(colKey ~= nil and rowKey ~= nil, `bad crosswalk name "{part.name}"`)
				local junctionX = tonumber(colKey) * 72 - 8
				local junctionZ = tonumber(rowKey) * 72 - 8
				assert(junctionX > 0 and junctionX < 560, `crosswalk at the city edge: {part.name}`)
				assert(junctionZ > 0 and junctionZ < 416, `crosswalk at the city edge: {part.name}`)
				if string.match(part.name, "^CrosswalkH") ~= nil then
					assert(part.sx == 14 and part.sz == 1.6, `bar "{part.name}" is rotated wrong`)
					assert(
						math.abs(math.abs(part.x - junctionX) - 11.5) < 1e-9,
						`bar "{part.name}" is not just outside the junction`
					)
				else
					assert(part.sx == 1.6 and part.sz == 14, `bar "{part.name}" is rotated wrong`)
					assert(
						math.abs(math.abs(part.z - junctionZ) - 11.5) < 1e-9,
						`bar "{part.name}" is not just outside the junction`
					)
				end
				local key = `{colKey}_{rowKey}`
				crossings[key] = (crossings[key] or 0) + 1
			end
		end
		assert(
			bars == plan.meta.crosswalkCount,
			`{bars} bars, meta says {plan.meta.crosswalkCount}`
		)
		assert(bars == 34 * 4 * 3, `{bars} crosswalk bars, expected 34 junctions x 4 x 3`)
		for key, count in crossings do
			assert(count == 12, `junction {key} has {count} bars, expected 4 crossings x 3`)
		end
		for _, part in tagged("RoadMarking") do
			local dx = part.x - 280
			local dz = part.z - 208
			assert(
				math.sqrt(dx * dx + dz * dz) >= 12,
				`marking "{part.name}" is hidden under the plaza pad`
			)
		end
	end)

	t:test("the 2x2 park is grass with 20 trees and 12 brass benches", function()
		local parkSlabs = 0
		for _, slab in tagged("Slab") do
			local row, col = CityLogic.parseSlabId(slab.name)
			assert(row ~= nil and col ~= nil, `slab part "{slab.name}" is not a slab id`)
			if isParkBlock(row, col) then
				parkSlabs += 1
				assert(isRgb(slab.color, 90, 143, 76), `park slab "{slab.name}" is not park green`)
				assert(slab.material == "Grass", `park slab "{slab.name}" is not Grass`)
				assert(not hasTag(slab, "Plot"), `park slab "{slab.name}" is a buyable plot`)
			end
		end
		assert(parkSlabs == 4 * 49, `{parkSlabs} park slabs, expected 196`)

		local trunks, canopies = {}, {}
		local crowns = 0
		for _, part in tagged("ParkTree") do
			local slabId = string.match(part.name, "^ParkTree_(B%d%d:S%d%d)_%d+_")
			assert(slabId ~= nil, `park tree part "{part.name}" carries no slab id`)
			local row, col = CityLogic.parseSlabId(slabId)
			assert(row ~= nil and col ~= nil, `park tree part "{part.name}" has a bad slab id`)
			assert(isParkBlock(row, col), `park tree part "{part.name}" is not in the park`)
			if string.find(part.name, "_Trunk$") ~= nil then
				table.insert(trunks, part)
			elseif string.find(part.name, "_Canopy$") ~= nil then
				table.insert(canopies, part)
			else
				crowns += 1
			end
		end
		assert(#trunks == plan.meta.treeCount, `{#trunks} trunks, expected {plan.meta.treeCount}`)
		assert(#canopies == plan.meta.treeCount, "every tree needs a leaf canopy")
		assert(crowns == plan.meta.treeCount, "every tree needs a crown ball")

		local seats = 0
		for _, part in tagged("ParkBench") do
			if string.find(part.name, "_Seat$") ~= nil then
				seats += 1
				assert(isRgb(part.color, 217, 164, 65), `bench seat "{part.name}" is not brass`)
			end
			assert(part.x > 216 and part.x < 344, `park part "{part.name}" left the park`)
			assert(part.z > 144 and part.z < 272, `park part "{part.name}" left the park`)
		end
		assert(
			seats == plan.meta.benchCount,
			`{seats} bench seats, expected {plan.meta.benchCount}`
		)

		-- Nothing sellable (plot, plate, shop, landmark) may grow inside the park.
		for _, part in parts do
			local slab = slabOf(part)
			if slab ~= nil and not hasTag(part, "ParkTree") and not hasTag(part, "ParkBench") then
				local row, col = CityLogic.parseSlabId(slab)
				assert(row ~= nil and col ~= nil, `"{part.name}" has a bad slab id`)
				assert(not isParkBlock(row, col), `"{part.name}" grew in the park`)
			end
		end
	end)

	t:test("docks: three canal piers, bridge lamps and the RailStation across the water", function()
		local canal = findByTag("Canal")
		assert(canal ~= nil, "no part is tagged Canal")
		local canalWest = canal.x - canal.sx / 2
		local canalEast = canal.x + canal.sx / 2
		assert(canalWest == 576, `canal west bank is {canalWest}, expected 576`)
		assert(canalEast == 608, `canal east bank is {canalEast}, expected 608`)

		local planks, moorings = 0, 0
		for _, part in tagged("Pier") do
			if string.find(part.name, "_Plank") ~= nil then
				planks += 1
				assert(part.material == "WoodPlanks", `pier "{part.name}" is {part.material}`)
				assert(
					part.x - part.sx / 2 >= canalWest - 0.001 and part.x + part.sx / 2 <= canalEast,
					`pier "{part.name}" is not over the canal`
				)
			else
				moorings += 1
				assert(part.material == "Metal", `mooring "{part.name}" is {part.material}`)
			end
		end
		assert(planks == 9, `{planks} pier planks, expected 3 piers x 3`)
		assert(moorings == 6, `{moorings} mooring posts, expected 3 piers x 2`)

		local rail = tagged("RailStation")
		assert(#rail == plan.meta.dockCount - 15, "dock parts disagree with the RailStation tag")
		local lamps, heads, tracks, signPlate = 0, 0, 0, 0
		for _, part in rail do
			assert(part.x >= 568, `rail part "{part.name}" at x {part.x} is not by the canal`)
			if string.find(part.name, "_Pole$") ~= nil then
				lamps += 1
				assert(isRgb(part.color, 217, 164, 65), `brass lamp "{part.name}" is not brass`)
			elseif string.find(part.name, "_Head$") ~= nil then
				heads += 1
				assert(part.material == "Neon", `lamp head "{part.name}" is {part.material}`)
			elseif string.find(part.name, "_Track") ~= nil then
				tracks += 1
			elseif part.name == "RailStation_SignPlate" then
				signPlate += 1
				assert(part.label ~= nil, "the station sign has no text")
				local label = part.label :: LabelSpec
				assert(label.text == "LEON CENTRAL", `station sign reads "{label.text}"`)
				assert(label.face == nil, "the station sign must keep its two vertical faces")
			end
		end
		assert(lamps == 6, `{lamps} brass lamp posts, expected 4 bridge + 2 platform`)
		assert(heads == lamps, `{heads} lamp heads for {lamps} posts`)
		assert(tracks == 2, `{tracks} rail tracks, expected 2`)
		assert(signPlate == 1, "expected exactly one station sign plate")
	end)

	t:test("the ambience/landmark map is queryable per slab (placement guards)", function()
		local ambienceSlabs: { [string]: boolean } = {}
		local landmarkSlabs: { [string]: boolean } = {}
		for _, part in tagged("Ambience") do
			local slab = slabOf(part)
			if slab ~= nil then
				ambienceSlabs[slab] = true
			end
		end
		for _, part in tagged("Landmark") do
			local slab = slabOf(part)
			if slab ~= nil then
				landmarkSlabs[slab] = true
			end
		end
		for slab in ambienceSlabs do
			assert(
				WorldGenPlan.isAmbienceSlab(slab, CityLogic),
				`{slab} is not reported as ambience`
			)
			assert(not WorldGenPlan.isLandmarkSlab(slab, CityLogic), `{slab} is a landmark too`)
		end
		for slab in landmarkSlabs do
			assert(
				WorldGenPlan.isLandmarkSlab(slab, CityLogic),
				`{slab} is not reported as landmark`
			)
			assert(
				not WorldGenPlan.isAmbienceSlab(slab, CityLogic),
				`{slab} is an ambience slab too`
			)
		end
		assert(
			not WorldGenPlan.isAmbienceSlab("B11:S11", CityLogic),
			"a corner plot is reported as an ambience slab"
		)
		assert(
			not WorldGenPlan.isLandmarkSlab("B11:S11", CityLogic),
			"a corner plot is reported as a landmark"
		)
	end)

	t:test("the plan is deterministic: two calls give identical parts", function()
		local again: Plan = WorldGenPlan.plan(CityLogic)
		assert(#again.parts == #parts, `{#again.parts} parts on the second call, {#parts} first`)
		for index = 1, #parts do
			assert(
				signature(again.parts[index]) == signature(parts[index]),
				`part {index} differs between calls`
			)
		end
		local firstMeta, secondMeta = plan.meta, again.meta
		assert(
			firstMeta.plotCount == secondMeta.plotCount
				and firstMeta.ambienceCount == secondMeta.ambienceCount
				and firstMeta.ambiencePartCount == secondMeta.ambiencePartCount
				and firstMeta.landmarkCount == secondMeta.landmarkCount
				and firstMeta.landmarkPartCount == secondMeta.landmarkPartCount
				and firstMeta.kerbCount == secondMeta.kerbCount
				and firstMeta.carpetCount == secondMeta.carpetCount
				and firstMeta.carpetLabelCount == secondMeta.carpetLabelCount
				and firstMeta.markingCount == secondMeta.markingCount
				and firstMeta.treeCount == secondMeta.treeCount
				and firstMeta.benchCount == secondMeta.benchCount
				and firstMeta.dockCount == secondMeta.dockCount
				and firstMeta.roofDetailCount == secondMeta.roofDetailCount
				and firstMeta.roofCapCount == secondMeta.roofCapCount
				and firstMeta.roofClusterCount == secondMeta.roofClusterCount
				and firstMeta.roofSlateCount == secondMeta.roofSlateCount
				and firstMeta.roofShingleCount == secondMeta.roofShingleCount
				and firstMeta.roofTarCount == secondMeta.roofTarCount
				and firstMeta.roofYawCount == secondMeta.roofYawCount
				and firstMeta.horizonCount == secondMeta.horizonCount
				and firstMeta.shorelineCount == secondMeta.shorelineCount
				and firstMeta.total == secondMeta.total,
			"meta differs between calls"
		)
	end)
end
