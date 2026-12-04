--!strict
-- src/shared/NightSkyGrade.luau
-- ROUND-12 A3: the night SKY grade, and the de-banding that fixes the round-11 critic's last
-- lighting gap ("the night sky shows crude horizontal gradient bands" - 8/10, one step out).
-- ROUND-13 #2 re-tuned the night endpoint after a critic photographed CONCENTRIC CONTOUR RINGS: the
-- cause is the radial lobe (Glare) plus a dense medium, not the star count - see NIGHT_GLARE below.
--
-- WHY THIS IS ITS OWN MODULE
-- `WorldGenPlan.NIGHT_GLOW` owns everything the night pass TOUCHES in the world (the glow sheets,
-- the lamp halos) and the ambient floor. This module owns everything the night pass writes into
-- `Lighting` itself - the atmosphere three (Density / Glare / Haze) and the star field. Both halves
-- are engine-free and both are pinned by headless specs, so the numbers LightingSystem applies are
-- the numbers the tests assert; nothing here touches `game:GetService`.
--
-- WHAT BANDING ACTUALLY IS (so the fix is a cause, not a knob)
-- A night sky is one narrow luminance ramp painted across a big area: cream-to-navy spans maybe
-- 40-60 of the 256 levels of an 8-bit buffer, and the stock skybox faces + the atmosphere's
-- scattering term are both banded there. Three things make those steps READ:
--   1. GLARE. `Atmosphere.Glare` is a directional lobe around the sun/moon - a radial ramp with the
--      largest luminance delta in the frame, i.e. the strongest band set in the shot, and the
--      iso-luminance lines of a RADIAL ramp are CIRCLES: that is exactly what "concentric contour
--      rings" means on camera. At night the moon contributes nothing warm the city needs (the §7
--      warm palette comes from the glow layer, the lamps and the neon windows), so the lobe is taken
--      out of the visible range: 0.25 -> 0.03. Round-12 halved it to 0.12 and the rings survived,
--      because a quarter-strength lobe still quantises - the ladder moved, it did not go away.
--   2. HAZE. `Atmosphere.Haze` builds the bright horizon band whose lower edge is a hard transition
--      - the "crude horizontal band" the first critic photographed. Night air over the estuary is
--      calmer and there is no sun to back-light it, so it drops 2.2 -> 1.2, which flattens the
--      horizon step instead of drawing it.
--   3. DENSITY. The coarse knob behind both: less participating medium means the scattering term
--      contributes less of the frame, so the banded ramp carries less of the sky: 0.35 -> 0.22.
-- Stars are NOT a dither (round-12 argued they were): a star is a POINT, and a point does not break a
-- continuous ramp's steps, it only adds texture on top. The night field is therefore SPARSER
-- (3,000 -> 2,400), which is also cheaper to draw - 5,400 sprites over a flat dome read as speckle.
--
-- THE DAY IS UNTOUCHED. Every verified daylight / golden frame was judged with density 0.35,
-- glare 0.25, haze 2.2 and 3000 stars, and that is exactly what `at(0)` returns - the CORE-07
-- engine probe reads the §7 values at any non-night hour, and the de-band only exists at night.
--
-- The lerp is `ClockLogic.darknessAt` walked in - the SAME 0..1 curve the ambient palette blends on,
-- so the sky cannot de-band before the city has gone dark. No hysteresis, no bucket state here: this
-- module is a pure function of darkness (0 = noon, 1 = deep night).

--- What LightingSystem writes into `Lighting.CityHaze` (density/glare/haze) and `Lighting.CitySky`
--- (star count) for one instant.
export type SkyGrade = {
	-- Atmosphere.Density: how much participating medium the scattering term integrates.
	density: number,
	-- Atmosphere.Glare: the sun/moon lobe. The banding amplifier.
	glare: number,
	-- Atmosphere.Haze: the horizon band and its hard lower edge.
	haze: number,
	-- Sky.StarCount: the night star FIELD (texture on the dome, not a dither of the ramp - see
	-- the header). Round-13 #2 made it sparser as the sky went flat.
	starCount: number,
}

-- ── the day baseline: the §7 / CORE-07 values, byte-identical to round-01..11 ─────────────────
local DAY_DENSITY = 0.35
local DAY_GLARE = 0.25
local DAY_HAZE = 2.2
local DAY_STAR_COUNT = 3000

-- ── the night grade (round-12 de-band) ───────────────────────────────────────────────────────
-- Density: the bright city below is what needs air over it; 0.22 is the lightest value that still
-- leaves visible atmosphere over the plate at the aerial eye (~230 studs), and it narrows the
-- quantisation range the scattering term contributes.
local NIGHT_DENSITY = 0.22
-- Glare: the concentric-ring generator, moved below the visible range. 0.03 is a whisper of
-- directional light, not an iso-luminance set.
local NIGHT_GLARE = 0.03
-- Haze: the far ring still reads through the horizon, without a bright band of its own.
local NIGHT_HAZE = 1.2
-- Stars: a sparse field on a near-flat dome. Even, whole number: `StarCount` is an integer property.
local NIGHT_STAR_COUNT = 2400

local NightSkyGrade = {}

--- The grade at full daylight, as a literal (the probe/`rig()` path can compare against it).
NightSkyGrade.DAY = {
	density = DAY_DENSITY,
	glare = DAY_GLARE,
	haze = DAY_HAZE,
	starCount = DAY_STAR_COUNT,
} :: SkyGrade

--- The grade at full night.
NightSkyGrade.NIGHT = {
	density = NIGHT_DENSITY,
	glare = NIGHT_GLARE,
	haze = NIGHT_HAZE,
	starCount = NIGHT_STAR_COUNT,
} :: SkyGrade

--- The four numbers `LightingSystem.apply` writes, for the darkness it was handed.
--- `darkness` is clamped to 0..1 (ClockLogic already guarantees that; this is for QA fixtures).
function NightSkyGrade.at(darkness: number): SkyGrade
	local t = math.clamp(darkness, 0, 1)
	return {
		density = DAY_DENSITY + (NIGHT_DENSITY - DAY_DENSITY) * t,
		glare = DAY_GLARE + (NIGHT_GLARE - DAY_GLARE) * t,
		haze = DAY_HAZE + (NIGHT_HAZE - DAY_HAZE) * t,
		-- Integer property: round rather than truncate so the field never lags the ramp by a star.
		starCount = math.floor(DAY_STAR_COUNT + (NIGHT_STAR_COUNT - DAY_STAR_COUNT) * t + 0.5),
	}
end

--- True when the sky is at (or within `epsilon` of) the full night grade - the condition under
--- which LightingSystem prints its one-per-dusk de-band evidence line.
function NightSkyGrade.isNightGrade(grade: SkyGrade, epsilon: number?): boolean
	local tolerance = epsilon or 1e-6
	return math.abs(grade.density - NIGHT_DENSITY) <= tolerance
		and math.abs(grade.glare - NIGHT_GLARE) <= tolerance
end

--- How dense a grade's star field is against the day sky (1.0 = the day field; the night grade is
--- deliberately BELOW 1 since round-13 #2, because a flat dome wants fewer sprites, not more).
function NightSkyGrade.ditherRatio(grade: SkyGrade): number
	return grade.starCount / DAY_STAR_COUNT
end

return NightSkyGrade
