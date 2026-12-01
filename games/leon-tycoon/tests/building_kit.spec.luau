--!strict
-- tests/building_kit.spec.luau
-- Contract for src/shared/BuildingKit.luau: the deterministic per-business building plan
-- (LTY-23, GAME_SPEC §7 — 12–48 stud buildings on an 8x8 slab, palette from ADR-014).
--
-- Pins the part list (body / roof / door / sign / 2 window strips), the archetype heights, the
-- slab-centre placement, the district wall colours, the night-venue brick roof, the brass door
-- and determinism (same slab → same plan, different slab → different hue).
--
-- Runs headless via `lune run tools/test.luau leon-tycoon`. The engine half
-- (src/server/systems/BuildingsSystem.luau) needs Instances, so it is a Studio playtest.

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
}

type Plan = {
	parts: { PartSpec },
	meta: { height: number, footprint: number },
}

type ArchetypeView = {
	id: string,
	name: string,
	window: string,
}

return function(t, m)
	local BuildingKit = m["game/BuildingKit"]
	local CityLogic = m["game/CityLogic"]
	local Catalog = m["game/Catalog"]

	-- The plan takes an injected layout (shared modules stay require-free), so bind CityLogic
	-- once, exactly as BuildingsSystem does at boot.
	BuildingKit.bind(CityLogic)

	local SLAB = "B12:S34"

	local function archetype(id: string): ArchetypeView
		local row = Catalog.get(id)
		assert(row ~= nil, `catalog has no archetype "{id}"`)
		return { id = row.id, name = row.name, window = row.window }
	end

	local function planFor(id: string, slabId: string, stars: number): Plan
		return BuildingKit.plan(archetype(id), slabId, stars)
	end

	local function partNamed(plan: Plan, name: string): PartSpec?
		for _, part in plan.parts do
			if part.name == name then
				return part
			end
		end
		return nil
	end

	local function isRgb(color: Rgb, r: number, g: number, b: number): boolean
		return color.r == r and color.g == g and color.b == b
	end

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
		}, "|")
	end

	t:test("a Bakery on a slab is 6 parts: body, roof, door, sign, two windows", function()
		local plan = planFor("Bakery", SLAB, 1)
		assert(#plan.parts == 6, `Bakery plan has {#plan.parts} parts, expected 6`)
		local order: { string } = { "Body", "Roof", "Door", "Sign", "Window1", "Window2" }
		for index, name in order do
			local part = plan.parts[index]
			assert(part ~= nil, `part {index} is missing`)
			assert(
				part.name == name,
				`part {index} is {part.name}, expected {name} (build order matters)`
			)
		end
		assert(plan.meta.height == 14, `meta.height is {plan.meta.height}, expected 14`)
		assert(plan.meta.footprint == 8, `meta.footprint is {plan.meta.footprint}, expected 8`)
	end)

	t:test(
		"heights follow §7: shops 14, venues 20-32, Theatre 40, Hotel 48, unknown 14",
		function()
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
			assert(BuildingKit.heightFor("Bakery") == 14, "Bakery is not 14 studs")
			assert(BuildingKit.heightFor("Hotel") == 48, "Hotel is not 48 studs")
			assert(BuildingKit.heightFor("Submarine") == 14, "an unknown archetype is not 14 studs")
		end
	)

	t:test("the body fills the slab height and sits on the slab top (y = 1)", function()
		local plan = planFor("Bakery", SLAB, 1)
		local body = partNamed(plan, "Body")
		assert(body ~= nil, "no Body part")
		local wantY = 1 + 14 / 2
		assert(body.sy == 14, `body is {body.sy} studs tall, expected 14`)
		assert(body.y == wantY, `body centre y is {body.y}, expected {wantY}`)
		assert(body.sx == 7 and body.sz == 7, `body is {body.sx}x{body.sz}, expected 7x7`)

		local roof = partNamed(plan, "Roof")
		assert(roof ~= nil, "no Roof part")
		assert(roof.y == 1 + 14 + 0.3, `roof centre y is {roof.y}, expected 15.3`)
		assert(roof.sy == 0.6, `roof is {roof.sy} thick, expected 0.6`)
	end)

	t:test("every part sits inside the slab footprint (+-4.5 studs of the slab centre)", function()
		for _, id in { "Bakery", "Diner", "Cinema", "Theatre", "Hotel" } do
			local plan = planFor(id, SLAB, 3)
			local centerX, centerZ = CityLogic.slabCenterWorld(SLAB)
			for _, part in plan.parts do
				assert(
					math.abs(part.x - centerX) <= 4.5,
					`{id} {part.name} x is {part.x}, slab centre {centerX} +-4.5`
				)
				assert(
					math.abs(part.z - centerZ) <= 4.5,
					`{id} {part.name} z is {part.z}, slab centre {centerZ} +-4.5`
				)
				assert(part.y >= 1, `{id} {part.name} starts below the slab top (y = {part.y})`)
			end
		end
	end)

	t:test("the door is brass on the +z face and tagged Door", function()
		local plan = planFor("Cafe", SLAB, 1)
		local door = partNamed(plan, "Door")
		assert(door ~= nil, "no Door part")
		assert(
			isRgb(door.color, 217, 164, 65),
			`door is ({door.color.r}, {door.color.g}, {door.color.b}), expected brass (217, 164, 65)`
		)
		assert(door.material == "SmoothPlastic", `door material is {door.material}`)
		assert(door.sx == 2 and door.sy == 5, `door is {door.sx}x{door.sy}, expected 2x5`)
		local _, centerZ = CityLogic.slabCenterWorld(SLAB)
		assert(door.z > centerZ, "the door is not on the +z front face")
		local tagged = false
		for _, tag in door.tags do
			if tag == "Door" then
				tagged = true
			end
		end
		assert(tagged, "the door is not tagged Door")
	end)

	t:test("night venues get a brick roof and a brass sign; day shops slate and teal", function()
		local diner = planFor("Diner", SLAB, 2)
		local dinerRoof = partNamed(diner, "Roof")
		local dinerSign = partNamed(diner, "Sign")
		assert(dinerRoof ~= nil and dinerSign ~= nil, "the Diner plan has no roof or sign")
		assert(
			isRgb(dinerRoof.color, 181, 72, 47),
			`Diner roof is ({dinerRoof.color.r}, {dinerRoof.color.g}, {dinerRoof.color.b}), expected brick (181, 72, 47)`
		)
		assert(
			isRgb(dinerSign.color, 217, 164, 65),
			`Diner sign is ({dinerSign.color.r}, {dinerSign.color.g}, {dinerSign.color.b}), expected brass`
		)

		local bakery = planFor("Bakery", SLAB, 2)
		local bakeryRoof = partNamed(bakery, "Roof")
		local bakerySign = partNamed(bakery, "Sign")
		assert(bakeryRoof ~= nil and bakerySign ~= nil, "the Bakery plan has no roof or sign")
		assert(
			isRgb(bakeryRoof.color, 74, 85, 104),
			`Bakery roof is ({bakeryRoof.color.r}, {bakeryRoof.color.g}, {bakeryRoof.color.b}), expected slate (74, 85, 104)`
		)
		assert(
			isRgb(bakerySign.color, 46, 139, 139),
			`Bakery sign is ({bakerySign.color.r}, {bakerySign.color.g}, {bakerySign.color.b}), expected canal teal`
		)
		assert(bakerySign.material == "Neon", `sign material is {bakerySign.material}`)
	end)

	t:test("walls are cream up to ★3 and slate from ★4", function()
		local function bodyColor(stars: number): Rgb
			local body = partNamed(planFor("Grocer", SLAB, stars), "Body")
			assert(body ~= nil, "no Body part")
			return body.color
		end
		-- The hue jitter is +-3%, so cream (~242/232/213) stays bright and slate stays dark.
		for _, stars in { 1, 2, 3 } do
			local color = bodyColor(stars)
			assert(color.r > 200 and color.g > 190, `★{stars} wall is not cream`)
		end
		for _, stars in { 4, 5 } do
			local color = bodyColor(stars)
			assert(color.r < 110 and color.b > color.r, `★{stars} wall is not slate`)
		end
		local cream = BuildingKit.wallColor(1)
		local slate = BuildingKit.wallColor(4)
		assert(isRgb(cream, 242, 232, 213), "wallColor(1) is not cream #F2E8D5")
		assert(isRgb(slate, 74, 85, 104), "wallColor(4) is not slate #4A5568")
	end)

	t:test("window strips are glass at 55% and 80% of the height", function()
		local plan = planFor("Cinema", SLAB, 3)
		assert(#plan.parts == 6, `Cinema plan has {#plan.parts} parts, expected 6`)
		local low = partNamed(plan, "Window1")
		local high = partNamed(plan, "Window2")
		assert(low ~= nil and high ~= nil, "the Cinema plan is missing a window strip")
		assert(low.y == 1 + 32 * 0.55, `Window1 y is {low.y}, expected 18.6`)
		assert(high.y == 1 + 32 * 0.8, `Window2 y is {high.y}, expected 26.6`)
		assert(
			isRgb(low.color, 217, 232, 242),
			`window is ({low.color.r}, {low.color.g}, {low.color.b}), expected #D9E8F2`
		)
		assert(low.material == "Glass", `window material is {low.material}`)
		assert(low.sx == 6 and low.sy == 1.5, `window is {low.sx}x{low.sy}, expected 6x1.5`)
	end)

	t:test("hashId is a stable 0..99999 sum of bytes", function()
		assert(BuildingKit.hashId("B12:S34") == BuildingKit.hashId("B12:S34"), "hash is unstable")
		local hash = BuildingKit.hashId("")
		assert(hash == 0, `hash("") is {hash}, expected 0`)
		-- "AB" -> (0*31+65) % 100000 = 65 -> (65*31+66) % 100000 = 2081.
		assert(BuildingKit.hashId("AB") == 2081, `hash("AB") is {BuildingKit.hashId("AB")}`)
		for _, id in { "B11:S11", "B12:S34", "B68:S77", "B45:S23" } do
			local value = BuildingKit.hashId(id)
			assert(value >= 0 and value < 100000, `hash("{id}") is {value}, outside 0..99999`)
		end
	end)

	t:test("the plan is deterministic: two calls are identical", function()
		local first = planFor("Hotel", SLAB, 5)
		local again = planFor("Hotel", SLAB, 5)
		assert(#again.parts == #first.parts, "part count differs between calls")
		for index = 1, #first.parts do
			assert(
				signature(again.parts[index]) == signature(first.parts[index]),
				`part {index} differs`
			)
		end
		assert(again.meta.height == first.meta.height, "meta.height differs between calls")
		assert(again.meta.footprint == first.meta.footprint, "meta.footprint differs between calls")
	end)

	t:test("different slabs keep the shape but shift the body hue", function()
		local base = planFor("Bakery", SLAB, 2)
		local baseBody = partNamed(base, "Body")
		assert(baseBody ~= nil, "no Body part")
		local variants = 0
		for _, other in { "B11:S11", "B13:S21", "B24:S45", "B55:S12", "B67:S73" } do
			local plan = planFor("Bakery", other, 2)
			assert(#plan.parts == #base.parts, `{other} has {#plan.parts} parts, expected 6`)
			local body = partNamed(plan, "Body")
			assert(body ~= nil, `{other} has no Body part`)
			assert(
				body.sy == baseBody.sy and body.sx == baseBody.sx,
				`{other} body size changed with the slab id`
			)
			if
				body.color.r ~= baseBody.color.r
				or body.color.g ~= baseBody.color.g
				or body.color.b ~= baseBody.color.b
			then
				variants += 1
			end
			-- Same district palette: the jitter must stay a jitter, not a colour change.
			assert(
				math.abs(body.color.r - baseBody.color.r) <= 8,
				`{other} body red moved by more than the +-3% jitter`
			)
		end
		assert(variants > 0, "every slab produced the same body colour - no per-instance variation")
	end)

	t:test("plan without a bound layout is passed CityLogic explicitly", function()
		local plan = BuildingKit.plan(archetype("Newsstand"), "B11:S11", 1, CityLogic)
		local body = partNamed(plan, "Body")
		assert(body ~= nil, "no Body part")
		local x, z = CityLogic.slabCenterWorld("B11:S11")
		assert(body.x == x and body.z == z, "the explicit-layout plan is off the slab centre")
	end)
end
