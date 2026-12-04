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
--      its gradient with the city's darkness. LightingSystem warns at boot if this drifts.

return function(t, m)
	local NightSkyGrade = m["game/NightSkyGrade"]
	local WorldGenPlan = m["game/WorldGenPlan"]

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
end
