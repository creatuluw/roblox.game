--!strict
-- tests/night_sky_grade.spec.luau
-- ROUND-12 A3: the night sky de-band grade, pinned headlessly.
-- ROUND-13 #2 re-pinned it after the critic photographed CONCENTRIC CONTOUR RINGS.
--
-- The round-11 critic's one remaining lighting gap was "the night sky shows crude horizontal
-- gradient bands" (8/10); round-12 halved the radial terms and added stars, and the rings survived.
-- Round-13 #2 removes the radial terms instead of dimming them. The fix is four numbers walked on
-- `ClockLogic.darknessAt`, applied by src/server/systems/LightingSystem.luau; the numbers live in
-- src/shared/NightSkyGrade.luau, which is engine-free, so this spec can pin exactly what the rig
-- writes at every hour.
--
-- What is asserted, in order:
--   1. `at(0)` IS the §7 / CORE-07 day baseline (0.35 / 0.25 / 2.2 / 3000) - the day poses and the
--      engine probe that reads them cannot move because of a night fix.
--   2. `at(1)` is the de-band: density 0.22, glare 0.03, haze 1.2, stars 2400.
--   3. The de-band direction is right for EACH cause of the banding (less medium, a lobe taken out of
--      the visible range, a flatter haze horizon, a sparser star field), and none of them overshoots
--      into a dead sky.
--   4. The grade is a clean ramp: monotone, clamped outside 0..1, and no step in the middle that
--      would itself draw a line across the sky.
--   5. The ROUND-10 night ambient FLOOR survived (48,60,82 / 54,68,92) - the de-band must not buy
--      its gradient with the city's darkness.
--   6. ROUND-14 #2: the DOME. The night sky target is FLAT DEEP NAVY RGB(12,18,34) reached by a
--      straight per-channel ramp (no hue rotation), it carries no warm component (the brown-amber
--      cast a critic photographed at 22:00), and the six night faces are a flat, gradient-free
--      family that cannot band - while the day faces and the day sky colour are untouched.
--   7. ROUND-18 #1: THE DOME AS GEOMETRY. The round-15 critic rejected the indoor512 cube swap twice
--      because the DOME PIXELS stayed amber-brown (83-93, 46-53, 2-5 at 22:00) - a face swap is an
--      instruction to the engine, not a colour you own. So `NightSkyGrade.DOME` now pins the part
--      LightingSystem builds: ONE Ball, radius 900, centred on the city, painted 12,18,34, plus 240
--      seeded star parts at radius 895 above the 12% horizon. `domeGrade` is the fade the part and
--      its stars walk (1 by day, 0 at full night, starting exactly where the faces used to swap).
--      A flat colour has no gradient, so the banding arcs have nothing to quantise.
--
-- ACCEPTANCE this spec backs (round-15 critic, measure it in Studio at 22:00): the avenue-a frame's
-- UPPER THIRD must read blue > red and land within +/-15 per channel of (12,18,34), with no banding
-- arcs - which is why the dome is a flat part whose colour is asserted here to the unit. Lamps,
-- windows and streetlight globes are world geometry INSIDE the dome (radius 900) and are drawn in
-- front of it, so lighting them can never be affected by any number in this file.

return function(t, m)
	local NightSkyGrade = m["game/NightSkyGrade"]
	local WorldGenPlan = m["game/WorldGenPlan"]
	-- The city span/centre the dome has to clear (560 x 416, centre 280,208) - read from the map
	-- module rather than retyped, so a map resize cannot silently put a building through the shell.
	local LifePlan = m["game/LifePlan"]
	local GEOMETRY = LifePlan.GEOMETRY

	local DAY = NightSkyGrade.DAY
	local NIGHT = NightSkyGrade.NIGHT

	local function isNumber(value: unknown, label: string): number
		assert(type(value) == "number", `{label} is not a number ({type(value)})`)
		return value :: number
	end

	local function close(a: number, b: number, tolerance: number?): boolean
		return math.abs(a - b) <= (tolerance or 1e-9)
	end

	t:test("day endpoint is the §7 baseline, untouched (CORE-07 probe stays truthful)", function()
		-- The historical literals, spelled out so a refactor cannot quietly move the daylight look.
		assert(close(DAY.density, 0.35), `day density {DAY.density} is not the §7 0.35`)
		assert(close(DAY.glare, 0.25), `day glare {DAY.glare} is not 0.25`)
		assert(close(DAY.haze, 2.2), `day haze {DAY.haze} is not 2.2`)
		assert(DAY.starCount == 3000, `day stars {DAY.starCount} are not 3000`)
		local at0 = NightSkyGrade.at(0)
		assert(
			close(at0.density, 0.35) and close(at0.density, DAY.density),
			"at(0) is not the day density"
		)
		assert(close(at0.glare, DAY.glare), "at(0) glare is not the day glare")
		assert(close(at0.haze, DAY.haze), "at(0) haze is not the day haze")
		assert(at0.starCount == DAY.starCount, `at(0) stars {at0.starCount} != {DAY.starCount}`)
	end)

	t:test("night endpoint is the de-band grade", function()
		local at1 = NightSkyGrade.at(1)
		assert(close(at1.density, 0.22), `night density {at1.density} is not 0.22`)
		assert(close(at1.glare, 0.03), `night glare {at1.glare} is not 0.03`)
		assert(close(at1.haze, 1.2), `night haze {at1.haze} is not 1.2`)
		assert(at1.starCount == 2400, `night stars {at1.starCount} are not 2400`)
		assert(
			close(at1.density, NIGHT.density) and close(at1.glare, NIGHT.glare),
			"at(1) is not the night density/glare"
		)
		assert(
			close(at1.haze, NIGHT.haze) and at1.starCount == NIGHT.starCount,
			"at(1) is not the night haze/star count"
		)
	end)

	t:test("each cause of the banding is addressed, and none overshoots", function()
		-- 1. Less participating medium: the banded scattering ramp carries less of the frame.
		assert(
			NIGHT.density < DAY.density,
			`night density {NIGHT.density} must be below the day {DAY.density}`
		)
		-- ...but the mood is still there: permanent air is part of the §7 night, a vacuum is not.
		assert(NIGHT.density >= 0.2, `night density {NIGHT.density} has thinned the air out`)
		-- 2. ROUND-13 #2: the sun/moon lobe is the RADIAL term - its iso-luminance lines are the
		-- concentric rings a critic photographed - so it is taken out of the visible range, not halved.
		assert(
			NIGHT.glare <= DAY.glare * 0.15,
			`night glare {NIGHT.glare} still draws a ring set (day lobe {DAY.glare})`
		)
		assert(NIGHT.glare > 0, "the moon must still have a lobe, however small")
		-- 3. The haze horizon band's hard lower edge is flattened, not deleted.
		assert(NIGHT.haze < DAY.haze, `night haze {NIGHT.haze} must be below the day {DAY.haze}`)
		assert(NIGHT.haze >= 1.0, `night haze {NIGHT.haze} removes the far-ring read`)
		-- 4. ROUND-13 #2: stars are POINTS, not a dither of a continuous ramp, so the field gets
		-- SPARSER on the flatter night dome (round-12's +80% was texture, not de-banding).
		assert(
			NIGHT.starCount <= DAY.starCount,
			`night stars {NIGHT.starCount} are more speckle than the flat dome wants ({DAY.starCount} day)`
		)
		assert(NIGHT.starCount >= DAY.starCount * 0.5, "a night sky still needs a star field")
		assert(NIGHT.starCount == math.floor(NIGHT.starCount), "StarCount must be an integer")
		local ratio = NightSkyGrade.ditherRatio(NIGHT)
		assert(close(ratio, NIGHT.starCount / DAY.starCount), "ditherRatio is not stars/day")
		assert(ratio < 1, `the night field {ratio} is denser than the day field`)
		assert(close(NightSkyGrade.ditherRatio(DAY), 1), "the day sky must report no extra dither")
	end)

	t:test("the grade is a clean ramp: monotone, clamped, no step of its own", function()
		local previous = NightSkyGrade.at(0)
		local samples = 400
		local maxDensityStep = 0
		local maxLumaStep = 0
		for i = 1, samples do
			local darkness = i / samples
			local grade = NightSkyGrade.at(darkness)
			-- Every lever moves one way as the light goes: density, glare, haze and the star field all
			-- fall toward the flat night dome (round-13 #2 reversed round-12's rising dither).
			assert(
				grade.density <= previous.density + 1e-12,
				`density re-rose at darkness {darkness}`
			)
			assert(grade.glare <= previous.glare + 1e-12, `glare re-rose at darkness {darkness}`)
			assert(grade.haze <= previous.haze + 1e-12, `haze re-rose at darkness {darkness}`)
			assert(
				grade.starCount <= previous.starCount,
				`the star field thickened at darkness {darkness}`
			)
			-- The property is typed as an integer: a fractional write would be a silent engine re-write.
			assert(grade.starCount == math.floor(grade.starCount), "star count must stay integral")
			assert(isNumber(grade.density, "density") > 0, "density went non-positive")
			-- A step in the grade is itself a line across the sky: 1/400 of the whole ramp is fine,
			-- a jump of a tenth of the day->night delta would draw its own band.
			maxDensityStep = math.max(maxDensityStep, previous.density - grade.density)
			maxLumaStep = math.max(maxLumaStep, math.abs(previous.glare - grade.glare))
			previous = grade
		end
		local densityDelta = DAY.density - NIGHT.density
		assert(
			maxDensityStep <= densityDelta / 50,
			`the density ramp steps by {maxDensityStep} - that is a visible band of its own`
		)
		assert(
			maxLumaStep <= (DAY.glare - NIGHT.glare) / 50,
			`the glare ramp steps by {maxLumaStep}`
		)
		-- Clamped: a QA fixture outside 0..1 cannot invent an over-night sky.
		local low = NightSkyGrade.at(-3)
		local high = NightSkyGrade.at(4)
		assert(
			close(low.density, DAY.density) and low.starCount == DAY.starCount,
			"at(-3) did not clamp to the day grade"
		)
		assert(
			close(high.density, NIGHT.density) and high.starCount == NIGHT.starCount,
			"at(4) did not clamp to the night grade"
		)
		assert(
			close(NightSkyGrade.at(0.5).density, (DAY.density + NIGHT.density) / 2),
			"the ramp is not linear in darkness"
		)
	end)

	t:test(
		"isNightGrade only fires on the full-night grade (the evidence line prints once)",
		function()
			assert(
				NightSkyGrade.isNightGrade(NightSkyGrade.at(1)),
				"at(1) must read as the night grade"
			)
			assert(not NightSkyGrade.isNightGrade(NightSkyGrade.at(0)), "at(0) must not")
			assert(not NightSkyGrade.isNightGrade(NightSkyGrade.at(0.99)), "0.99 must not")
			assert(
				NightSkyGrade.isNightGrade(NightSkyGrade.at(0.9999), 0.01),
				"epsilon is honoured"
			)
		end
	)

	t:test(
		"re-affirm: the ROUND-10 night floor survived the de-band (48,60,82 / 54,68,92)",
		function()
			local floorRgb = WorldGenPlan.NIGHT_GLOW.ambient
			local outdoorRgb = WorldGenPlan.NIGHT_GLOW.outdoorAmbient
			-- The literals LightingSystem.setupRig re-affirms at boot: a drift there warns in the console.
			assert(
				floorRgb.r == 48 and floorRgb.g == 60 and floorRgb.b == 82,
				`ambient floor drifted to {floorRgb.r},{floorRgb.g},{floorRgb.b}`
			)
			assert(
				outdoorRgb.r == 54 and outdoorRgb.g == 68 and outdoorRgb.b == 92,
				`outdoor floor drifted to {outdoorRgb.r},{outdoorRgb.g},{outdoorRgb.b}`
			)
			-- Still cold (the night read depends on it) and still above the round-08 floor it replaced.
			assert(floorRgb.b > floorRgb.r, "the night floor is no longer cold")
			assert(
				floorRgb.r + floorRgb.g + floorRgb.b >= 38 + 48 + 66 + 30,
				"the night floor fell back to round-08"
			)
			assert(outdoorRgb.b > outdoorRgb.r, "the outdoor floor is no longer cold")
			-- The de-band is a SKY change: it must not have moved a single floor unit.
			local sky = NightSkyGrade.at(1)
			assert(
				close(sky.density, 0.22),
				"de-band density is not 0.22 over the re-affirmed floor"
			)
		end
	)

	-- ── ROUND-14 #2: the dome (colour target + the six faces) ──────────────────────────────────

	t:test("the night sky target is FLAT DEEP NAVY 12,18,34 - no hue rotation", function()
		local navy = NightSkyGrade.NIGHT_NAVY
		-- The literal, spelled out: this is the colour a critic judges the 22:00 upper-third against.
		assert(
			navy.r == 12 and navy.g == 18 and navy.b == 34,
			`navy drifted to {navy.r},{navy.g},{navy.b}`
		)
		local at1 = NightSkyGrade.at(1)
		assert(
			at1.sky.r == 12 and at1.sky.g == 18 and at1.sky.b == 34,
			`at(1) sky {at1.sky.r},{at1.sky.g},{at1.sky.b} is not the flat navy`
		)
		assert(NightSkyGrade.isDeepNavy(at1.sky), "at(1) is not the deep navy by its own predicate")
		-- The predicate is exact by default: a tolerance is opt-in, never implicit.
		assert(
			not NightSkyGrade.isDeepNavy({ r = 13, g = 18, b = 34 }),
			"isDeepNavy accepted a one-unit drift with no tolerance"
		)
		assert(
			NightSkyGrade.isDeepNavy({ r = 13, g = 18, b = 34 }, 1),
			"isDeepNavy did not honour a tolerance"
		)
		-- No warm component: a brown-amber sky needs red at or above blue. Assert a wide margin so a
		-- future "just nudge it" cannot walk the sky back towards amber.
		assert(
			NightSkyGrade.isCoolNavy(at1.sky),
			`at(1) sky {at1.sky.r},{at1.sky.g},{at1.sky.b} reads warm`
		)
		assert(at1.sky.b > at1.sky.g and at1.sky.g > at1.sky.r, "the navy is not blue-dominant")
		assert(at1.sky.r * 2 <= at1.sky.b, "red is too close to blue - that is the amber cast")
		-- Deep: every channel under the level where a night sky still reads as sky.
		assert(at1.sky.r <= 20 and at1.sky.g <= 26 and at1.sky.b <= 40, "the night sky is not deep")
		-- NIGHT.night endpoint is the same literal (one source, not two).
		assert(NightSkyGrade.NIGHT.sky == NightSkyGrade.NIGHT_NAVY, "NIGHT.sky is not NIGHT_NAVY")
	end)

	t:test(
		"the dome colour is a straight per-channel ramp (no hue rotation) and the day end is §7",
		function()
			-- The day end of the ramp is the §7 atmosphere colour: the CORE-07 daylight probe reads it.
			local daySky = NightSkyGrade.DAY_SKY
			assert(
				daySky.r == 214 and daySky.g == 204 and daySky.b == 190,
				"the day sky colour moved"
			)
			local at0 = NightSkyGrade.at(0)
			assert(
				at0.sky.r == 214 and at0.sky.g == 204 and at0.sky.b == 190,
				"at(0) sky is not the §7 day colour"
			)
			assert(NightSkyGrade.DAY.sky == NightSkyGrade.DAY_SKY, "DAY.sky is not DAY_SKY")
			-- A per-channel ramp: the midpoint is the component-wise midpoint, to the unit. A hue-rotating
			-- grade (an HSV walk) would not land there, and `mathematically` cannot be faked by rounding.
			local mid = NightSkyGrade.at(0.5).sky
			local function midpoint(a: number, b: number): number
				return math.floor((a + b) / 2 + 0.5)
			end
			assert(mid.r == midpoint(214, 12), `mid sky red {mid.r} is not the channel midpoint`)
			assert(mid.g == midpoint(204, 18), `mid sky green {mid.g} is not the channel midpoint`)
			assert(mid.b == midpoint(190, 34), `mid sky blue {mid.b} is not the channel midpoint`)
			-- Monotone, clamped and integral everywhere on the ramp: an 8-bit channel with a step would
			-- itself draw a line, and a non-integer would be a silent engine re-write. The three channels
			-- are walked explicitly (not by indexing a literal) so the ramp's monotonicity is checked
			-- per channel, in strict types.
			local previous = NightSkyGrade.at(0).sky
			for i = 1, 400 do
				local sky = NightSkyGrade.at(i / 400).sky
				assert(sky.r == math.floor(sky.r), `sky red is fractional at darkness {i / 400}`)
				assert(sky.g == math.floor(sky.g), `sky green is fractional at darkness {i / 400}`)
				assert(sky.b == math.floor(sky.b), `sky blue is fractional at darkness {i / 400}`)
				assert(sky.r <= previous.r, `sky red re-rose at darkness {i / 400}`)
				assert(sky.g <= previous.g, `sky green re-rose at darkness {i / 400}`)
				assert(sky.b <= previous.b, `sky blue re-rose at darkness {i / 400}`)
				previous = sky
			end
			local high = NightSkyGrade.at(4).sky
			local low = NightSkyGrade.at(-3).sky
			assert(NightSkyGrade.isDeepNavy(high), "the sky ramp did not clamp to the navy")
			assert(
				low.r == 214 and low.g == 204 and low.b == 190,
				"the sky ramp did not clamp to day"
			)
		end
	)

	t:test("the night dome wears the FLAT face family - the rings cannot be painted in", function()
		local nightFaces = NightSkyGrade.NIGHT_FACES
		local dayFaces = NightSkyGrade.DAY_FACES
		-- Explicitly listed (not indexed by a loop variable): strict types, and a reader can see the
		-- six faces of each family in one place.
		local dayList =
			{ dayFaces.bk, dayFaces.dn, dayFaces.ft, dayFaces.lf, dayFaces.rt, dayFaces.up }
		local nightList = {
			nightFaces.bk,
			nightFaces.dn,
			nightFaces.ft,
			nightFaces.lf,
			nightFaces.rt,
			nightFaces.up,
		}
		assert(#dayList == 6, "the day family is not six faces")
		assert(#nightList == 6, "the night family is not six faces")
		for index = 1, 6 do
			local dayFace = dayList[index]
			local nightFace = nightList[index]
			assert(type(dayFace) == "string" and dayFace ~= "", `day face {index} is missing`)
			assert(type(nightFace) == "string" and nightFace ~= "", `night face {index} is missing`)
			-- The DAY faces are the stock painted sky, unchanged since round-01.
			assert(
				string.find(dayFace, "textures/sky/sky512_", 1, true) ~= nil,
				`day face {index} is not the stock sky512 family: {dayFace}`
			)
			-- The NIGHT faces are the flat indoor cube: one family, no painted-sky leftovers.
			assert(
				string.find(nightFace, "textures/sky/indoor512_", 1, true) ~= nil,
				`night face {index} is not the flat indoor family: {nightFace}`
			)
			assert(nightFace ~= dayFace, `face {index} did not change at night`)
			-- Every face is a bundled engine texture: no asset id to fail on in a playtest.
			assert(
				string.find(nightFace, "rbxasset://", 1, true) == 1,
				`night face {index} is not a bundled rbxasset: {nightFace}`
			)
		end
		-- The swap is a switch, placed late: the day faces own the whole lit day / golden pose, the
		-- night faces own the rest.
		local swap = NightSkyGrade.NIGHT_FACE_SWAP
		assert(type(swap) == "number" and swap > 0.8 and swap <= 1, `swap {swap} is not late dusk`)
		assert(not NightSkyGrade.usesNightFaces(0), "the day sky must keep the stock faces")
		assert(not NightSkyGrade.usesNightFaces(0.5), "golden dusk must keep the stock faces")
		assert(not NightSkyGrade.usesNightFaces(swap - 0.001), "the swap fired early")
		assert(NightSkyGrade.usesNightFaces(swap), "the swap did not fire at the threshold")
		assert(NightSkyGrade.usesNightFaces(1), "full night is not wearing the flat faces")
		assert(NightSkyGrade.skyFacesAt(1) == nightFaces, "skyFacesAt(1) is not the night set")
		assert(NightSkyGrade.skyFacesAt(0) == dayFaces, "skyFacesAt(0) is not the day set")
		-- The 22:00 street pose: darkness is 1 for the whole dark window.
		assert(
			NightSkyGrade.skyFacesAt(1).up ~= dayFaces.up,
			"the 22:00 zenith is still the painted sky"
		)
	end)

	-- ── ROUND-18 #1: the navy night dome, as geometry ────────────────────────────────────────
	-- ACCEPTANCE (round-15 critic): at 22:00, avenue-a's upper third must read blue > red, within
	-- +/-15 of (12,18,34), and show no banding arcs. These tests pin the numbers behind that frame.

	t:test(
		"the night dome is ONE flat navy Ball centred on the city and bigger than the map",
		function()
			local DOME = NightSkyGrade.DOME
			-- The literal a critic re-measures: the dome PIXELS are this colour, not an atmosphere tint.
			assert(
				DOME.color.r == 12 and DOME.color.g == 18 and DOME.color.b == 34,
				`dome colour drifted to {DOME.color.r},{DOME.color.g},{DOME.color.b}`
			)
			-- Blue > red with a wide margin: the r14/r15 frames read (83-93, 46-53, 2-5), i.e. red on top.
			assert(DOME.color.b > DOME.color.g, "the dome sky is not blue-dominant")
			assert(DOME.color.g > DOME.color.r, "the dome sky still reads warm (g <= r)")
			assert(
				DOME.color.r * 2 <= DOME.color.b,
				"red is too close to blue - that is the amber cast"
			)
			assert(NightSkyGrade.isDeepNavy(DOME.color), "the dome is not the deep navy predicate")
			assert(NightSkyGrade.isCoolNavy(DOME.color), "the dome carries a warm component")
			-- Radius 900 > every dimension of the built city, so nothing pokes through the shell.
			assert(DOME.radius == 900, `dome radius {DOME.radius} is not 900`)
			local spanX = isNumber(GEOMETRY.spanX, "GEOMETRY.spanX")
			local spanZ = isNumber(GEOMETRY.spanZ, "GEOMETRY.spanZ")
			assert(
				DOME.radius > spanX,
				`dome radius {DOME.radius} does not clear the city span {spanX}`
			)
			assert(
				DOME.radius > spanZ,
				`dome radius {DOME.radius} does not clear the city span {spanZ}`
			)
			-- ...and clears the furthest corner of the plate, measured from the dome's own centre.
			local halfDiagonal = math.sqrt((spanX / 2) ^ 2 + (spanZ / 2) ^ 2)
			assert(
				DOME.radius > halfDiagonal * 2,
				`dome radius {DOME.radius} leaves no margin over the plate half-diagonal {halfDiagonal}`
			)
			-- Centred on the city, so the shell is equidistant from every block.
			assert(
				DOME.center.x == GEOMETRY.centerX and DOME.center.z == GEOMETRY.centerZ,
				`dome centre {DOME.center.x},{DOME.center.z} is not the city centre`
			)
			assert(DOME.center.y == 0, `dome centre y {DOME.center.y} rose off the ground plane`)
			-- Stars sit a few studs INSIDE the shell: the camera stands inside the dome, so a star nearer
			-- than the shell draws in front of it (outside it would be culled by the opaque ball).
			assert(
				DOME.starRadius < DOME.radius and DOME.starRadius > DOME.radius - 20,
				`star radius {DOME.starRadius} is not a shell inset of {DOME.radius}`
			)
			assert(DOME.starCount == 240, `dome stars {DOME.starCount} are not 240`)
			assert(
				DOME.starSizeMin == 0.4 and DOME.starSizeMax == 1.2,
				`dome star sizes drifted to {DOME.starSizeMin}..{DOME.starSizeMax}`
			)
			assert(DOME.starSeed == 20261204, `dome star seed drifted to {DOME.starSeed}`)
			assert(DOME.horizonMin == 0.12, `dome horizon drifted to {DOME.horizonMin}`)
			assert(DOME.tag == "NightDome", `dome tag drifted to {DOME.tag}`)
		end
	)

	t:test(
		"domeGrade fades the dome in where the faces used to swap (1 by day, 0 at night)",
		function()
			-- Roblox Transparency semantics: 1 = invisible, 0 = opaque.
			assert(close(NightSkyGrade.domeGrade(0), 1), "the day dome is not invisible")
			assert(close(NightSkyGrade.domeGrade(1), 0), "the full-night dome is not opaque")
			-- Invisible for the WHOLE lit day and the bright half of dusk - the verified daylight and
			-- golden frames must never see geometry in the sky.
			assert(close(NightSkyGrade.domeGrade(0.5), 1), "golden dusk already shows the dome")
			assert(close(NightSkyGrade.domeGrade(0.89), 1), "the dome faded in before late dusk")
			-- It starts exactly where the hard face swap was, which is why the swap no longer pops.
			local swap = NightSkyGrade.NIGHT_FACE_SWAP
			assert(
				close(NightSkyGrade.domeGrade(swap), 1),
				"the fade does not start at NIGHT_FACE_SWAP"
			)
			assert(
				NightSkyGrade.domeGrade(swap + 0.001) < 1,
				"the fade did not start after the swap"
			)
			-- A smooth ramp in between: monotone, never a step of its own (a step would be a visible pop).
			-- Walked across the fade window itself (0.90..1.0), where the whole fade lives.
			local previous = NightSkyGrade.domeGrade(swap)
			local biggestStep = 0
			for i = 1, 400 do
				local value = NightSkyGrade.domeGrade(swap + (1 - swap) * (i / 400))
				assert(value <= previous + 1e-12, `the dome re-faded inside the window at step {i}`)
				biggestStep = math.max(biggestStep, previous - value)
				previous = value
			end
			assert(biggestStep <= 0.01, `the dome fade steps by {biggestStep} - that is a pop`)
			assert(close(previous, 0), "the dome fade never reached opaque navy")
			-- Halfway through the fade window the dome is half transparent (a straight walk, not a curve
			-- that would spend the whole dusk arriving).
			assert(
				close(NightSkyGrade.domeGrade((swap + 1) / 2), 0.5, 1e-9),
				"the dome fade is not linear across the swap window"
			)
			-- Clamped like every other grade: a QA fixture outside 0..1 cannot invent a sky.
			assert(close(NightSkyGrade.domeGrade(-3), 1), "domeGrade did not clamp below 0")
			assert(close(NightSkyGrade.domeGrade(4), 0), "domeGrade did not clamp above 1")
		end
	)

	t:test("the 240 stars are seeded, deterministic and all above the 12% horizon", function()
		local DOME = NightSkyGrade.DOME
		local first = NightSkyGrade.starField()
		local second = NightSkyGrade.starField()
		assert(#first == DOME.starCount, `the star field has {#first} stars, not {DOME.starCount}`)
		assert(#second == #first, "two starField calls disagree on the count")
		local horizonY = DOME.center.y + DOME.starRadius * DOME.horizonMin
		for index, star in first do
			-- Determinism: the same seed, the same sky - on this machine and on the next server.
			local twin = second[index]
			assert(
				close(star.x, twin.x, 1e-9)
					and close(star.y, twin.y, 1e-9)
					and close(star.z, twin.z, 1e-9)
					and close(star.size, twin.size, 1e-9),
				`star {index} is not reproducible from the seed`
			)
			-- On the shell: every star is exactly at starRadius from the dome centre.
			local dx = star.x - DOME.center.x
			local dy = star.y - DOME.center.y
			local dz = star.z - DOME.center.z
			local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
			assert(
				close(distance, DOME.starRadius, 1e-6),
				`star {index} is {distance} from the centre`
			)
			-- Above the horizon floor the contract spells out (12% of the dome height): the lower shell
			-- stays empty so no star ever sits below the skyline.
			assert(
				star.y >= horizonY - 1e-6,
				`star {index} at y={star.y} is below the horizon floor {horizonY}`
			)
			-- And inside the visible dome, which is what makes it draw in front of the opaque shell.
			assert(
				star.y <= DOME.center.y + DOME.starRadius + 1e-6,
				`star {index} escaped the shell`
			)
			assert(
				star.size >= DOME.starSizeMin and star.size <= DOME.starSizeMax,
				`star {index} size {star.size} is outside {DOME.starSizeMin}..{DOME.starSizeMax}`
			)
		end
		-- 240 distinct points, not a stack: two stars on the same spot would read as one bright dot.
		for index = 2, #first do
			local a = first[index]
			local b = first[index - 1]
			local separation = math.abs(a.x - b.x) + math.abs(a.y - b.y) + math.abs(a.z - b.z)
			assert(separation > 0.5, `stars {index - 1} and {index} are on the same spot`)
		end
	end)

	t:test("the physical stars own the night: the stock star field is emptied at night", function()
		-- By day the stock Sky keeps the verified field (CORE-07 reads 3000 at any non-night hour).
		assert(NightSkyGrade.skyStarsAt(0) == NightSkyGrade.DAY.starCount, "the day field moved")
		assert(NightSkyGrade.skyStarsAt(0.5) == NightSkyGrade.at(0.5).starCount, "dusk moved")
		-- Once the dome starts to fade in, Sky.StarCount goes to 0: 240 physical stars are the night.
		local fadeStart = NightSkyGrade.NIGHT_FACE_SWAP + 0.001
		assert(NightSkyGrade.skyStarsAt(fadeStart) == 0, "the stock stars survived the dome")
		assert(NightSkyGrade.skyStarsAt(1) == 0, "the 22:00 sky still asks for stock stars")
		-- The GRADE is untouched: the round-13/14 de-band contract still reports its own field, so this
		-- round changes what the engine DRAWS, never the ramp the earlier specs pin.
		assert(
			NightSkyGrade.at(1).starCount == NightSkyGrade.NIGHT.starCount,
			"the night grade moved"
		)
	end)
end
