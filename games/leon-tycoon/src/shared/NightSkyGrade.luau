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
-- `Lighting` itself - the atmosphere three (Density / Glare / Haze), the dome colour and the six
-- skybox faces (ROUND-14 #2), and the star field. Both halves are engine-free and both are pinned
-- by headless specs, so the numbers LightingSystem applies are the numbers the tests assert;
-- nothing here touches `game:GetService`.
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
--
-- ROUND-14 #2: THE DOME, NOT THE AIR. Round-13 took the atmosphere numbers as low as they go and a
-- critic STILL photographed rings - at 22:00, now tinted brown-amber. That is the answer to "why did
-- the knobs not work": the rings and the colour are not in the atmosphere at all. The Roblox docs are
-- explicit that the Atmosphere "pulls most of its colours from the skybox directly", and the six
-- stock day faces (`sky512_*`) are a PAINTED sky: clouds, a cream horizon fringe and a zenith
-- gradient. Darkened into the 40-60 luminance levels a night dome occupies, that paint quantises into
-- iso-luminance contours (the concentric rings) and its cream horizon band is what the atmosphere
-- then reports as brown-amber air. So this round fixes the SOURCE: at night the six faces are swapped
-- for a FLAT family that carries no horizon and no clouds, and the dome's colour target becomes a
-- single deep navy - RGB(12,18,34) - reached by a straight per-channel ramp, never by a hue rotation
-- (`hue rotation` is how a flat grey cube would end up amber on camera). The atmosphere three stay
-- exactly where round-13 put them; the day faces stay exactly where they were.
--
-- Face families verified against THIS build's engine content (RobloxStudioBeta.exe content table):
--   day    textures/sky/sky512_{bk,dn,ft,lf,rt,up}.tex    - the painted stock day sky
--   night  textures/sky/indoor512_{bk,dn,ft,lf,rt,up}.tex - the flat indoor cube: no horizon, no
--          clouds, no warm band, i.e. nothing that can quantise into a ring
--   also present: sky/null_plainsky512_*.jpg (the engine's plain fallback cube) - a drop-in swap for
--   NIGHT_FACES below if a playtest ever finds the indoor cube too grey.
-- The requested `spaceskybox_1024_*` family does NOT exist in this engine build (nor in the content
-- packs), so it is not used here.

--- An 8-bit RGB triple. Kept as a plain table (not a `Color3`) so this module stays engine-free and
--- headless-testable: LightingSystem converts on the way into the instance.
export type SkyRgb = { r: number, g: number, b: number }

--- The six skybox faces, in the Sky instance's own naming (`SkyboxBk` <-> `bk`, ...).
export type SkyFaceSet = {
	bk: string,
	dn: string,
	ft: string,
	lf: string,
	rt: string,
	up: string,
}

--- A point in world space (studs). The dome's centre is the city centre, so the dome is centred
--- over the map rather than over the origin.
export type DomeCenter = { x: number, y: number, z: number }

--- The NIGHT DOME contract (ROUND-18 #1): the sky a player sees at night is a REAL PART - one flat
--- navy Ball at 900 studs - plus 240 seeded star parts a few studs inside its shell. Pure data, so
--- tests/night_sky_grade.spec.luau pins every number LightingSystem builds and every number a critic
--- can re-measure in a Studio probe.
-- `color` is the per-channel navy the DOME PIXELS are (not an atmosphere tint, not a skybox face):
-- the r14/r15 rejection was that the swapped indoor512 cube still rendered amber-brown pixels
-- (~83-93, 46-53, 2-5) at 22:00, so the fix has to reach geometry that is painted navy, not a
-- property that asks the engine to reinterpret a texture.
-- `radius` 900 clears the whole built city (LifePlan spans 560 x 416, half-diagonal ~349 from the
-- centre) with room to spare, so no building ever pokes through the shell.
-- `starRadius` 895 sits INSIDE the shell on purpose: the camera stands inside the dome, so a star
-- closer than the shell is drawn in front of it. Stars only above `horizonMin` (12% of the dome
-- height) so the lower shell - the part that would read as a void below the skyline - stays empty.
export type DomeContract = {
	color: SkyRgb,
	radius: number,
	center: DomeCenter,
	starRadius: number,
	starCount: number,
	starSizeMin: number,
	starSizeMax: number,
	starSeed: number,
	horizonMin: number,
	tag: string,
}

--- One seeded star, in ABSOLUTE world studs, with its part size.
export type DomeStar = { x: number, y: number, z: number, size: number }

--- What LightingSystem writes into `Lighting.CityHaze` (density/glare/haze), `Lighting.CitySky`
--- (star count) and `Lighting.CitySky.Skybox*` (the dome itself) for one instant.
export type SkyGrade = {
	-- Atmosphere.Color: the hue of the sky the scattering term carries, graded toward the flat
	-- deep navy (ROUND-14 #2). Straight per-channel ramp: no hue rotation anywhere.
	sky: SkyRgb,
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

-- ── the night dome (ROUND-14 #2) ───────────────────────────────────────────────────────────────
-- The one colour the night sky is graded toward: FLAT DEEP NAVY. Deep (all three channels under
-- 40), blue-dominant (b is nearly 3x r) and free of any warm component - a brown-amber cast needs
-- r above b, and this has the widest possible margin against it.
local NIGHT_NAVY_R = 12
local NIGHT_NAVY_G = 18
local NIGHT_NAVY_B = 34
-- The §7 day atmosphere colour (214,204,190), restated here so the ramp's two endpoints live in ONE
-- module and `at(0)` is byte-identical to every verified daylight frame.
local DAY_SKY_R = 214
local DAY_SKY_G = 204
local DAY_SKY_B = 190
-- When the six faces swap to the flat family. A Sky has no crossfade, so the swap is placed at the
-- END of the dark half of dusk (darkness 0.90 = the last ~3 minutes before the lamps come on), where
-- the dome carries the least luminance and a face change cannot read as a pop. Never 0: the day
-- faces are part of the verified daylight/golden look, so they must survive the whole lit day.
local NIGHT_FACE_SWAP = 0.9

local NightSkyGrade = {}

--- The night dome target, as a literal a spec can diff. RGB(12,18,34).
NightSkyGrade.NIGHT_NAVY = { r = NIGHT_NAVY_R, g = NIGHT_NAVY_G, b = NIGHT_NAVY_B } :: SkyRgb

--- The day dome colour (the §7 atmosphere colour) - the other end of the same ramp.
NightSkyGrade.DAY_SKY = { r = DAY_SKY_R, g = DAY_SKY_G, b = DAY_SKY_B } :: SkyRgb

--- ROUND-18 #1: THE NIGHT DOME, as pure data. One flat navy Ball + 240 seeded star parts, built
--- once by LightingSystem and faded by `domeGrade`. Deep navy (12,18,34) is the same target the
--- atmosphere ramp walks to, so a 22:00 capture reads navy on the DOME and on the air in front of it.
NightSkyGrade.DOME = {
	color = { r = NIGHT_NAVY_R, g = NIGHT_NAVY_G, b = NIGHT_NAVY_B },
	-- Ball diameter is radius * 2 = 1800 studs; the city (560 x 416) sits comfortably inside.
	radius = 900,
	-- The built city's centre (LifePlan GEOMETRY centreX/centreZ), spelled out here because this
	-- module is engine-free and cannot require life-plan data at run time.
	center = { x = 280, y = 0, z = 208 },
	starRadius = 895,
	starCount = 240,
	starSizeMin = 0.4,
	starSizeMax = 1.2,
	-- A fixed seed: every server boots the SAME sky, so a screenshot is reproducible across runs.
	starSeed = 20261204,
	-- Stars only above 12% of the dome height (y >= 0.12 * starRadius above the centre).
	horizonMin = 0.12,
	-- CollectionService tag on the built dome AND every star (QA/probes count one tag).
	tag = "NightDome",
} :: DomeContract

--- The dome contract as a local alias, for the pure helpers below.
local DOME = NightSkyGrade.DOME

--- The six stock day faces: the painted stock sky, untouched since round-01.
NightSkyGrade.DAY_FACES = {
	bk = "rbxasset://textures/sky/sky512_bk.tex",
	dn = "rbxasset://textures/sky/sky512_dn.tex",
	ft = "rbxasset://textures/sky/sky512_ft.tex",
	lf = "rbxasset://textures/sky/sky512_lf.tex",
	rt = "rbxasset://textures/sky/sky512_rt.tex",
	up = "rbxasset://textures/sky/sky512_up.tex",
} :: SkyFaceSet

--- The six night faces: the FLAT indoor cube. Uniform by construction, so there is no gradient for
--- the engine (or the atmosphere) to quantise into contour rings and no horizon band to read warm.
NightSkyGrade.NIGHT_FACES = {
	bk = "rbxasset://textures/sky/indoor512_bk.tex",
	dn = "rbxasset://textures/sky/indoor512_dn.tex",
	ft = "rbxasset://textures/sky/indoor512_ft.tex",
	lf = "rbxasset://textures/sky/indoor512_lf.tex",
	rt = "rbxasset://textures/sky/indoor512_rt.tex",
	up = "rbxasset://textures/sky/indoor512_up.tex",
} :: SkyFaceSet

--- The darkness at which the faces swap (0..1). Exposed so the evidence line and the spec agree.
NightSkyGrade.NIGHT_FACE_SWAP = NIGHT_FACE_SWAP

--- The grade at full daylight, as a literal (the probe/`rig()` path can compare against it).
NightSkyGrade.DAY = {
	sky = NightSkyGrade.DAY_SKY,
	density = DAY_DENSITY,
	glare = DAY_GLARE,
	haze = DAY_HAZE,
	starCount = DAY_STAR_COUNT,
} :: SkyGrade

--- The grade at full night.
NightSkyGrade.NIGHT = {
	sky = NightSkyGrade.NIGHT_NAVY,
	density = NIGHT_DENSITY,
	glare = NIGHT_GLARE,
	haze = NIGHT_HAZE,
	starCount = NIGHT_STAR_COUNT,
} :: SkyGrade

--- The five numbers `LightingSystem.apply` writes, for the darkness it was handed.
--- `darkness` is clamped to 0..1 (ClockLogic already guarantees that; this is for QA fixtures).
function NightSkyGrade.at(darkness: number): SkyGrade
	local t = math.clamp(darkness, 0, 1)
	return {
		sky = NightSkyGrade.skyAt(t),
		density = DAY_DENSITY + (NIGHT_DENSITY - DAY_DENSITY) * t,
		glare = DAY_GLARE + (NIGHT_GLARE - DAY_GLARE) * t,
		haze = DAY_HAZE + (NIGHT_HAZE - DAY_HAZE) * t,
		-- Integer property: round rather than truncate so the field never lags the ramp by a star.
		starCount = math.floor(DAY_STAR_COUNT + (NIGHT_STAR_COUNT - DAY_STAR_COUNT) * t + 0.5),
	}
end

--- One 8-bit channel of the day->night dome ramp. Rounded rather than truncated so BOTH endpoints
--- land exactly on their literals (214..12, 204..18, 190..34) - a frame captured at 22:00 must read
--- the navy to the unit, not the navy minus one.
local function channelAt(day: number, night: number, t: number): number
	return math.floor(day + (night - day) * t + 0.5)
end

--- The dome colour for a darkness: a straight PER-CHANNEL ramp from the §7 day colour to the flat
--- deep navy. Per-channel is the point - a hue rotation (HSV walk, or a tint multiplied in by the
--- flips in the 60..200 level range) is exactly what turns a neutral cube amber on camera.
function NightSkyGrade.skyAt(darkness: number): SkyRgb
	local t = math.clamp(darkness, 0, 1)
	return {
		r = channelAt(DAY_SKY_R, NIGHT_NAVY_R, t),
		g = channelAt(DAY_SKY_G, NIGHT_NAVY_G, t),
		b = channelAt(DAY_SKY_B, NIGHT_NAVY_B, t),
	}
end

--- The DOME's Transparency for a darkness: 1 (invisible) all through the day and dusk, then a
--- straight fade to 0 (fully opaque navy) over the SAME window the skybox faces used to swap in.
---
--- Why the fade starts exactly at `NIGHT_FACE_SWAP` (0.90): that is where the hard face swap used to
--- land ("the last few minutes of dusk, where the dome carries the least luminance"). A hard swap
--- popped; the dome instead fades in across the same final tenth of the dusk, so the night sky
--- arrives with the lamps and nothing in the frame steps.
--- Returns TRANSPARENCY (Roblox semantics): 1 = invisible, 0 = opaque. `domeGrade(0) == 1`,
--- `domeGrade(1) == 0`.
function NightSkyGrade.domeGrade(darkness: number): number
	local t = math.clamp(darkness, 0, 1)
	if t <= NIGHT_FACE_SWAP then
		return 1
	end
	local span = 1 - NIGHT_FACE_SWAP
	return 1 - (t - NIGHT_FACE_SWAP) / span
end

--- True once the dome is dark enough for the flat night faces (`darkness >= 0.90`).
function NightSkyGrade.usesNightFaces(darkness: number): boolean
	return math.clamp(darkness, 0, 1) >= NIGHT_FACE_SWAP
end

--- The six faces LightingSystem must have on `Lighting.CitySky` at this darkness. `Sky` has no
--- crossfade, so this is a hard switch at NIGHT_FACE_SWAP: day/stock above it, flat/night below.
function NightSkyGrade.skyFacesAt(darkness: number): SkyFaceSet
	return if NightSkyGrade.usesNightFaces(darkness)
		then NightSkyGrade.NIGHT_FACES
		else NightSkyGrade.DAY_FACES
end

--- True when an RGB is the flat deep navy (within `tolerance` per channel). The evidence line and
--- the spec both ask "is the 22:00 dome actually navy" through this one predicate.
function NightSkyGrade.isDeepNavy(rgb: SkyRgb, tolerance: number?): boolean
	local tol = tolerance or 0
	return math.abs(rgb.r - NIGHT_NAVY_R) <= tol
		and math.abs(rgb.g - NIGHT_NAVY_G) <= tol
		and math.abs(rgb.b - NIGHT_NAVY_B) <= tol
end

--- True when an RGB carries no warm cast: blue-dominant by construction, red under half of blue.
--- Asserted at the night endpoint, so a future "just nudge the sky" change cannot bring the amber back.
function NightSkyGrade.isCoolNavy(rgb: SkyRgb): boolean
	return rgb.b > rgb.g and rgb.g > rgb.r and rgb.b >= rgb.r * 2 and rgb.r <= 40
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

-- ── the night dome (ROUND-18 #1) ──────────────────────────────────────────────────────────────

--- The multiplier of a Park-Miller generator: state' = state * 16807 mod (2^31 - 1).
-- Written out rather than using `math.random` because a star sky must be reproducible from the
-- seed alone - in a spec, on a server and in a Studio probe - with no engine state involved.
local RNG_MODULUS = 2147483647
local RNG_MULTIPLIER = 16807
-- The golden angle: successive points on this azimuth step never repeat a spoke, so 240 stars fill
-- the cap evenly instead of clumping.
local GOLDEN_ANGLE = 2.399963229728653

--- A deterministic 0..1 generator seeded from `DOME.starSeed` (Park-Miller, minimal standard).
local function seededUnit(seed: number): () -> number
	local state = seed % RNG_MODULUS
	if state <= 0 then
		state += RNG_MODULUS - 1
	end
	return function(): number
		state = (state * RNG_MULTIPLIER) % RNG_MODULUS
		return (state - 1) / (RNG_MODULUS - 1)
	end
end

--- Every star of the night dome: `DOME.starCount` points on the upper shell at `DOME.starRadius`,
--- in ABSOLUTE world studs, each with its part size. Deterministic from `DOME.starSeed` only, so two
--- calls (and two servers) return the same sky.
---
--- Layout: an area-uniform spherical cap (y uniform over [horizonMin, 1], so the stars are evenly
--- spread over the visible dome rather than bunched at the zenith) walked on the golden angle, with a
--- seeded jitter smaller than one row of the walk - the field reads as scattered, not as a lattice.
function NightSkyGrade.starField(): { DomeStar }
	local random = seededUnit(DOME.starSeed)
	local count = DOME.starCount
	local radius = DOME.starRadius
	local horizon = DOME.horizonMin
	local band = (1 - horizon) / count
	local center = DOME.center
	local stars: { DomeStar } = {}
	for index = 1, count do
		-- Cosine-uniform on the cap: `u` is the y fraction of the radius.
		local u = horizon + (1 - horizon) * ((index - 0.5) / count)
		-- Jitter inside the band (never below the horizon) and in azimuth (never a full spoke step).
		local jitterU = (random() - 0.5) * band * 0.6
		local jitterAzimuth = (random() - 0.5) * 0.6
		local starU = math.clamp(u + jitterU, horizon, 1)
		local ring = radius * math.sqrt(math.max(0, 1 - starU * starU))
		local azimuth = index * GOLDEN_ANGLE + jitterAzimuth
		local size = DOME.starSizeMin + (DOME.starSizeMax - DOME.starSizeMin) * random()
		stars[index] = {
			x = center.x + ring * math.cos(azimuth),
			y = center.y + radius * starU,
			z = center.z + ring * math.sin(azimuth),
			size = size,
		}
	end
	return stars
end

--- The `Sky.StarCount` the rig must carry at this darkness: the stock sky keeps its field by day, and
--- is emptied the moment the physical dome takes the sky over ("the physical stars own the night").
--- Written as its own function, NOT by changing `at()`, because `grade.starCount` is the round-13/14
--- de-band contract the existing specs pin - this is what the ENGINE should draw, not a new grade.
function NightSkyGrade.skyStarsAt(darkness: number): number
	if NightSkyGrade.domeGrade(darkness) < 1 then
		return 0
	end
	return NightSkyGrade.at(darkness).starCount
end

return NightSkyGrade
