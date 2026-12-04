--!strict
-- src/shared/ClockLogic.luau
-- Pure game-clock math for LeonTycoon: one game day is 24 real hours, the city settles its books
-- once per game day, and businesses trade in fixed UTC windows (day / night / all).
--
-- Every function takes `unixSeconds` as an argument and NEVER reads the clock itself: the caller
-- supplies `os.time()` in production and a fixture in tests. That is what makes the daily
-- settlement, the offline catch-up replay, the trading windows and the LTY-25 day/night cycle
-- deterministic and testable.
--
-- Settlement grid: ANCHOR is one settlement instant, so every `ANCHOR + k * 86400` (integer k,
-- negative included) is a settlement instant too. The grid is anchored on a fixed epoch second
-- rather than on 06:00 UTC so day boundaries are stable for every player regardless of when the
-- universe first ran; `SETTLEMENT_HOUR` records the design intent for the UI.

local ClockLogic = {}

-- Intended settlement hour (UTC) shown to players; the authoritative grid is ANCHOR-based.
local SETTLEMENT_HOUR = 6
-- Seconds in one game day (24 real hours).
local DAY_SECONDS = 86400
-- A settlement instant; the whole settlement grid is derived from it.
local ANCHOR = 1796191200
-- Trading windows in UTC hours, half-open: [start, finish).
-- 24:00 never occurs as an hour, so a night business closing at 24 is closing at midnight.
local DAY_WINDOW: { number } = { 9, 17 }
local NIGHT_WINDOW: { number } = { 18, 24 }

-- Sun anchors in UTC hours (LTY-25). The settlement clock and the sun deliberately share one
-- clock: the city opens at 09:00, lights up at 18:00, and the sun stands highest at 12:00
-- (that is why `sunClockTimeAt` is the identity mapping).
local SUNRISE_HOUR = 6
local NOON_HOUR = 12
local SUNSET_HOUR = 18
-- Where the low sun paints the streets gold: 08:00 on the way up and 17:00 on the way down.
local MORNING_GOLDEN_HOUR = 8
local MORNING_GOLDEN_SPAN = 2 -- warmth runs 06:00 -> 10:00
local EVENING_GOLDEN_HOUR = 17
local EVENING_GOLDEN_SPAN = 1.5 -- warmth runs 15:30 -> 18:30
-- ROUND-13 DUSK COMPRESSION. The user decision stands: NO golden-hour warmth grade, so the sky
-- has only the DARKNESS curve to lose the day with. Until round-12 that curve walked 0 -> 1 across
-- 16:00-18:00, which measured 0.84 at 17:30 and 0.93 at 17:40 — every evening capture read as night
-- and the golden pose was unusable. Dusk now starts with the golden bucket instead of two hours
-- early: darkness is EXACTLY 0 for the whole trading day (so 16:45 renders the plain day palette,
-- not a dimmed copy of it), 0.5 at DUSK_HALF_HOUR, then 1 at SUNSET_HOUR. Two smoothsteps joined at
-- the half-way anchor keep it continuous, C1 at both joins and monotone; the steepest stretch moves
-- ~0.00042 of darkness per second, i.e. 0.0001 per 0.25 s LightingSystem tick (the no-pop bound is
-- 0.01).
local DUSK_START_HOUR = 17
-- The dark half of dusk is compressed into the last half hour before the lamps: <= 0.5 until here,
-- 1 by SUNSET_HOUR, and the 18:00-06:00 full-dark window is untouched (18:00 is still exactly 1).
local DUSK_HALF_HOUR = 17.5
local DUSK_HALF_DARKNESS = 0.5

ClockLogic.SETTLEMENT_HOUR = SETTLEMENT_HOUR
ClockLogic.DAY_SECONDS = DAY_SECONDS
ClockLogic.ANCHOR = ANCHOR
ClockLogic.DAY_WINDOW = DAY_WINDOW
ClockLogic.NIGHT_WINDOW = NIGHT_WINDOW
ClockLogic.SUNRISE_HOUR = SUNRISE_HOUR
ClockLogic.NOON_HOUR = NOON_HOUR
ClockLogic.SUNSET_HOUR = SUNSET_HOUR

--- Index of the game day `unixSeconds` falls in, counted from ANCHOR.
--- Negative before ANCHOR (floor division, so it stays consistent either side of the anchor).
function ClockLogic.dayIndexAt(unixSeconds: number): number
	return math.floor((unixSeconds - ANCHOR) / DAY_SECONDS)
end

--- Hour of the UTC day as a float in [0, 24): 9.5 is 09:30 UTC.
-- Derived arithmetically: `unixSeconds % 86400` is the seconds since UTC midnight (Luau's `%`
-- floors, so pre-1970 / negative stamps wrap to the correct positive offset), / 3600 gives hours.
function ClockLogic.utcHourAt(unixSeconds: number): number
	local secondsOfDay = unixSeconds % DAY_SECONDS
	return secondsOfDay / 3600
end

--- Trading phase at that instant: "day" (09:00-17:00), "night" (18:00-24:00) or "closed".
-- Closed covers 00:00-09:00 and the 17:00-18:00 handover, plus the 06:00 settlement instant.
function ClockLogic.phaseAt(unixSeconds: number): string
	local hour = ClockLogic.utcHourAt(unixSeconds)
	if hour >= DAY_WINDOW[1] and hour < DAY_WINDOW[2] then
		return "day"
	elseif hour >= NIGHT_WINDOW[1] and hour < NIGHT_WINDOW[2] then
		return "night"
	end
	return "closed"
end

--- Whether a business with this trading window ("day" / "night" / "all") is open right now.
-- An unknown window is a content bug, so it errors instead of silently trading or not trading.
function ClockLogic.isOpenForWindow(unixSeconds: number, window: string): boolean
	if window == "all" then
		return true
	elseif window == "day" or window == "night" then
		return ClockLogic.phaseAt(unixSeconds) == window
	end
	error(`ClockLogic.isOpenForWindow: unknown window "{window}"`)
end

--- The smallest settlement instant strictly greater than `unixSeconds`.
function ClockLogic.nextSettlementAt(unixSeconds: number): number
	local index = ClockLogic.dayIndexAt(unixSeconds) + 1
	return ANCHOR + index * DAY_SECONDS
end

--- Seconds from `unixSeconds` until the next settlement (in (0, 86400]).
function ClockLogic.secondsUntilNextSettlement(unixSeconds: number): number
	return ClockLogic.nextSettlementAt(unixSeconds) - unixSeconds
end

--- The largest settlement instant at or before `unixSeconds`.
function ClockLogic.lastSettlementAt(unixSeconds: number): number
	local index = ClockLogic.dayIndexAt(unixSeconds)
	return ANCHOR + index * DAY_SECONDS
end

--- How many settlement instants lie in the half-open range (fromExclusive, toInclusive].
-- Offline catch-up replays exactly this many settlements; backwards or empty ranges give 0.
function ClockLogic.settlementsBetween(fromExclusive: number, toInclusive: number): number
	if toInclusive <= fromExclusive then
		return 0
	end
	-- Settlement k sits at ANCHOR + k*86400, so the survivors are those with
	-- floor(from) + 1 <= k <= floor(to): a plain difference of the two day indices.
	local span = ClockLogic.dayIndexAt(toInclusive) - ClockLogic.dayIndexAt(fromExclusive)
	return math.max(0, span)
end

-- ---------------------------------------------------------------------------------------------
-- Sun / light mapping (LTY-25). LightingSystem turns these numbers into Roblox Lighting
-- properties; keeping the math here is what makes the day/night cycle headless-testable.
-- ---------------------------------------------------------------------------------------------

--- Classic smoothstep: 0 at (or below) `edge0`, 1 at (or above) `edge1`, S-curved in between.
local function smoothstep(edge0: number, edge1: number, x: number): number
	if x <= edge0 then
		return 0
	end
	if x >= edge1 then
		return 1
	end
	local t = (x - edge0) / (edge1 - edge0)
	return t * t * (3 - 2 * t)
end

--- 0 at both edges of the window, 1 exactly at `peak`, S-curved either side.
local function goldenHump(hour: number, peak: number, span: number): number
	local from = peak - span
	local to = peak + span
	if hour <= from or hour >= to then
		return 0
	end
	if hour <= peak then
		return smoothstep(from, peak, hour)
	end
	return 1 - smoothstep(peak, to, hour)
end

--- The Roblox `Lighting.ClockTime` that belongs to a settlement instant, in [0, 24).
-- Identity with the UTC hour: ClockTime 12 is solar noon at 12:00 UTC, 6.0 sunrise, 18.0 sunset,
-- so the money clock (opens 09:00, lights up 18:00) and the sun always agree. Continuous, so a
-- client that reads it every frame never sees the sky pop.
function ClockLogic.sunClockTimeAt(unixSeconds: number): number
	return ClockLogic.utcHourAt(unixSeconds)
end

--- Coarse sky bucket at that instant, for HUD icons and signage decisions:
-- "night" (18:00-06:00, city lit), "dawn" (06:00-09:00), "day" (09:00-17:00) and "golden"
-- (17:00-18:00, the trading handover and the warmest light of the day).
-- This is a SKY bucket, not a trading phase: `phaseAt` still reports "closed" for 17:00-18:00.
function ClockLogic.lightBucketAt(unixSeconds: number): string
	local hour = ClockLogic.utcHourAt(unixSeconds)
	if hour >= SUNSET_HOUR or hour < SUNRISE_HOUR then
		return "night"
	elseif hour < DAY_WINDOW[1] then
		return "dawn"
	elseif hour < DAY_WINDOW[2] then
		return "day"
	end
	return "golden"
end

--- How dark the sky is, 0 (full day) .. 1 (full night), continuous everywhere.
-- Night is the WHOLE dark window 18:00-06:00, so lamps and window glow do not switch off at
-- midnight just because the books say every business is closed.
-- Dawn fades 1 -> 0 over 06:00-09:00.
-- Dusk (round-13) is COMPRESSED into the golden hour: 0 through 17:00 (the trading day keeps the
-- full day palette — noon and 16:45 are the same light), 0 -> 0.5 over 17:00-17:30, 0.5 -> 1 over
-- 17:30-18:00, then 1 exactly for the whole 18:00-06:00 window. The anchors a critic measures:
-- darkness(12:00) = 0, darkness(16:45) = 0, darkness(17:30) = 0.5, darkness(17:40) ~ 0.63,
-- darkness(18:00) = darkness(18:30) = darkness(22:00) = 1.
function ClockLogic.darknessAt(unixSeconds: number): number
	local hour = ClockLogic.utcHourAt(unixSeconds)
	if hour < SUNRISE_HOUR or hour >= SUNSET_HOUR then
		return 1
	elseif hour < DAY_WINDOW[1] then
		return 1 - smoothstep(SUNRISE_HOUR, DAY_WINDOW[1], hour)
	elseif hour < DUSK_START_HOUR then
		return 0
	elseif hour < DUSK_HALF_HOUR then
		-- The bright half of dusk: the sun is still up, the sky only starts to let go.
		return DUSK_HALF_DARKNESS * smoothstep(DUSK_START_HOUR, DUSK_HALF_HOUR, hour)
	end
	-- The dark half: 0.5 -> 1 over the last half hour before the lamps come on.
	return DUSK_HALF_DARKNESS
		+ (1 - DUSK_HALF_DARKNESS) * smoothstep(DUSK_HALF_HOUR, SUNSET_HOUR, hour)
end

--- How "golden" the light is, 0 (neutral) .. 1 (peak amber), continuous everywhere.
-- Peaks at 08:00 and 17:00 and decays to 0 by 10:00 / 18:30: this is the warm tint LightingSystem
-- blends into Ambient / OutdoorAmbient / FogColor. Round-13 note: the tint STRENGTH is still 0 by
-- user decision, so this number only reaches the HUD / Lighting attribute today — the golden pose
-- reads as the plain day palette under a late-afternoon sun, never as a graded or dimmed frame.
function ClockLogic.warmthAt(unixSeconds: number): number
	local hour = ClockLogic.utcHourAt(unixSeconds)
	local morning = goldenHump(hour, MORNING_GOLDEN_HOUR, MORNING_GOLDEN_SPAN)
	local evening = goldenHump(hour, EVENING_GOLDEN_HOUR, EVENING_GOLDEN_SPAN)
	return math.max(morning, evening)
end

-- The instants the round-13 dusk contract is judged at (label, UTC hour). Kept here so the console
-- evidence line and the specs read the SAME list instead of three retyped copies.
local DUSK_EVIDENCE: { { label: string, hour: number } } = {
	{ label = "16:45", hour = 16.75 },
	{ label = "17:00", hour = 17 },
	{ label = "17:30", hour = 17.5 },
	{ label = "17:40", hour = 17 + 40 / 60 },
	{ label = "18:00", hour = 18 },
	{ label = "22:00", hour = 22 },
}

--- `darknessAt` sampled at the round-13 dusk anchors, as `(label, darkness)` pairs in clock order.
-- Pure: LightingSystem prints it once at boot so a playtest log states the curve the build actually
-- runs (`[LightingSystem] dusk curve ... 17:30=0.50 18:00=1.00`), and the spec asserts the numbers.
function ClockLogic.duskEvidence(): { { label: string, darkness: number } }
	local rows: { { label: string, darkness: number } } = table.create(#DUSK_EVIDENCE)
	for _, sample in DUSK_EVIDENCE do
		-- Seconds since UTC midnight: `darknessAt` only reads the hour of the day, so the settlement
		-- anchor is irrelevant here.
		local stamp = math.floor(sample.hour * 3600)
		rows[#rows + 1] = { label = sample.label, darkness = ClockLogic.darknessAt(stamp) }
	end
	return rows
end

--- The one-line console form of `duskEvidence()`.
function ClockLogic.duskEvidenceLine(): string
	local parts = table.create(#DUSK_EVIDENCE)
	for _, row in ClockLogic.duskEvidence() do
		parts[#parts + 1] = `{row.label}={string.format("%.2f", row.darkness)}`
	end
	return `dusk curve (0 through 17:00, <=0.5 until 17:30, full dark by 18:00): `
		.. table.concat(parts, " ")
end

--- Countdown text in "Hh Mm" form ("2h 39m"); negative input clamps to "0h 0m".
function ClockLogic.formatCountdown(seconds: number): string
	local total = math.max(0, math.floor(seconds))
	local hours = math.floor(total / 3600)
	local minutes = math.floor((total % 3600) / 60)
	return `{hours}h {minutes}m`
end

return ClockLogic
