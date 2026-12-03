--!strict
-- tests/building_kit.spec.luau
-- Contract for src/shared/BuildingKit.luau: the deterministic archetype building kit (LTY-23,
-- GAME_SPEC §7 — 12–48 stud buildings on an 8x8 slab, palette from ADR-014, per-instance seeded
-- variation so no two bakeries look identical).
--
-- Pins: all 12 catalog archetypes build a valid multi-part model, one distinct roof silhouette per
-- archetype family, the slab footprint invariant (nothing past ±4 studs), the 12..48 height band
-- under ±25% jitter, hue jitter bounds, the brass door / Neon sign / glass windows, the night-venue
-- terracotta roof, variation determinism (same seed → identical plan, different seeds → different
-- plans), the identity/catalog tone cross-check, and the fillerSpec contract the V2 world builder
-- consumes.
--
-- Round-02 (street readability) pins, on top of the above:
--   * planFor(archetypeId, seed, {maxStuds}) — the entry point the V2 world builder calls for the
--     ambience shops — clamps the body height for the six ambience ids AND the game archetypes,
--     recomputes the storeys to fit, anchors at the origin, and never throws on junk input.
--   * facade orientation: facadeYaw()/plan() turn the shopfront to the nearest block edge for
--     corner / edge / interior slabs (ties to +Z), and every part carries the `yaw` the engine
--     drawer applies about the slab centre.
--   * signage: every archetype hangs a fascia board over the shopfront carrying its upper-cased
--     name in cream on a brick/brass board, and an intersection-adjacent slab adds the cross-street
--     blade board.
--   * facade depth: window and shopfront glass sit 0.3 studs behind their sill/head bars, and the
--     seeded ground-floor arrangement moves the door left / centre / right.
--
-- Runs headless via `lune run tools/test.luau leon-tycoon`. The engine half
-- (src/server/systems/BuildingsSystem.luau) needs Instances, so it is a Studio playtest.
--
-- Round-03 (archetype visual identity + guaranteed uniqueness, the user requirement that extends
-- LTY-23) pins, on top of all of the above:
--   * Catalog.identity() — 18 ids (12 game archetypes + 6 ambience ids), each with a §7 palette
--     accent, a signature marker, a ground style and a roof family. No two share an accent+marker
--     pair, and inside one accent family the marks differ, so two archetypes are never confusable.
--   * the drawn plan carries that identity: a "FasciaBand" in the EXACT accent colour and one small
--     signature mark (<= 1.2 studs, brass-framed, centered above the fascia, under the Neon board).
--   * the six marks draw six different silhouettes; every id sharing a mark draws the same one.
--   * identity is CONSTANT per archetype across slabs, while height / hue / door position vary.
--   * uniqueness across the real 2,352-slab layout: zero identical plans for 4 archetypes spanning
--     the §7 height band, plus diversity floors (>= 8 half-stud heights where the band allows it,
--     >= 5 ground-floor arrangements city-wide).
--
-- Round-08 (SIGNAGE TECHNOLOGY, the round that finally made a name survive a capture) pins:
--   * every one of the 18 identities - the 12 Catalog archetypes AND the 6 ambience-only ids
--     WorldGenPlan sprinkles on empty plots - emits, next to the painted fascia board, a
--     `billboard` name tag: the SAME string as the board, 6 x 1.5 STUDS (a BillboardGui's Size
--     scale components are world extents, so the sign stays proportional while its glyphs render
--     at SCREEN resolution), MaxDistance 150, white caps on a semi-transparent slate plate, and a
--     lift that clears the shop's own Neon board (never under the documented 2-stud floor);
--   * every one of them ALSO emits a `roofTag` - the same name hung above the whole silhouette, so
--     no part of the building can occlude the one layer an OCR pass reads;
--   * D19: no blank glowing boxes. The Neon board and the night trade's rooftop board carry the
--     shop name too, so an ambience shop is as named as a player's business;
--   * the ambience rung (BuildingKit.planFor with a height ceiling, the call WorldGenPlan makes for
--     every NPC shop) carries the same two tags, so the street read never differs between a
--     player's shop and the NPC shop next door;
--   * tag text is VERBATIM and constant per archetype across slabs (the critic transcribes the
--     archetype, not a generic label), and no two archetypes share one.
--
-- Why a BillboardGui and not a bigger SurfaceGui: four rounds of OCR + three VLMs read ZERO shop
-- names off painted boards at 15..40 studs while reading awnings and two-band walls in the same
-- frames. A BillboardGui's TextLabel is rasterised at SCREEN resolution, so compression cannot
-- smear the glyphs - a different renderer, not a bigger board.

type Rgb = { r: number, g: number, b: number }

type LabelSpec = {
	text: string,
	face: string?,
	ink: Rgb?,
	pixelsPerStud: number?,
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
	yaw: number?,
	shape: string?,
	roll: number?,
	label: LabelSpec?,
	-- Round-08: the screen-resolution name sign over this part, and the same name above the roof.
	billboard: BillboardSpec?,
	roofTag: BillboardSpec?,
}

--- Round-08: the name tag a plan carries (mirrors BuildingKit.BillboardSpec). The kit says WHAT to
--- write and WHERE; the engine drawer builds the BillboardGui.
type BillboardSpec = {
	text: string,
	-- Stud extents: a BillboardGui's Size scale components ARE world (stud) extents.
	sizeX: number,
	sizeY: number,
	-- Studs above the anchor part's centre (StudsOffset.Y).
	offsetY: number,
	-- Studs at which the engine fades it (BillboardGui.MaxDistance).
	maxDistance: number,
	ink: Rgb?,
	backing: Rgb?,
	backingAlpha: number?,
}

type PlanMeta = {
	height: number,
	footprint: number,
	roofShape: string,
	windowPattern: string,
	floors: number,
	topY: number,
	yaw: number,
	bladeSign: boolean,
	doorOffset: number,
	marker: string,
	identityAccent: Rgb,
}

type Plan = {
	parts: { PartSpec },
	meta: PlanMeta,
}

type ArchetypeView = {
	id: string,
	name: string,
	window: string,
}

type FillerSpec = {
	heightStuds: number,
	wallColor: Rgb,
	roofColor: Rgb,
	roofShape: string,
	windowPattern: string,
}

local ROOF_SHAPES: { [string]: boolean } = {
	flat = true,
	parapet = true,
	pitched = true,
	awning = true,
	mansard = true,
	tower = true,
}

local WINDOW_PATTERNS: { [string]: boolean } = { band = true, pair = true, trio = true }

-- The archetype → roof family table the kit promises (GAME_SPEC §7: "distinct roof shape per
-- archetype family"). A failure here means an archetype lost its identity.
local EXPECTED_ROOF: { [string]: string } = {
	Bakery = "pitched",
	Grocer = "parapet",
	Cafe = "awning",
	Butcher = "pitched",
	Newsstand = "flat",
	Diner = "awning",
	ClothesStore = "parapet",
	BookStore = "mansard",
	Bar = "awning",
	Cinema = "parapet",
	Theatre = "mansard",
	Hotel = "tower",
}

-- The part that must exist for each roof family to be visually distinct from the others.
local ROOF_SIGNATURE_PART: { [string]: string } = {
	flat = "RoofUnit",
	parapet = "CopingFront",
	pitched = "Ridge",
	awning = "Awning1",
	mansard = "DormerL",
	tower = "Spire",
}

return function(t, m)
	local BuildingKit = m["game/BuildingKit"]
	local CityLogic = m["game/CityLogic"]
	local Catalog = m["game/Catalog"]

	-- The plan takes an injected layout (shared modules stay require-free), so bind CityLogic
	-- once, exactly as BuildingsSystem does at boot.
	BuildingKit.bind(CityLogic)

	local SLAB = "B12:S34"
	local PALETTE_SLATE: Rgb = { r = 74, g = 85, b = 104 }
	local PALETTE_CREAM: Rgb = { r = 242, g = 232, b = 213 }
	local PALETTE_BRICK: Rgb = { r = 181, g = 72, b = 47 }
	local PALETTE_BRASS: Rgb = { r = 217, g = 164, b = 65 }

	--- Every catalog archetype id, in catalog order (permit 8 unlocks all 12).
	local function allIds(): { string }
		return Catalog.unlockedAt(8)
	end

	local function archetype(id: string): ArchetypeView
		local row = Catalog.get(id)
		assert(row ~= nil, `catalog has no archetype "{id}"`)
		return { id = row.id, name = row.name, window = row.window }
	end

	local function planFor(id: string, slabId: string, stars: number): Plan
		return BuildingKit.plan(archetype(id), slabId, stars)
	end

	--- The plan of one archetype across a spread of slab ids (districts, slabs, hashes).
	--- Slab ids are `B<row><col>:S<x><y>` with row 1..6, col 1..8, x/y 1..7 (CityLogic.parseSlabId).
	local function sampleSlabs(): { string }
		local out: { string } = {}
		for index = 1, 20 do
			local row = index % 6 + 1
			local col = index % 8 + 1
			local x = index % 7 + 1
			local y = (index * 3) % 7 + 1
			table.insert(out, `B{row}{col}:S{x}{y}`)
			local row2 = (index * 5) % 6 + 1
			local col2 = (index * 3) % 8 + 1
			local x2 = (index * 2) % 7 + 1
			local y2 = (index * 5) % 7 + 1
			table.insert(out, `B{row2}{col2}:S{x2}{y2}`)
		end
		return out
	end

	local function partsNamed(plan: Plan, name: string): { PartSpec }
		local out: { PartSpec } = {}
		for _, part in plan.parts do
			if part.name == name then
				table.insert(out, part)
			end
		end
		return out
	end

	local function partNamed(plan: Plan, name: string): PartSpec?
		for _, part in plan.parts do
			if part.name == name then
				return part
			end
		end
		return nil
	end

	local function partsTagged(plan: Plan, tag: string): { PartSpec }
		local out: { PartSpec } = {}
		for _, part in plan.parts do
			for _, entry in part.tags do
				if entry == tag then
					table.insert(out, part)
					break
				end
			end
		end
		return out
	end

	local function hasTag(part: PartSpec, tag: string): boolean
		for _, entry in part.tags do
			if entry == tag then
				return true
			end
		end
		return false
	end

	local function isRgb(color: Rgb, r: number, g: number, b: number): boolean
		return color.r == r and color.g == g and color.b == b
	end

	--- Near a palette colour, within the seed's ±4% hue jitter (4% of 255 ≈ 11).
	local function near(color: Rgb, base: Rgb, tolerance: number): boolean
		return math.abs(color.r - base.r) <= tolerance
			and math.abs(color.g - base.g) <= tolerance
			and math.abs(color.b - base.b) <= tolerance
	end

	--- True when the two part volumes share space (with a small tolerance, so parts that merely
	--- abut are not reported).
	local function overlaps(a: PartSpec, b: PartSpec): boolean
		local function axis(pa: number, sa: number, pb: number, sb: number): boolean
			return math.abs(pa - pb) < (sa + sb) / 2 - 0.01
		end
		return axis(a.x, a.sx, b.x, b.sx)
			and axis(a.y, a.sy, b.y, b.sy)
			and axis(a.z, a.sz, b.z, b.sz)
	end

	local function partSignature(part: PartSpec): string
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
		}, "|")
	end

	local function planSignature(plan: Plan): string
		local parts: { string } = {}
		for _, part in plan.parts do
			table.insert(parts, partSignature(part))
		end
		table.insert(parts, `meta:{plan.meta.height}:{plan.meta.floors}:{plan.meta.roofShape}`)
		table.insert(parts, `:{plan.meta.windowPattern}:{plan.meta.topY}`)
		return table.concat(parts, "\n")
	end

	local function fillerSignature(spec: FillerSpec): string
		return table.concat({
			tostring(spec.heightStuds),
			tostring(spec.wallColor.r),
			tostring(spec.wallColor.g),
			tostring(spec.wallColor.b),
			tostring(spec.roofColor.r),
			tostring(spec.roofColor.g),
			tostring(spec.roofColor.b),
			spec.roofShape,
			spec.windowPattern,
		}, "|")
	end

	--- Turn a slab-local (dx, dz) by a yaw in degrees — the same turn the engine drawer applies to a
	--- part's offset from the slab centre (BuildingsSystem.createPart).
	local function rotateOffset(dx: number, dz: number, yaw: number): (number, number)
		local radians = math.rad(yaw)
		local cos = math.cos(radians)
		local sin = math.sin(radians)
		return dx * cos + dz * sin, -dx * sin + dz * cos
	end

	--- A fake 7x7 block ("T<x>:<y>", x/y 1..7). The kit only asks a layout for the slab centre, the
	--- block-local slab index and the block edge length, so the facade-direction contract can be
	--- proven without CityLogic (and on a grid CityLogic does not use).
	local function fakeLayout()
		local side = 7
		local function index(slabId: string): (number, number)
			local xText, yText = string.match(slabId, "^T(%d+):(%d+)$")
			local x = tonumber(xText) or 1
			local y = tonumber(yText) or 1
			return x, y
		end
		return {
			SLABS_PER_SIDE = side,
			slabCenterWorld = function(slabId: string): (number, number)
				local x, y = index(slabId)
				return (x - 0.5) * 8, (y - 0.5) * 8
			end,
			parseSlabId = function(slabId: string): (number?, number?, number?, number?)
				local x, y = index(slabId)
				return 1, 1, x, y
			end,
		}
	end

	--- How many slabs a block position is from each of the block's four road edges.
	local function edgeDistances(x: number, y: number, side: number): { [string]: number }
		return {
			west = x,
			east = side + 1 - x,
			north = y,
			south = side + 1 - y,
		}
	end

	-- World direction of each block edge (+Z is south, matching CityLogic's row-to-z mapping).
	local EDGE_DIRECTION: { [string]: { number } } = {
		west = { -1, 0 },
		east = { 1, 0 },
		north = { 0, -1 },
		south = { 0, 1 },
	}

	--- The block edge a slab-local point ends up pointing at, once the plan's yaw is applied.
	local function facingEdge(plan: Plan, part: PartSpec, centerX: number, centerZ: number): string
		local dx, dz = rotateOffset(part.x - centerX, part.z - centerZ, plan.meta.yaw)
		if math.abs(dx) > math.abs(dz) then
			return if dx > 0 then "east" else "west"
		end
		return if dz > 0 then "south" else "north"
	end

	t:test("all 12 archetypes build a valid multi-part model on the 8x8 slab", function()
		local ids = allIds()
		assert(#ids == 12, `catalog exposes {#ids} archetypes, LTY-23 needs 12`)

		for _, id in ids do
			local plan = planFor(id, SLAB, 2)
			assert(
				#plan.parts >= 20,
				`{id} plan has only {#plan.parts} parts - no archetype detail`
			)

			local body = partNamed(plan, "Body")
			assert(body ~= nil, `{id} has no Body part`)
			local door = partNamed(plan, "Door")
			assert(door ~= nil, `{id} has no Door part`)
			local sign = partNamed(plan, "Sign")
			assert(sign ~= nil, `{id} has no Sign part`)

			assert(plan.meta.footprint == 8, `{id} footprint is {plan.meta.footprint}, expected 8`)
			assert(
				plan.meta.height >= 12 and plan.meta.height <= 48,
				`{id} height {plan.meta.height} is outside the §7 12..48 band`
			)
			assert(plan.meta.floors >= 1, `{id} has no upper floor`)
			assert(plan.meta.topY > plan.meta.height, `{id} roof does not rise above the body`)
			assert(
				ROOF_SHAPES[plan.meta.roofShape] == true,
				`{id} roof shape "{plan.meta.roofShape}" is not a kit roof family`
			)
			assert(
				WINDOW_PATTERNS[plan.meta.windowPattern] == true,
				`{id} window pattern "{plan.meta.windowPattern}" is not a kit pattern`
			)

			local seen: { [string]: boolean } = {}
			for _, part in plan.parts do
				assert(not seen[part.name], `{id} has two parts named "{part.name}"`)
				seen[part.name] = true
				assert(
					part.sx > 0 and part.sy > 0 and part.sz > 0,
					`{id} {part.name} has no volume`
				)
				assert(part.y >= 1, `{id} {part.name} starts below the slab top (y = {part.y})`)
				assert(hasTag(part, "Building"), `{id} {part.name} is not tagged Building`)
			end
		end
	end)

	t:test("nothing leaves the 8x8 slab: every part sits inside ±4 studs", function()
		local centerX, centerZ = CityLogic.slabCenterWorld(SLAB)
		for _, id in allIds() do
			for _, stars in { 1, 4 } do
				local plan = planFor(id, SLAB, stars)
				for _, part in plan.parts do
					assert(
						math.abs(part.x - centerX) <= 4,
						`{id} {part.name} x offset is {part.x - centerX}, outside ±4`
					)
					assert(
						math.abs(part.z - centerZ) <= 4,
						`{id} {part.name} z offset is {part.z - centerZ}, outside ±4`
					)
					assert(
						part.sx <= 8 and part.sz <= 8,
						`{id} {part.name} is {part.sx}x{part.sz} - wider than the slab`
					)
				end
			end
		end
	end)

	t:test("every archetype family has its own roof silhouette", function()
		for id, expected in EXPECTED_ROOF do
			local plan = planFor(id, SLAB, 3)
			assert(
				plan.meta.roofShape == expected,
				`{id} roof is "{plan.meta.roofShape}", expected "{expected}"`
			)
			local marker = ROOF_SIGNATURE_PART[expected]
			assert(marker ~= nil, `no signature part defined for roof family "{expected}"`)
			assert(
				partNamed(plan, marker) ~= nil,
				`{id} claims a {expected} roof but has no "{marker}" part`
			)
			local roofParts = partsTagged(plan, "Roof")
			assert(#roofParts >= 1, `{id} has no part tagged Roof`)
		end
	end)

	t:test(
		"signature details: a chimney on the baker shops, a rooftop board on night venues",
		function()
			local chimneys: { [string]: boolean } = { Bakery = true, Butcher = true }
			local roofSigns: { [string]: boolean } = { Diner = true, Bar = true, Cinema = true }
			for _, id in allIds() do
				local plan = planFor(id, SLAB, 2)
				local chimney = partNamed(plan, "Chimney")
				local roofSign = partNamed(plan, "RoofSign")
				assert(
					(chimney ~= nil) == (chimneys[id] == true),
					`{id} chimney presence is wrong (GAME_SPEC §7 archetype identity)`
				)
				assert(
					(roofSign ~= nil) == (roofSigns[id] == true),
					`{id} rooftop sign presence is wrong (GAME_SPEC §7 archetype identity)`
				)
				if chimney ~= nil then
					assert(
						chimney.y + chimney.sy / 2 > BuildingKit.SLAB_TOP_Y + plan.meta.height,
						`{id} chimney does not clear the roofline`
					)
				end
				if roofSign ~= nil then
					assert(roofSign.material == "Neon", `{id} rooftop sign is not neon`)
					assert(
						roofSign.y - roofSign.sy / 2 > BuildingKit.SLAB_TOP_Y + plan.meta.height,
						`{id} rooftop sign is not above the roof`
					)
					assert(hasTag(roofSign, "Sign"), `{id} rooftop sign is not tagged Sign`)
				end
			end
		end
	)

	t:test("the kit's day/night tone agrees with the catalog window column", function()
		for _, id in allIds() do
			local row = Catalog.get(id)
			assert(row ~= nil, `catalog lost "{id}"`)
			local expected = if row.window == "day" then "day" else "night"
			local identity = BuildingKit.identityFor(id)
			assert(
				identity.tone == expected,
				`{id} tone is "{identity.tone}", catalog window is "{row.window}"`
			)
		end
	end)

	t:test("base heights follow §7 and jitter stays inside 12..48", function()
		local expected: { [string]: number } = {
			Bakery = 14,
			Grocer = 14,
			Cafe = 14,
			Newsstand = 14,
			Butcher = 14,
			BookStore = 14,
			Diner = 20,
			Bar = 20,
			ClothesStore = 20,
			Cinema = 32,
			Theatre = 40,
			Hotel = 48,
		}
		for id, want in expected do
			local got = BuildingKit.heightFor(id)
			assert(got == want, `heightFor("{id}") is {got}, expected {want}`)
		end
		assert(BuildingKit.heightFor("Submarine") == 14, "an unknown archetype is not 14 studs")

		local slabIds = sampleSlabs()
		for id in expected do
			local base = BuildingKit.heightFor(id)
			-- ±25% jitter, then clamped into §7's 12..48 band (a 14-stud shop cannot go below 12).
			local low = math.max(12, base * 0.75 - 1)
			local high = math.min(48, base * 1.25 + 1)
			local heights: { [number]: number } = {}
			local distinct = 0
			local differs = false
			local minSeen, maxSeen = math.huge, -math.huge
			for _, slabId in slabIds do
				local height = planFor(id, slabId, 2).meta.height
				minSeen = math.min(minSeen, height)
				maxSeen = math.max(maxSeen, height)
				assert(
					height >= 12 and height <= 48,
					`{id} on {slabId} is {height} studs, outside 12..48`
				)
				assert(
					height >= low and height <= high,
					`{id} on {slabId} is {height} studs, more than ±25% off the {base} base`
				)
				if heights[height] == nil then
					heights[height] = 0
					distinct += 1
				end
				if height ~= base then
					differs = true
				end
			end
			assert(distinct >= 2, `{id} always builds the same height - no height jitter`)
			assert(differs, `{id} never leaves its base height - jitter is not wired`)
			-- The band had to be STRENGTHENED to ±25% (round-02 gap: neighbours read as clones), so a
			-- 20-stud archetype must be seen more than 15% off its base in a 40-slab sample.
			assert(
				maxSeen >= base * 1.15 - 0.001 or minSeen <= base * 0.85 + 0.001,
				`{id} only spans {minSeen}..{maxSeen} studs around {base} - jitter is still ±15%`
			)
		end
	end)

	t:test("hue jitter is ±4% per channel and differs per instance", function()
		local slabIds = sampleSlabs()
		local bodies: { Rgb } = {}
		for _, slabId in slabIds do
			local body = partNamed(planFor("Grocer", slabId, 1), "Body")
			assert(body ~= nil, "no Body part")
			-- Cream ±4%: 4% of 242 is ~10, allow 12 for rounding.
			assert(
				near(body.color, PALETTE_CREAM, 12),
				`Grocer wall on {slabId} is ({body.color.r}, {body.color.g}, {body.color.b}), not cream ±4%`
			)
			table.insert(bodies, body.color)
		end
		local distinct = 0
		local seen: { [string]: boolean } = {}
		for _, color in bodies do
			local key = `{color.r}:{color.g}:{color.b}`
			if not seen[key] then
				seen[key] = true
				distinct += 1
			end
		end
		assert(distinct >= 2, "every Grocer on every slab has the same wall colour")
	end)

	t:test("walls are cream up to ★3 and slate from ★4", function()
		local function bodyColor(stars: number): Rgb
			local body = partNamed(planFor("Grocer", SLAB, stars), "Body")
			assert(body ~= nil, "no Body part")
			return body.color
		end
		for _, stars in { 1, 2, 3 } do
			assert(near(bodyColor(stars), PALETTE_CREAM, 12), `★{stars} wall is not cream`)
		end
		for _, stars in { 4, 5 } do
			assert(near(bodyColor(stars), PALETTE_SLATE, 12), `★{stars} wall is not slate`)
		end
		assert(isRgb(BuildingKit.wallColor(1), 242, 232, 213), "wallColor(1) is not cream #F2E8D5")
		assert(isRgb(BuildingKit.wallColor(4), 74, 85, 104), "wallColor(4) is not slate #4A5568")
	end)

	t:test("night venues roof in terracotta, day shops in slate", function()
		for _, slabId in { "B11:S11", "B22:S33", "B34:S12" } do
			local dinerRoof = partNamed(planFor("Diner", slabId, 2), "Roof")
			assert(dinerRoof ~= nil, "the Diner plan has no roof slab")
			assert(near(dinerRoof.color, PALETTE_BRICK, 12), `Diner roof on {slabId} is not brick`)

			local bakeryRoof = partNamed(planFor("Bakery", slabId, 2), "RoofTier1")
			assert(bakeryRoof ~= nil, "the Bakery plan has no pitched roof")
			assert(
				near(bakeryRoof.color, PALETTE_SLATE, 12),
				`Bakery roof on {slabId} is not slate`
			)
			assert(
				bakeryRoof.material == "RoofShingles",
				`Bakery roof material is {bakeryRoof.material}, expected RoofShingles`
			)
		end
	end)

	t:test("the door is brass on the +z facade and tagged Door (the prompt part)", function()
		local plan = planFor("Cafe", SLAB, 1)
		local doors = partsNamed(plan, "Door")
		assert(#doors == 1, `the Cafe plan has {#doors} Door parts, expected exactly 1`)
		local door = doors[1]
		assert(door ~= nil, "no Door part")
		assert(
			isRgb(door.color, PALETTE_BRASS.r, PALETTE_BRASS.g, PALETTE_BRASS.b)
				or door.material == "Glass",
			"a shop door is neither brass nor a glazed lobby door"
		)
		assert(hasTag(door, "Door"), "the door is not tagged Door")
		local base = BuildingKit.SLAB_TOP_Y
		assert(door.y == base + 2.5, `door centre y is {door.y}, expected {base + 2.5}`)
		assert(door.sy >= 5, `door is {door.sy} studs tall - an R15 character cannot pass`)
		local _, centerZ = CityLogic.slabCenterWorld(SLAB)
		assert(door.z > centerZ, "the door is not on the +z front face")

		-- Day shops wear a wooden brass door; the venues with a lobby get glazed double doors.
		local shopDoor = partNamed(planFor("Bakery", SLAB, 1), "Door")
		assert(shopDoor ~= nil, "the Bakery has no door")
		assert(shopDoor.material == "WoodPlanks", `shop door material is {shopDoor.material}`)
		local lobbyDoor = partNamed(planFor("Hotel", SLAB, 1), "Door")
		assert(lobbyDoor ~= nil, "the Hotel has no door")
		assert(lobbyDoor.material == "Glass", `lobby door material is {lobbyDoor.material}`)
	end)

	t:test("windows: glass panes on every upper floor plus the shopfront", function()
		local hotel = planFor("Hotel", SLAB, 3)
		local bakery = planFor("Bakery", SLAB, 3)
		local hotelWindows = partsTagged(hotel, "Window")
		local bakeryWindows = partsTagged(bakery, "Window")
		assert(#hotelWindows > #bakeryWindows, "the Hotel has no more windows than a Bakery")
		assert(#hotelWindows >= hotel.meta.floors * 3, "the Hotel's window rows are missing")

		for _, part in hotelWindows do
			assert(
				part.material == "Glass",
				`{part.name} material is {part.material}, expected Glass`
			)
			assert(
				isRgb(part.color, 217, 232, 242),
				`{part.name} is ({part.color.r}, {part.color.g}, {part.color.b}), expected #D9E8F2`
			)
		end

		-- The shopfront panes flank the door on the ground floor.
		local shopPanes = partsNamed(bakery, "ShopPaneL")
		assert(#shopPanes == 1, "the Bakery has no left shopfront pane")
		local pane = shopPanes[1]
		assert(pane ~= nil, "no shopfront pane")
		assert(pane.sx > 1, `shopfront pane is only {pane.sx} studs wide`)

		-- Every storey carries one window row plus one window per side wall.
		for floor = 1, bakery.meta.floors do
			assert(
				partNamed(bakery, `Band{floor}`) ~= nil,
				`the Bakery is missing its floor {floor} string course`
			)
			assert(
				partNamed(bakery, `Window{floor}_1`) ~= nil,
				`the Bakery is missing its floor {floor} window row`
			)
			assert(
				partNamed(bakery, `SideWindow{floor}L`) ~= nil
					and partNamed(bakery, `SideWindow{floor}R`) ~= nil,
				`the Bakery is missing its floor {floor} side windows`
			)
		end
	end)

	t:test("the sign is a Neon board over the shopfront, marquee-sized for venues", function()
		local bakerySign = partNamed(planFor("Bakery", SLAB, 2), "Sign")
		assert(bakerySign ~= nil, "the Bakery has no sign")
		assert(bakerySign.material == "Neon", `sign material is {bakerySign.material}`)
		assert(bakerySign.sx == 4.2, `shop sign is {bakerySign.sx} wide, expected 4.2`)
		assert(bakerySign.y > BuildingKit.SLAB_TOP_Y + 5.6, "the sign is not above the shopfront")
		assert(
			near(bakerySign.color, PALETTE_BRASS, 12) or bakerySign.color.g > 100,
			"odd sign colour"
		)

		local cinemaSign = partNamed(planFor("Cinema", SLAB, 2), "Sign")
		assert(cinemaSign ~= nil, "the Cinema has no sign")
		assert(
			cinemaSign.sx == 6.4,
			`marquee sign is {cinemaSign.sx} wide, expected 6.4 (Cinema/Theatre marquee)`
		)
		assert(
			partNamed(planFor("Cinema", SLAB, 2), "SignFrame") ~= nil,
			"the sign is not mounted on a frame"
		)
	end)

	t:test("the sign board never overlaps a window pane", function()
		for _, slabId in { "B12:S34", "B45:S21", "B63:S17" } do
			for _, id in allIds() do
				local plan = planFor(id, slabId, 2)
				local sign = partNamed(plan, "Sign")
				assert(sign ~= nil, `{id} has no sign`)
				for _, window in partsTagged(plan, "Window") do
					assert(
						not overlaps(sign, window),
						`{id} on {slabId}: the sign covers "{window.name}"`
					)
				end
			end
		end
	end)

	t:test("the awning canopy clears the door and the shopfront glass", function()
		for _, id in { "Bakery", "Cafe", "Diner", "Bar" } do
			for _, slabId in { "B12:S34", "B45:S21", "B63:S17" } do
				local plan = planFor(id, slabId, 2)
				for index = 1, 5 do
					local stripe = partNamed(plan, `Awning{index}`)
					assert(stripe ~= nil, `{id} on {slabId} has no awning stripe {index}`)
					for _, other in plan.parts do
						if other.name == "Door" or hasTag(other, "Window") then
							assert(
								not overlaps(stripe, other),
								`{id} on {slabId}: awning stripe {index} cuts "{other.name}"`
							)
						end
					end
				end
			end
		end
	end)

	t:test("the plan is deterministic: the same (archetype, slab) is identical", function()
		local first = planFor("Hotel", SLAB, 5)
		local again = planFor("Hotel", SLAB, 5)
		assert(planSignature(again) == planSignature(first), "two calls for one slab differ")
		assert(
			BuildingKit.seedFor("Hotel", SLAB) == BuildingKit.seedFor("Hotel", SLAB),
			"seedFor is unstable"
		)

		-- The seed is derived from BOTH inputs: same slab, other archetype, other variation seed.
		assert(
			BuildingKit.seedFor("Hotel", SLAB) ~= BuildingKit.seedFor("Bar", SLAB),
			"the variation seed ignores the archetype"
		)
	end)

	t:test("different seeds give different buildings of the same archetype", function()
		local slabIds = sampleSlabs()
		local signatures: { [string]: boolean } = {}
		local distinct = 0
		for _, slabId in slabIds do
			local signature = planSignature(planFor("Bakery", slabId, 2))
			if not signatures[signature] then
				signatures[signature] = true
				distinct += 1
			end
		end
		-- 9 hue × 7 height × 3 pattern × 3 accent = 567 combinations; 40 slabs must mostly collide
		-- only by chance, never systematically.
		assert(
			distinct >= 34,
			`only {distinct} of {#slabIds} Bakeries differ - per-instance variation is too weak`
		)
	end)

	t:test("an unknown archetype falls back to a low flat shopfront instead of erroring", function()
		local plan =
			BuildingKit.plan({ id = "Submarine", name = "Submarine", window = "day" }, SLAB, 1)
		assert(#plan.parts >= 20, "the fallback plan is empty")
		assert(
			plan.meta.roofShape == "flat",
			`fallback roof is {plan.meta.roofShape}, expected flat`
		)
		local base = BuildingKit.heightFor("Submarine")
		assert(
			plan.meta.height >= 12 and plan.meta.height <= math.min(48, base * 1.25),
			`the fallback is {plan.meta.height} studs, expected a low shop`
		)
		assert(plan.meta.footprint == 8, "the fallback does not fit the slab")
	end)

	-- Round 02: planFor (the V2 world builder's entry point)

	-- The six ids WorldGenPlan sprinkles over the empty plots plus three game archetypes: planFor
	-- has to produce a real, clamped building for every one of them.
	local AMBIENCE_IDS: { string } = {
		"Cafe",
		"Newsstand",
		"Florist",
		"Barbershop",
		"BookStore",
		"Deli",
	}

	t:test("planFor clamps the body height for the ambience ids and the game archetypes", function()
		local ids: { string } = { "Bakery", "BookStore", "Hotel" }
		for _, id in AMBIENCE_IDS do
			table.insert(ids, id)
		end

		for _, id in ids do
			for _, seed in { 0, 4242, 99999 } do
				for _, ceiling in { 24, 18 } do
					local plan = BuildingKit.planFor(id, seed, { maxStuds = ceiling })
					local label = `{id}/{seed}@{ceiling}`
					assert(
						plan.meta.height <= ceiling,
						`{label} is {plan.meta.height} studs, over the {ceiling} ceiling`
					)
					assert(
						plan.meta.height >= 12,
						`{label} is {plan.meta.height} studs, below the §7 floor of 12`
					)

					local body = partNamed(plan, "Body")
					assert(body ~= nil, `{label} has no Body`)
					assert(
						body.sy == plan.meta.height,
						`{label} body is {body.sy} studs, meta says {plan.meta.height}`
					)

					-- Floors recomputed to fit: whole storeys, each at least the 4.8-stud minimum.
					if plan.meta.floors > 0 then
						local storey = (plan.meta.height - 6.4) / plan.meta.floors
						assert(
							storey >= 4.8 - 1e-9,
							`{label} squeezed its {plan.meta.floors} storey(s) into {storey} studs`
						)
					end

					-- Same contract as plan(): a full kit building, not a stub.
					assert(#plan.parts >= 20, `{label} has only {#plan.parts} parts`)
					assert(partNamed(plan, "Door") ~= nil, `{label} has no Door`)
					assert(partNamed(plan, "Sign") ~= nil, `{label} has no Sign`)
					assert(partNamed(plan, "FasciaBoard") ~= nil, `{label} has no fascia board`)
					local seen: { [string]: boolean } = {}
					for _, part in plan.parts do
						assert(not seen[part.name], `{label} has two parts named "{part.name}"`)
						seen[part.name] = true
						assert(
							part.sx > 0 and part.sy > 0 and part.sz > 0,
							`{label} {part.name} has no volume`
						)
						assert(
							math.abs(part.x) <= 4 and math.abs(part.z) <= 4,
							`{label} {part.name} sits off the slab ({part.x}, {part.z})`
						)
					end

					-- planFor anchors on the origin: the caller re-anchors the list on its slab.
					assert(body.x == 0 and body.z == 0, `{label} body is not centred on the origin`)
				end
			end
		end

		-- A ceiling above the §7 band changes nothing (the Hotel still caps at 48).
		local hotel = BuildingKit.planFor("Hotel", 1234, { maxStuds = 100 })
		assert(hotel.meta.height <= 48, `Hotel under a 100 ceiling is {hotel.meta.height} studs`)
		assert(hotel.meta.height > 24, `Hotel under a 100 ceiling is only {hotel.meta.height}`)

		-- Deterministic: the same (id, seed, ceiling) is bit-identical.
		local first = BuildingKit.planFor("Bakery", 777, { maxStuds = 24 })
		local again = BuildingKit.planFor("Bakery", 777, { maxStuds = 24 })
		assert(planSignature(first) == planSignature(again), "planFor is not deterministic")
	end)

	t:test("planFor never throws on an unknown id, an empty id or junk options", function()
		local missing = nil
		local cases = {
			{ id = "Submarine", seed = 7, opts = { maxStuds = 24 } },
			{ id = "ClockTower", seed = 3, opts = { maxStuds = 48 } },
			{ id = "", seed = 1, opts = { maxStuds = 24 } },
			{ id = "caf\u{e9}", seed = 2, opts = { maxStuds = 24 } },
			{ id = "Barbershop ", seed = 2, opts = { maxStuds = 24 } },
			{ id = missing, seed = 5, opts = nil },
			{ id = "Bakery", seed = 0 / 0, opts = { maxStuds = 24 } },
			{ id = "Bakery", seed = -99, opts = { maxStuds = 0 } },
			{ id = "Bakery", seed = 5, opts = { maxStuds = 10 } },
		}

		for _, case in cases do
			local ok, plan = pcall(BuildingKit.planFor, case.id, case.seed, case.opts)
			assert(ok, `planFor threw on id "{tostring(case.id)}": {tostring(plan)}`)
			local built = plan :: Plan
			assert(#built.parts >= 20, `planFor("{tostring(case.id)}") returned a stub`)
			assert(built.meta.footprint == 8, `planFor("{tostring(case.id)}") left the slab`)
			-- A ceiling under the §7 floor still returns a squat building rather than nothing.
			if case.opts ~= nil and case.opts.maxStuds == 10 then
				assert(
					built.meta.height <= 10,
					`a 10-stud ceiling produced {built.meta.height} studs`
				)
			end
		end
	end)

	-- Round 02: street-facing orientation

	t:test(
		"the shopfront turns to the nearest street on corner, edge and interior slabs",
		function()
			-- The yaw convention the drawer and the engine half share (0 = +Z south, 90 = +X east).
			assert(BuildingKit.facingOf(0) == "south", "yaw 0 is not +Z")
			assert(BuildingKit.facingOf(90) == "east", "yaw 90 is not +X")
			assert(BuildingKit.facingOf(180) == "north", "yaw 180 is not -Z")
			assert(BuildingKit.facingOf(270) == "west", "yaw 270 is not -X")

			local layout = fakeLayout()
			local side = 7
			for x = 1, side do
				for y = 1, side do
					local slabId = `T{x}:{y}`
					local plan = BuildingKit.plan(archetype("Bakery"), slabId, 2, layout)
					local yaw = plan.meta.yaw
					assert(
						yaw == 0 or yaw == 90 or yaw == 180 or yaw == 270,
						`{slabId} facade yaw {yaw} is not a quarter turn`
					)
					for _, part in plan.parts do
						assert(
							part.yaw == yaw,
							`{slabId} {part.name} carries yaw {tostring(part.yaw)}, plan says {yaw}`
						)
					end

					local centerX, centerZ = layout.slabCenterWorld(slabId)
					local door = partNamed(plan, "Door")
					assert(door ~= nil, `{slabId} has no door`)
					local edge = facingEdge(plan, door, centerX, centerZ)
					local distances = edgeDistances(x, y, side)
					local closest =
						math.min(distances.west, distances.east, distances.north, distances.south)
					-- The door faces a street edge that is as close as the closest one.
					assert(
						distances[edge] == closest,
						`{slabId} ({x},{y}) faces {edge} ({distances[edge]} slabs out), nearest edge is {closest}`
					)
					-- Ties resolve to +Z (south): a fully interior slab faces +Z.
					if
						distances.west == closest
						and distances.east == closest
						and distances.north == closest
						and distances.south == closest
					then
						assert(
							edge == "south",
							`{slabId} is interior on all four sides but faces {edge}, expected +Z`
						)
					end

					-- Everything that talks to the street travels with the door: sign, fascia board and
					-- (shopfront identities) the shop panes.
					for _, name in { "Sign", "FasciaBoard", "ShopPaneL" } do
						local part = partNamed(plan, name)
						assert(part ~= nil, `{slabId} has no {name}`)
						local dx, dz = rotateOffset(part.x - centerX, part.z - centerZ, yaw)
						local direction = EDGE_DIRECTION[edge]
						assert(
							dx * direction[1] + dz * direction[2] > 1,
							`{slabId}: {name} is not on the street side ({edge})`
						)
					end
				end
			end
		end
	)

	t:test("an intersection-adjacent slab hangs the cross-street blade board", function()
		local layout = fakeLayout()
		local side = 7
		local corners = 0
		for x = 1, side do
			for y = 1, side do
				local slabId = `T{x}:{y}`
				local plan = BuildingKit.plan(archetype("Bakery"), slabId, 2, layout)
				local onXEdge = x == 1 or x == side
				local onYEdge = y == 1 or y == side
				local isCorner = onXEdge and onYEdge
				assert(
					BuildingKit.isIntersectionSlab(slabId, layout) == isCorner,
					`{slabId} intersection-adjacency is wrong`
				)
				assert(
					plan.meta.bladeSign == isCorner,
					`{slabId} meta.bladeSign is {tostring(plan.meta.bladeSign)}, expected {isCorner}`
				)

				local blade = partNamed(plan, "BladeSign")
				assert(
					(blade ~= nil) == isCorner,
					`{slabId}: blade board presence disagrees with meta.bladeSign`
				)
				if blade == nil then
					assert(partNamed(plan, "BladeFrame") == nil, `{slabId} has a stray blade frame`)
					continue
				end
				corners += 1
				assert(partNamed(plan, "BladeFrame") ~= nil, `{slabId} blade has no frame`)
				assert(blade.sz >= 2 and blade.sy >= 1, `{slabId} blade board is too small to read`)
				local label = blade.label
				assert(label ~= nil, `{slabId} blade board carries no label`)
				assert(label.text == "BAKERY", `{slabId} blade says "{label.text}"`)
				assert(label.face == "Sides", `{slabId} blade label face is {tostring(label.face)}`)
				assert(
					label.ink ~= nil and isRgb(label.ink, 242, 232, 213),
					`{slabId} blade ink is not cream`
				)

				-- It hangs on the SECOND street of the corner, not on the facade side.
				local centerX, centerZ = layout.slabCenterWorld(slabId)
				local door = partNamed(plan, "Door")
				assert(door ~= nil, `{slabId} has no door`)
				local facade = facingEdge(plan, door, centerX, centerZ)
				local dx, dz = rotateOffset(blade.x - centerX, 0, plan.meta.yaw)
				local bladeEdge = if math.abs(dx) > math.abs(dz)
					then (if dx > 0 then "east" else "west")
					else (if dz > 0 then "south" else "north")
				local distances = edgeDistances(x, y, side)
				assert(
					bladeEdge ~= facade,
					`{slabId}: the blade board hangs on the facade street ({facade})`
				)
				assert(
					distances[bladeEdge] == 1,
					`{slabId}: the blade board faces {bladeEdge}, which is not a street`
				)
			end
		end
		assert(corners == 4, `a 7x7 block has 4 corners, walked {corners}`)
	end)

	t:test("a layout without block positions keeps the +Z front instead of erroring", function()
		-- A layout whose parseSlabId cannot answer: facadeYaw must degrade to 0, not throw.
		local bare = {
			SLABS_PER_SIDE = 7,
			slabCenterWorld = function(): (number, number)
				return 100, 200
			end,
			parseSlabId = function(): (number?, number?, number?, number?)
				return nil, nil, nil, nil
			end,
		}
		assert(BuildingKit.facadeYaw("whatever", bare) == 0, "an unparseable slab is not +Z")
		assert(
			not BuildingKit.isIntersectionSlab("whatever", bare),
			"an unparseable slab is a corner"
		)
		local plan = BuildingKit.plan(archetype("Cafe"), "whatever", 2, bare)
		assert(plan.meta.yaw == 0, `unparseable slab got yaw {plan.meta.yaw}`)
		assert(not plan.meta.bladeSign, "unparseable slab got a blade board")
	end)

	-- Round 02: signage

	t:test("every archetype hangs a named, readable fascia board over the shopfront", function()
		local _, centerZ = CityLogic.slabCenterWorld(SLAB)
		for _, id in allIds() do
			local plan = planFor(id, SLAB, 2)
			local board = partNamed(plan, "FasciaBoard")
			assert(board ~= nil, `{id} has no fascia board`)
			-- Readable from 15..25 studs: at least 2 x 1 studs of lettering board.
			assert(
				board.sx >= 2 and board.sy >= 1,
				`{id} fascia board is {board.sx}x{board.sy} studs - too small to read`
			)
			local label = board.label
			assert(label ~= nil, `{id} fascia board carries no label`)
			local want = string.upper(archetype(id).name)
			assert(label.text == want, `{id} fascia says "{label.text}", expected "{want}"`)
			assert(
				label.text == string.upper(label.text),
				`{id} fascia text "{label.text}" is not upper case`
			)
			assert(label.face == "Back", `{id} fascia face is {tostring(label.face)}`)
			assert(
				label.ink ~= nil and isRgb(label.ink, 242, 232, 213),
				`{id} fascia ink is not cream #F2E8D5`
			)
			assert(
				near(board.color, PALETTE_BRICK, 12) or near(board.color, PALETTE_BRASS, 12),
				`{id} fascia board is ({board.color.r}, {board.color.g}, {board.color.b}), not brick/brass`
			)
			-- Hung on the street face, over the shopfront head and under the Neon board.
			assert(board.z > centerZ, `{id} fascia is not on the street face`)
			assert(
				board.y - board.sy / 2 > BuildingKit.SLAB_TOP_Y + 5.3,
				`{id} fascia sits on the shopfront glass`
			)
			local sign = partNamed(plan, "Sign")
			assert(sign ~= nil, `{id} has no Neon sign`)
			assert(
				sign.y - sign.sy / 2 >= board.y + board.sy / 2 - 0.001,
				`{id} fascia collides with the Neon sign`
			)
			-- Nothing else covers it: not the awning, not a window.
			for _, other in plan.parts do
				if other ~= board and (hasTag(other, "Window") or other.name == "Awning1") then
					assert(
						not overlaps(board, other),
						`{id}: the fascia board is covered by "{other.name}"`
					)
				end
			end
			assert(
				partNamed(plan, "FasciaRailL") ~= nil and partNamed(plan, "FasciaRailR") ~= nil,
				`{id} fascia has no brass rails`
			)
		end
	end)

	-- Round 02: facade depth + ground-floor variation

	t:test("window and shopfront glass sit 0.3 studs behind their sill bars", function()
		local plan = planFor("Hotel", SLAB, 3)
		local window = partNamed(plan, "Window1_1")
		local sill = partNamed(plan, "WindowSill1_1")
		local lintel = partNamed(plan, "WindowLintel1")
		assert(window ~= nil and sill ~= nil and lintel ~= nil, "the Hotel lost its window bars")
		local glassFront = window.z + window.sz / 2
		local barFront = sill.z + sill.sz / 2
		assert(
			math.abs(barFront - glassFront - 0.3) < 1e-6,
			`upper window reveal is {barFront - glassFront} studs, expected 0.3`
		)
		assert(
			math.abs(lintel.z + lintel.sz / 2 - barFront) < 1e-6,
			"the window lintel is not in the same plane as the sill"
		)
		-- The side windows got the same treatment (offsets measured from the slab centre).
		local centreX = select(1, CityLogic.slabCenterWorld(SLAB))
		local sideWindow = partNamed(plan, "SideWindow1L")
		local sideSill = partNamed(plan, "SideSill1L")
		assert(sideWindow ~= nil and sideSill ~= nil, "the Hotel lost its side window bars")
		local sideGlass = math.abs(sideWindow.x - centreX) + sideWindow.sx / 2
		local sideBar = math.abs(sideSill.x - centreX) + sideSill.sx / 2
		assert(
			math.abs(sideBar - sideGlass - 0.3) < 1e-6,
			`side window reveal is {sideBar - sideGlass} studs, expected 0.3`
		)

		-- Ground floor: the shopfront panes are recessed behind their sill bars too.
		local cafe = planFor("Cafe", SLAB, 2)
		local pane = partNamed(cafe, "ShopPaneL")
		local shopSill = partNamed(cafe, "ShopSillL")
		assert(pane ~= nil and shopSill ~= nil, "the Cafe lost its shopfront sill")
		assert(
			math.abs(shopSill.z + shopSill.sz / 2 - (pane.z + pane.sz / 2) - 0.3) < 1e-6,
			"the shopfront glass is flush with its sill instead of recessed"
		)
	end)

	t:test("seeded ground-floor arrangement varies the shopfront of one archetype", function()
		local offsets: { [string]: boolean } = {}
		local distinct = 0
		for _, slabId in sampleSlabs() do
			local plan = planFor("Bakery", slabId, 2)
			local door = partNamed(plan, "Door")
			assert(door ~= nil, `Bakery on {slabId} has no door`)
			local centerX = select(1, CityLogic.slabCenterWorld(slabId))
			local key = tostring(door.x - centerX)
			if not offsets[key] then
				offsets[key] = true
				distinct += 1
			end
			assert(
				plan.meta.doorOffset == door.x - centerX,
				`Bakery on {slabId}: meta.doorOffset disagrees with the door`
			)
		end
		assert(distinct >= 2, `every Bakery has its door in the same place ({distinct} offset)`)

		-- And the kiosk ground style mirrors its counter instead of cloning it.
		local sides: { [string]: boolean } = {}
		local sideCount = 0
		for _, slabId in sampleSlabs() do
			local plan = planFor("Newsstand", slabId, 2)
			local door = partNamed(plan, "Door")
			assert(door ~= nil, `Newsstand on {slabId} has no door`)
			local centerX = select(1, CityLogic.slabCenterWorld(slabId))
			local key = if door.x - centerX > 0 then "right" else "left"
			if not sides[key] then
				sides[key] = true
				sideCount += 1
			end
		end
		assert(sideCount == 2, "every Newsstand kiosk faces the same way")
	end)

	t:test("fillerSpec is deterministic and inside the filler ranges", function()
		local first = BuildingKit.fillerSpec(1234)
		local again = BuildingKit.fillerSpec(1234)
		assert(fillerSignature(first) == fillerSignature(again), "fillerSpec is not deterministic")
		assert(first.heightStuds == again.heightStuds, "filler height is not deterministic")

		local fillerShapes: { [string]: boolean } = {
			flat = true,
			parapet = true,
			pitched = true,
			mansard = true,
		}
		local shapesSeen: { [string]: boolean } = {}
		local patternsSeen: { [string]: boolean } = {}
		local heightsSeen: { [number]: boolean } = {}
		local shapeCount = 0
		local patternCount = 0
		local heightCount = 0

		for seed = 0, 199 do
			local spec = BuildingKit.fillerSpec(seed)
			assert(
				spec.heightStuds >= 8 and spec.heightStuds <= 20,
				`filler for seed {seed} is {spec.heightStuds} studs, expected 8..20`
			)
			assert(spec.heightStuds % 1 == 0, `filler for seed {seed} has a fractional height`)
			assert(
				fillerShapes[spec.roofShape] == true,
				`filler roof "{spec.roofShape}" is unknown`
			)
			assert(
				WINDOW_PATTERNS[spec.windowPattern] == true,
				`filler window "{spec.windowPattern}" is unknown`
			)
			for _, channel in { spec.wallColor.r, spec.wallColor.g, spec.wallColor.b } do
				assert(
					channel >= 0 and channel <= 255,
					`filler wall channel {channel} is not a colour`
				)
			end
			assert(
				near(spec.roofColor, PALETTE_SLATE, 14) or near(spec.roofColor, PALETTE_BRICK, 14),
				`filler roof is ({spec.roofColor.r}, {spec.roofColor.g}, {spec.roofColor.b}), not slate/brick`
			)

			if not shapesSeen[spec.roofShape] then
				shapesSeen[spec.roofShape] = true
				shapeCount += 1
			end
			if not patternsSeen[spec.windowPattern] then
				patternsSeen[spec.windowPattern] = true
				patternCount += 1
			end
			if not heightsSeen[spec.heightStuds] then
				heightsSeen[spec.heightStuds] = true
				heightCount += 1
			end
		end

		assert(shapeCount >= 3, `fillers only use {shapeCount} roof shapes`)
		assert(patternCount == 3, `fillers only use {patternCount} window patterns`)
		assert(heightCount >= 8, `fillers only use {heightCount} heights`)

		-- Pinned EXACTLY: the V2 world builder consumes this across two subsystems, so a silent
		-- re-tune of the filler formula is a cross-piece contract break, not a cosmetic change.
		local pinned: { [number]: string } = {
			[1234] = "16|250|242|226|181|72|47|pitched|band",
			[7] = "10|227|216|195|74|85|104|flat|band",
			[99999] = "9|181|72|47|74|85|104|flat|trio",
		}
		for pinnedSeed, want in pinned do
			local got = fillerSignature(BuildingKit.fillerSpec(pinnedSeed))
			assert(got == want, `fillerSpec({pinnedSeed}) is "{got}", pinned "{want}"`)
		end
	end)

	t:test("hashId is a stable 0..99999 sum of bytes", function()
		assert(BuildingKit.hashId("B12:S34") == BuildingKit.hashId("B12:S34"), "hash is unstable")
		assert(BuildingKit.hashId("") == 0, 'hash("") is not 0')
		-- "AB" -> (0*31+65) % 100000 = 65 -> (65*31+66) % 100000 = 2081.
		assert(BuildingKit.hashId("AB") == 2081, `hash("AB") is {BuildingKit.hashId("AB")}`)
		for _, id in { "B11:S11", "B12:S34", "B68:S77", "B45:S23" } do
			local value = BuildingKit.hashId(id)
			assert(value >= 0 and value < 100000, `hash("{id}") is {value}, outside 0..99999`)
		end
	end)

	-- ── Identity: the constant layer (LTY-23 extension) ──────────────────────────────────────────
	-- The user requirement: "each archetype has its OWN appearance, and every built instance from it is
	-- unique — no two bakeries are the same", plus "each archetype shows visual properties players can
	-- interpret and learn". The identity layer below is what stays CONSTANT (accent band + signature
	-- mark); the seeded layer is what varies. They are pinned separately so neither can eat the other.

	-- The GAME_SPEC §7 / ADR-014 palette the identity accents must come from.
	local PALETTE_KEYS: { [string]: string } = {
		["181:72:47"] = "#B5482F brick",
		["242:232:213"] = "#F2E8D5 cream",
		["74:85:104"] = "#4A5568 slate",
		["46:139:139"] = "#2E8B8B canal teal",
		["90:143:76"] = "#5A8F4C park green",
		["217:164:65"] = "#D9A441 brass",
	}

	local function colorKey(color: Rgb): string
		return `{color.r}:{color.g}:{color.b}`
	end

	--- The catalog's palette export has to be the same six §7 colours the identity table is pinned
	--- against above, so nobody can add a shade the art direction does not name.
	local function pinPalette(): ()
		for _, color in Catalog.palette do
			assert(
				PALETTE_KEYS[colorKey(color)] ~= nil,
				`Catalog.palette has {colorKey(color)}, which is not a pinned §7 colour`
			)
		end
	end

	--- The bounding box of a set of parts (the identity mark is up to four pieces: a ring is four bars,
	--- a wedge three steps), as centre + full size, so a spec can measure "one small mark" without
	--- hard-coding how each silhouette is built. `roll` is honoured: a raked bar occupies the box its
	--- rotation sweeps, which is what a player actually sees from the street.
	local function boxOf(parts: { PartSpec }): (number, number, number, number, number)
		assert(#parts > 0, "no parts to measure")
		local minX, maxX, minY, maxY, minZ, maxZ =
			math.huge, -math.huge, math.huge, -math.huge, math.huge, -math.huge
		for _, part in parts do
			local radians = math.rad(part.roll or 0)
			local cos, sin = math.abs(math.cos(radians)), math.abs(math.sin(radians))
			local halfX = (part.sx * cos + part.sy * sin) / 2
			local halfY = (part.sx * sin + part.sy * cos) / 2
			minX = math.min(minX, part.x - halfX)
			maxX = math.max(maxX, part.x + halfX)
			minY = math.min(minY, part.y - halfY)
			maxY = math.max(maxY, part.y + halfY)
			minZ = math.min(minZ, part.z - part.sz / 2)
			maxZ = math.max(maxZ, part.z + part.sz / 2)
		end
		return (minX + maxX) / 2, (minY + maxY) / 2, (minZ + maxZ) / 2, maxX - minX, maxY - minY
	end

	--- One archetype on one slab, for ids that may be ambience-only (no Catalog row: Florist,
	--- Barbershop, Deli, Fishmonger, Tailor, Pottery are design ids WorldGenPlan places, not businesses
	--- a player can build).
	local function planAny(id: string, slabId: string, stars: number): Plan
		local row = Catalog.get(id)
		if row ~= nil then
			return BuildingKit.plan(row, slabId, stars)
		end
		local identity = BuildingKit.identityFor(id)
		local window = if identity.tone == "night" then "night" else "day"
		return BuildingKit.plan(
			{ id = id, name = string.upper(id), window = window },
			slabId,
			stars
		)
	end

	--- What a mark LOOKS like: which pieces, which shapes, how far they are raked. Two archetypes
	--- sharing a marker must draw the identical silhouette; two different markers must never collide.
	local function markSilhouette(plan: Plan): string
		local pieces: { string } = {}
		for _, part in partsTagged(plan, "Marker") do
			table.insert(
				pieces,
				`{part.name}/{part.shape or "Block"}/{part.roll or 0}/{part.sx}/{part.sy}`
			)
		end
		table.sort(pieces)
		return table.concat(pieces, "|")
	end

	t:test("all 18 archetype + ambience ids carry a distinct, learnable identity", function()
		pinPalette()
		local ids = Catalog.identityIds()
		assert(#ids == 18, `the identity table has {#ids} ids, the requirement is 18`)

		-- The 12 game archetypes are all there, and so are the 6 ambience ids WorldGenPlan uses.
		local listed: { [string]: boolean } = {}
		for _, id in ids do
			local identity = Catalog.identity(id)
			assert(identity ~= nil, `identity id "{id}" has no record`)
			assert(not listed[id], `identity id "{id}" is listed twice`)
			listed[id] = true
		end
		for _, id in allIds() do
			assert(listed[id], `game archetype "{id}" has no identity`)
		end
		for _, id in AMBIENCE_IDS do
			assert(listed[id], `ambience id "{id}" has no identity`)
		end

		local combos: { [string]: string } = {}
		local markers: { [string]: boolean } = {}
		local perAccent: { [string]: { [string]: string } } = {}
		local kitMarkers: { [string]: boolean } = {}
		for _, marker in BuildingKit.MARKERS do
			kitMarkers[marker] = true
		end

		for _, id in ids do
			local identity = Catalog.identity(id)
			assert(identity ~= nil, `"{id}" lost its identity`)
			local accentName = PALETTE_KEYS[colorKey(identity.accent)]
			assert(
				accentName ~= nil,
				`"{id}" accent {colorKey(identity.accent)} is not a §7 palette colour`
			)
			assert(
				kitMarkers[identity.marker] == true,
				`"{id}" marker "{identity.marker}" is not a kit mark`
			)
			markers[identity.marker] = true

			local combo = `{colorKey(identity.accent)}/{identity.marker}`
			local twin = combos[combo]
			assert(twin == nil, `"{id}" and "{tostring(twin)}" share the identity {combo}`)
			combos[combo] = id

			-- Inside one accent family the marks must differ, or two shops of that colour are confusable
			-- at a glance: the accent is the family, the mark names the shop.
			local family = perAccent[colorKey(identity.accent)]
			if family == nil then
				family = {}
				perAccent[colorKey(identity.accent)] = family
			end
			local clash = family[identity.marker]
			assert(
				clash == nil,
				`"{id}" and "{tostring(clash)}" are both {accentName} with a {identity.marker} mark`
			)
			family[identity.marker] = id

			-- The kit's own copy of the table (it stays require-free) has to agree, field by field.
			local kit = BuildingKit.identityFor(id)
			assert(
				kit.marker == identity.marker,
				`"{id}": kit marker "{kit.marker}" != "{identity.marker}"`
			)
			assert(
				colorKey(kit.accent) == colorKey(identity.accent),
				`"{id}": kit accent {colorKey(kit.accent)} != {colorKey(identity.accent)}`
			)
			assert(
				kit.ground == identity.groundStyle,
				`"{id}": kit ground "{kit.ground}" != "{identity.groundStyle}"`
			)
			assert(
				kit.roofShape == identity.roofFamily,
				`"{id}": kit roof "{kit.roofShape}" != "{identity.roofFamily}"`
			)
		end

		-- All six silhouettes are in use, so no mark reads as "the generic one".
		for _, marker in BuildingKit.MARKERS do
			assert(markers[marker] == true, `no archetype uses the "{marker}" mark`)
		end
	end)

	t:test(
		"every drawn building carries its identity: accent band + mark above the fascia",
		function()
			for _, id in Catalog.identityIds() do
				local identity = Catalog.identity(id)
				assert(identity ~= nil, `"{id}" lost its identity`)
				-- planFor anchors on the origin (the world builder re-anchors it), so "centered" is x == 0.
				local plan = BuildingKit.planFor(id, 424242, { maxStuds = 24 })
				local board = partNamed(plan, "FasciaBoard")
				assert(board ~= nil, `{id} has no fascia board`)
				local boardTop = board.y + board.sy / 2

				-- 1. The accent band: the constant colour cue, in the EXACT palette colour (never jittered).
				local band = partNamed(plan, "FasciaBand")
				assert(band ~= nil, `{id} has no identity accent band`)
				assert(
					colorKey(band.color) == colorKey(identity.accent),
					`{id} band is {colorKey(band.color)}, identity accent is {colorKey(
						identity.accent
					)}`
				)
				assert(hasTag(band, "Identity"), `{id} accent band is not tagged Identity`)
				assert(band.sx >= 5, `{id} accent band is only {band.sx} studs wide`)
				assert(band.sy <= 0.3, `{id} accent band is {band.sy} studs tall - not a band`)
				assert(
					band.y - band.sy / 2 >= boardTop - 0.001,
					`{id} accent band is not capped on the fascia board`
				)

				-- 2. The signature mark: one small emblem, centered over the fascia, on the street face.
				local markerParts = partsTagged(plan, "Marker")
				assert(#markerParts > 0, `{id} draws no identity marker`)
				assert(
					#markerParts <= 5,
					`{id} draws {#markerParts} marker parts - that is not one mark`
				)
				assert(partNamed(plan, "MarkerCore") ~= nil, `{id} marker has no core part`)
				local frame = partNamed(plan, "MarkerFrame")
				assert(frame ~= nil, `{id} marker has no brass frame`)
				assert(
					frame.material == "Metal",
					`{id} marker frame is {frame.material}, not brass metal`
				)
				assert(
					isRgb(frame.color, PALETTE_BRASS.r, PALETTE_BRASS.g, PALETTE_BRASS.b),
					`{id} marker frame is not brass #D9A441`
				)

				local centerX, centerY, centerZmark, width, height = boxOf(markerParts)
				assert(
					math.abs(centerX) < 1e-6,
					`{id} marker is {centerX} studs off the facade centre line`
				)
				assert(
					width <= BuildingKit.MARKER_MAX + 1e-6,
					`{id} marker is {width} studs wide - over the {BuildingKit.MARKER_MAX} cap`
				)
				assert(
					height <= BuildingKit.MARKER_MAX + 1e-6,
					`{id} marker is {height} studs tall - over the {BuildingKit.MARKER_MAX} cap`
				)
				assert(height >= 0.4, `{id} marker is only {height} studs tall - too small to read`)
				assert(
					centerY - height / 2 >= boardTop - 1e-6,
					`{id} marker sits on the fascia board instead of above it`
				)
				local sign = partNamed(plan, "Sign")
				assert(sign ~= nil, `{id} has no Neon sign`)
				assert(
					centerY + height / 2 <= sign.y - sign.sy / 2 + 1e-6,
					`{id} marker reaches into the Neon board`
				)
				assert(centerZmark > 0, `{id} marker is not on the street face`)
				for _, part in markerParts do
					assert(
						hasTag(part, "Identity"),
						`{id} marker part "{part.name}" is not tagged Identity`
					)
					assert(part.material ~= "Neon", `{id} marker "{part.name}" is neon`)
				end

				-- 3. The plan reports the identity too, for the drawer's model attributes.
				assert(
					plan.meta.marker == identity.marker,
					`{id} meta.marker disagrees with the identity`
				)
				assert(
					colorKey(plan.meta.identityAccent) == colorKey(identity.accent),
					`{id} meta.identityAccent disagrees with the identity`
				)
			end
		end
	)

	t:test("the six marks draw six different silhouettes, one per archetype family", function()
		local byMarker: { [string]: string } = {}
		local bySilhouette: { [string]: string } = {}
		for _, id in Catalog.identityIds() do
			local identity = Catalog.identity(id)
			assert(identity ~= nil, `"{id}" lost its identity`)
			local plan = BuildingKit.planFor(id, 98765, { maxStuds = 24 })
			local silhouette = markSilhouette(plan)
			assert(silhouette ~= "", `{id} draws no marker parts`)

			local known = byMarker[identity.marker]
			if known == nil then
				byMarker[identity.marker] = silhouette
			else
				assert(
					known == silhouette,
					`{id}: two "{identity.marker}" archetypes draw different marks`
				)
			end

			local owner = bySilhouette[silhouette]
			assert(
				owner == nil or owner == identity.marker,
				`"{identity.marker}" and "{tostring(owner)}" draw the same silhouette - confusable`
			)
			bySilhouette[silhouette] = identity.marker
		end

		local count = 0
		for _ in byMarker do
			count += 1
		end
		assert(count == #BuildingKit.MARKERS, `only {count} of the 6 marks are drawn`)
	end)

	t:test("identity is constant per archetype, variation is what changes", function()
		local slabs = { "B11:S11", "B34:S25", "B67:S73" }
		local varying = 0
		for _, id in { "Bakery", "Cinema", "Hotel", "Florist" } do
			local identity = Catalog.identity(id)
			assert(identity ~= nil, `"{id}" lost its identity`)
			local bands: { string } = {}
			local marks: { string } = {}
			local heights: { [number]: boolean } = {}
			local walls: { string } = {}
			for _, slabId in slabs do
				local plan = planAny(id, slabId, 2)
				local band = partNamed(plan, "FasciaBand")
				assert(band ~= nil, `{id} on {slabId} has no accent band`)
				table.insert(bands, colorKey(band.color))
				table.insert(marks, markSilhouette(plan))
				heights[plan.meta.height] = true
				local body = partNamed(plan, "Body")
				assert(body ~= nil, `{id} on {slabId} has no Body`)
				table.insert(walls, colorKey(body.color))
			end
			-- The constant layer: the same colour and the same mark on every slab.
			for index = 2, #slabs do
				assert(
					bands[index] == bands[1],
					`{id} band differs between {slabs[1]} and {slabs[index]}`
				)
				assert(
					marks[index] == marks[1],
					`{id} mark differs between {slabs[1]} and {slabs[index]}`
				)
			end
			assert(bands[1] == colorKey(identity.accent), `{id} band is not the identity accent`)

			-- The random layer: three slabs of one archetype are not one building.
			local distinctHeights = 0
			for _ in heights do
				distinctHeights += 1
			end
			if distinctHeights > 1 or walls[1] ~= walls[2] or walls[2] ~= walls[3] then
				varying += 1
			end
		end
		assert(varying >= 3, `only {varying} of 4 archetypes vary between instances`)
	end)

	t:test("uniqueness is guaranteed across the real 2,352-slab city layout", function()
		local slabs: { string } = {}
		for _, block in CityLogic.allBlockIds() do
			for _, slab in CityLogic.slabsOfBlock(block) do
				table.insert(slabs, slab)
			end
		end
		assert(#slabs == 2352, `the city layout has {#slabs} slabs, expected 2,352`)

		-- Three bands, not three shops: a low day shopfront (14 studs, 12..17.5 after the §7 floor), a
		-- mid night venue (20) and a landmark (32). The Hotel is checked separately below: it sits AT the
		-- §7 ceiling, so half of its jitter range collapses into 48 studs.
		local cases: { { id: string, minHeights: number } } = {
			{ id = "Bakery", minHeights = 8 },
			{ id = "Bar", minHeights = 8 },
			{ id = "Cinema", minHeights = 8 },
			{ id = "Hotel", minHeights = 5 },
		}
		for _, case in cases do
			local id = case.id
			local firstSlab: { [string]: string } = {}
			local distinct = 0
			local heights: { [number]: boolean } = {}
			local heightCount = 0
			local arrangements: { [string]: boolean } = {}
			local arrangementCount = 0
			for _, slabId in slabs do
				local plan = planFor(id, slabId, 2)
				local signature = planSignature(plan)
				local twin = firstSlab[signature]
				assert(
					twin == nil,
					`{id}: {slabId} and {tostring(twin)} build the identical building`
				)
				firstSlab[signature] = slabId
				distinct += 1

				if not heights[plan.meta.height] then
					heights[plan.meta.height] = true
					heightCount += 1
				end
				-- A ground-floor arrangement is what a player reads at street level: where the door sits,
				-- which side a kiosk counter takes, and the colour board the name is printed on.
				local door = partNamed(plan, "Door")
				assert(door ~= nil, `{id} on {slabId} has no door`)
				local board = partNamed(plan, "FasciaBoard")
				assert(board ~= nil, `{id} on {slabId} has no fascia board`)
				local counter = partNamed(plan, "StallCounter")
				local centerX = select(1, CityLogic.slabCenterWorld(slabId))
				local counterX = if counter ~= nil then counter.x - centerX else 0
				local key = `{door.x - centerX}/{counterX}/{colorKey(board.color)}`
				if not arrangements[key] then
					arrangements[key] = true
					arrangementCount += 1
				end
			end
			assert(distinct == #slabs, `{id}: only {distinct} of {#slabs} slabs built a building`)
			-- Diversity, not just uniqueness: the city needs a skyline and a street, not 2,352 variants
			-- of one height and one doorway.
			assert(
				heightCount >= case.minHeights,
				`{id} only spans {heightCount} heights across the city, expected {case.minHeights}+`
			)
			assert(
				arrangementCount >= 5,
				`{id} only shows {arrangementCount} ground-floor arrangements across the city`
			)
		end
	end)

	t:test("neighbouring slabs never build the same shopfront (no clone rows)", function()
		-- The requirement is literally "NO two bakeries are the same", and the case that used to fail is
		-- the hardest one: a ROW of one archetype on consecutive slabs in one block. hashId is a byte-sum
		-- hash, so neighbouring slabs used to differ by one and the variation picks collapsed onto the
		-- same slices (one height, one wall shade, one door position, three clones). BuildingKit.seedFor
		-- now avalanches the hash before the picks read it, and this test is the contract on that.
		local function streetRead(plan: Plan): string
			local body = partNamed(plan, "Body")
			local door = partNamed(plan, "Door")
			local board = partNamed(plan, "FasciaBoard")
			assert(
				body ~= nil and door ~= nil and board ~= nil,
				"a street read needs body, door, board"
			)
			local centerX = select(1, CityLogic.slabCenterWorld(SLAB))
			return `{plan.meta.height}/{colorKey(body.color)}/{door.x - centerX}/{plan.meta.windowPattern}/{colorKey(
				board.color
			)}`
		end

		for _, id in { "Bakery", "Cafe", "Hotel", "Newsstand", "Bar" } do
			for _, block in { "B21", "B33", "B45" } do
				local row: { string } = {}
				local distinct: { [string]: boolean } = {}
				local count = 0
				for x = 1, 7 do
					local slabId = `{block}:S{x}4`
					local plan = planFor(id, slabId, 2)
					local read = streetRead(plan)
					assert(read ~= "", `{id} on {slabId} has no street read`)
					local previous = row[#row]
					assert(
						previous == nil or previous ~= read,
						`{id}: {block}:S{x - 1}4 and {slabId} are the same building`
					)
					table.insert(row, read)
					if not distinct[read] then
						distinct[read] = true
						count += 1
					end
				end
				-- Not just "different": a row of seven has to look like seven shops.
				assert(
					count >= 5,
					`{id} on {block} only shows {count} different street reads in 7 slabs`
				)
			end
		end
	end)

	t:test("the awning scallop wears the archetype accent tint", function()
		for _, id in { "Bakery", "Cafe", "Diner", "Bar", "Florist", "Pottery" } do
			local identity = Catalog.identity(id)
			assert(identity ~= nil, `"{id}" lost its identity`)
			local tints: { string } = {}
			for _, slabId in { "B11:S11", "B45:S23" } do
				local plan = planAny(id, slabId, 2)
				local scallop = partNamed(plan, "AwningValance")
				assert(scallop ~= nil, `{id} on {slabId} has no awning scallop`)
				assert(hasTag(scallop, "Identity"), `{id} scallop is not tagged Identity`)
				table.insert(tints, colorKey(scallop.color))
				-- The tint is the accent pulled toward cream: not the raw accent, not cream itself.
				local accent = identity.accent
				assert(
					scallop.color.r > accent.r
						and scallop.color.g > accent.g
						and scallop.color.b >= accent.b,
					`{id} scallop {colorKey(scallop.color)} is not a tint of {colorKey(accent)}`
				)
				assert(
					scallop.color.r < PALETTE_CREAM.r,
					`{id} scallop is cream, not an accent tint`
				)
			end
			assert(tints[1] == tints[2], `{id} scallop tint differs between two slabs`)
		end
	end)

	t:test("plan without a bound layout is passed CityLogic explicitly", function()
		local plan = BuildingKit.plan(archetype("Newsstand"), "B11:S11", 1, CityLogic)
		local body = partNamed(plan, "Body")
		assert(body ~= nil, "no Body part")
		local x, z = CityLogic.slabCenterWorld("B11:S11")
		assert(body.x == x and body.z == z, "the explicit-layout plan is off the slab centre")
	end)

	-- Round 08: SIGNAGE TECHNOLOGY - the name moves from a painted board to a BillboardGui -------
	-- Rounds 05-08 of critic evidence agree on one thing: a SurfaceGui painted on a 5.6 x 1.05 stud
	-- fascia is legible in Studio and to nobody after a capture is compressed. OCR and three VLMs
	-- read ZERO shop names in every street pose at 15..40 studs while reading awnings and two-band
	-- walls in the same frames. So the kit now describes TWO name tags per building - a `billboard`
	-- over the fascia and a `roofTag` over the whole silhouette - and the engine drawer builds a
	-- BillboardGui from each (its TextLabel rasterises at SCREEN resolution, so nothing resamples).
	-- These tests pin the DATA, which is the half a headless run can prove.

	-- The 18 identities: the 12 Catalog archetypes plus the 6 ambience-only ids WorldGenPlan places
	-- on empty plots (they have no Catalog row - plan(archetype) is how the V2 builder draws them).
	local AMBIENCE_ONLY_IDS: { string } = {
		"Florist",
		"Barbershop",
		"Deli",
		"Fishmonger",
		"Tailor",
		"Pottery",
	}

	--- Every identity the kit can draw, deduped, in a stable order.
	local function everyIdentity(): { string }
		local out: { string } = {}
		local seen: { [string]: boolean } = {}
		for _, id in allIds() do
			if not seen[id] then
				seen[id] = true
				table.insert(out, id)
			end
		end
		for _, id in AMBIENCE_ONLY_IDS do
			if not seen[id] then
				seen[id] = true
				table.insert(out, id)
			end
		end
		return out
	end

	--- The one string a building shouts: the physical fascia board's own painted text.
	local function boardName(plan: Plan): string
		local board = partNamed(plan, "FasciaBoard")
		assert(board ~= nil, "a building has no fascia board")
		local label = board.label
		assert(label ~= nil, "the fascia board carries no painted name")
		return label.text
	end

	--- The highest point any part of a plan reaches: what a roof tag has to clear.
	local function planTop(plan: Plan): number
		local top = -math.huge
		for _, part in plan.parts do
			top = math.max(top, part.y + part.sy / 2)
		end
		assert(top > 0, "a plan has no volume above the slab")
		return top
	end

	t:test(
		"round-08 signage: the billboard contract is 6x1.5 studs, 150-stud fade, white on slate",
		function()
			-- The numbers a critic can check on screen, pinned once: world-proportional stud extents (a
			-- BillboardGui renders its text at screen resolution whatever the distance, which is the
			-- whole reason the name survives a compressed capture), a fade before it could clutter the
			-- aerial frame, and high-contrast ink on a plate translucent enough to keep the wall behind.
			local tag = BuildingKit.BILLBOARD
			assert(tag.sizeX == 6, `the name tag is {tag.sizeX} studs wide, contract is 6`)
			assert(tag.sizeY == 1.5, `the name tag is {tag.sizeY} studs tall, contract is 1.5`)
			assert(tag.offsetY == 2, `the documented lift floor is {tag.offsetY}, contract is 2`)
			assert(tag.maxDistance == 150, `MaxDistance is {tag.maxDistance}, contract is 150`)
			assert(
				tag.backingAlpha > 0 and tag.backingAlpha < 1,
				`the backing plate is {tag.backingAlpha} - it must be semi-transparent`
			)
			assert(isRgb(tag.ink, 255, 255, 255), "the name is not white caps")
			assert(isRgb(tag.backing, 74, 85, 104), "the backing plate is not slate #4A5568")
			assert(tag.signGap > 0, "the tag may touch the Neon board it has to clear")

			-- The roof tag is the second layer (nothing can occlude it), not a second facade sign.
			local roof = BuildingKit.BILLBOARD_ROOF
			assert(roof.sizeX == 5, `the roof tag is {roof.sizeX} studs wide, contract is 5`)
			assert(roof.sizeY == 1.25, `the roof tag is {roof.sizeY} studs tall, contract is 1.25`)
			assert(roof.lift == 1.5, `the roof tag clears by {roof.lift} studs, contract is 1.5`)
			assert(
				roof.sizeX < tag.sizeX,
				"the roof tag is not smaller than the facade tag it shadows"
			)
			assert(
				roof.maxDistance == tag.maxDistance,
				`the roof tag fades at {roof.maxDistance}, the facade tag at {tag.maxDistance}`
			)

			-- The builder helpers the plans call hand back exactly that contract (one definition, no
			-- second set of numbers to drift).
			local made = BuildingKit.billboardFor("BAKERY")
			assert(made.text == "BAKERY", `billboardFor lost the text: "{made.text}"`)
			assert(
				made.sizeX == tag.sizeX and made.sizeY == tag.sizeY,
				"billboardFor changed the size"
			)
			assert(made.maxDistance == tag.maxDistance, "billboardFor changed the fade distance")
			assert(made.offsetY == tag.offsetY, "billboardFor ignored the documented lift floor")
			local lifted = BuildingKit.billboardFor("BAKERY", 3.5)
			assert(lifted.offsetY == 3.5, `billboardFor dropped a caller's lift ({lifted.offsetY})`)
			local roofMade = BuildingKit.roofTagFor("BAKERY", 12)
			assert(
				roofMade.text == "BAKERY" and roofMade.offsetY == 12,
				"roofTagFor lost its inputs"
			)
			assert(roofMade.sizeX == roof.sizeX, "roofTagFor changed the roof size")
		end
	)

	t:test(
		"round-08 signage: every identity hangs a screen-resolution name tag over its fascia",
		function()
			local ids = everyIdentity()
			assert(#ids == 18, `${#ids} identities, the kit draws 18`)
			for _, id in ids do
				for _, slabId in { SLAB, "B11:S11", "B56:S77" } do
					local plan = planAny(id, slabId, 2)
					local board = partNamed(plan, "FasciaBoard")
					assert(board ~= nil, `{id}/{slabId} has no fascia board`)
					local tag = board.billboard
					assert(
						tag ~= nil,
						`{id}/{slabId} has no screen-resolution name tag over its fascia`
					)
					local want = boardName(plan)
					assert(
						tag.text == want,
						`{id}/{slabId} name tag says "{tag.text}", its board says "{want}"`
					)
					assert(tag.text ~= "", `{id}/{slabId} name tag is blank`)
					-- World-proportional stud extents (a BillboardGui's scale components are studs).
					assert(
						tag.sizeX == BuildingKit.BILLBOARD.sizeX
							and tag.sizeY == BuildingKit.BILLBOARD.sizeY,
						`{id}/{slabId} name tag is {tag.sizeX}x{tag.sizeY} studs`
					)
					-- Big enough to fill the 7-stud facade, small enough to stay on it.
					assert(
						tag.sizeX >= 5 and tag.sizeX <= 7,
						`{id}/{slabId} tag is {tag.sizeX} studs wide`
					)
					assert(
						tag.maxDistance == BuildingKit.BILLBOARD.maxDistance,
						`{id}/{slabId} tag fades at {tag.maxDistance}`
					)
					-- Contrast: white caps on a semi-transparent dark plate.
					local ink = tag.ink
					local backing = tag.backing
					assert(
						ink ~= nil and isRgb(ink, 255, 255, 255),
						`{id}/{slabId} tag ink is not white`
					)
					assert(
						backing ~= nil and backing.r + backing.g + backing.b < 3 * 120,
						`{id}/{slabId} tag plate is not dark`
					)
					local alpha = tag.backingAlpha
					assert(
						alpha ~= nil and alpha > 0 and alpha < 1,
						`{id}/{slabId} tag plate is not semi-transparent ({tostring(alpha)})`
					)
					-- WHERE it hangs: clear of the board it names, and clear of the shop's own Neon board
					-- (which sits in the bay above the fascia - exactly where a constant lift lands).
					local tagBottom = board.y + tag.offsetY - tag.sizeY / 2
					assert(
						tag.offsetY >= BuildingKit.BILLBOARD.offsetY - 1e-9,
						`{id}/{slabId} tag lift is {tag.offsetY}, under the documented floor`
					)
					assert(
						tagBottom > board.y + board.sy / 2,
						`{id}/{slabId} tag sits on the board it names`
					)
					local sign = partNamed(plan, "Sign")
					assert(sign ~= nil, `{id}/{slabId} has no Neon board`)
					assert(
						tagBottom >= sign.y + sign.sy / 2 + BuildingKit.BILLBOARD.signGap - 1e-6,
						`{id}/{slabId} tag is swallowed by its own Neon board`
					)
				end
			end
		end
	)

	t:test(
		"round-08 signage: every identity's roof tag stands above its whole silhouette",
		function()
			-- A BillboardGui is camera-facing, so a roof-level tag names a shop from EVERY azimuth -
			-- including from behind, which is exactly how the canonical `street` pose views its nearest
			-- shops. This is the layer a compressed capture cannot lose to a roof.
			for _, id in everyIdentity() do
				local plan = planAny(id, SLAB, 2)
				local board = partNamed(plan, "FasciaBoard")
				assert(board ~= nil, `{id} has no fascia board`)
				local roof = board.roofTag
				assert(roof ~= nil, `{id} has no roof name tag`)
				assert(roof.text == boardName(plan), `{id} roof tag says "{roof.text}"`)
				assert(
					roof.maxDistance == BuildingKit.BILLBOARD_ROOF.maxDistance,
					`{id} roof tag fades at {roof.maxDistance}`
				)
				local tagBottom = board.y + roof.offsetY - roof.sizeY / 2
				assert(
					tagBottom >= planTop(plan) + BuildingKit.BILLBOARD_ROOF.lift - 1e-6,
					`{id} roof tag bottom ({tagBottom}) is under its own roof ({planTop(plan)})`
				)
				-- Two distinct layers: the roof tag must NOT land where the fascia tag already is, or the
				-- shadowing tag would double-print over its own board.
				local fasciaTag = board.billboard
				assert(fasciaTag ~= nil, `{id} has no fascia tag to compare with`)
				assert(
					roof.offsetY - fasciaTag.offsetY > roof.sizeY,
					`{id} roof tag overlaps the fascia tag ({roof.offsetY} vs {fasciaTag.offsetY})`
				)
			end
		end
	)

	t:test(
		"round-08 signage (D19): no blank glowing box - the Neon boards carry the name too",
		function()
			-- D19: "blank glowing boxes waste the differentiation". Before round-08 only a PLAYER's
			-- business had its name painted onto the Neon board (BuildingsSystem did it after the fact),
			-- so every ambience shop in the city wore a nameless glowing rectangle. The plan names the
			-- board now, so every drawer that paints labels names every shop.
			for _, id in everyIdentity() do
				local plan = planAny(id, SLAB, 2)
				local want = boardName(plan)
				local sign = partNamed(plan, "Sign")
				assert(sign ~= nil, `{id} has no Neon board`)
				local label = sign.label
				assert(label ~= nil, `{id} Neon board is a blank glowing box (D19)`)
				assert(
					label.text == want,
					`{id} Neon board says "{label.text}", the fascia "{want}"`
				)
				assert(label.face == "Back", `{id} Neon board faces {tostring(label.face)}`)
				-- The night trade's rooftop board carries it too.
				local roofSign = partNamed(plan, "RoofSign")
				if roofSign ~= nil then
					local roofLabel = roofSign.label
					assert(roofLabel ~= nil, `{id} rooftop board is blank`)
					assert(roofLabel.text == want, `{id} rooftop board says "{roofLabel.text}"`)
				end
			end
		end
	)

	t:test("round-08 signage: the ambience rung names every NPC shop the same way", function()
		-- BuildingKit.planFor(id, seed, {maxStuds}) is what WorldGenPlan calls for every ambience
		-- shop (the NPC neighbours on the empty plots), so the street read must not differ between a
		-- player's business and the shop next door.
		for _, id in AMBIENCE_IDS do
			for _, ceiling in { 24, 18 } do
				local plan = BuildingKit.planFor(id, 4242, { maxStuds = ceiling })
				local label = `{id}@{ceiling}`
				local board = partNamed(plan, "FasciaBoard")
				assert(board ~= nil, `{label} has no fascia board`)
				local tag = board.billboard
				assert(tag ~= nil, `{label} has no name tag`)
				assert(tag.text == boardName(plan), `{label} tag says "{tag.text}"`)
				assert(
					tag.maxDistance == BuildingKit.BILLBOARD.maxDistance,
					`{label} tag fades at {tag.maxDistance}`
				)
				local roof = board.roofTag
				assert(roof ~= nil, `{label} has no roof tag`)
				assert(
					board.y + roof.offsetY - roof.sizeY / 2
						>= planTop(plan) + BuildingKit.BILLBOARD_ROOF.lift - 1e-6,
					`{label} roof tag is under its own roof`
				)
			end
		end
	end)

	t:test(
		"round-08 signage: tag text is verbatim and constant per archetype, and unique to it",
		function()
			-- A critic OCRs the street and transcribes names. If the tag text drifted per slab the same
			-- shop type would read as two shops; if two archetypes shared a string the differentiation
			-- the whole kit exists for would collapse. So: constant per archetype, distinct across them.
			local owner: { [string]: string } = {}
			for _, id in everyIdentity() do
				local first: string? = nil
				for _, slabId in { "B11:S11", "B22:S22", "B33:S33", "B56:S77" } do
					local plan = planAny(id, slabId, 2)
					local board = partNamed(plan, "FasciaBoard")
					local tag = if board ~= nil then board.billboard else nil
					assert(tag ~= nil, `{id}/{slabId} has no name tag`)
					local text = (tag :: BillboardSpec).text
					assert(text ~= "", `{id}/{slabId} carries a blank name`)
					if first == nil then
						first = text
					else
						assert(
							text == first,
							`{id} reads "{text}" on {slabId} and "{first}" elsewhere`
						)
					end
				end
				local name = first :: string
				-- Caps, because a sign is read as a sign (the drawer uppercases again, idempotently).
				assert(name == string.upper(name), `{id} name "{name}" is not upper case`)
				local other = owner[name]
				assert(other == nil, `"{name}" is the tag of both {tostring(other)} and {id}`)
				owner[name] = id
			end
		end
	)
end
