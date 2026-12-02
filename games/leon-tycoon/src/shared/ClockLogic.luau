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
-- The sky starts losing the sun here; by SUNSET_HOUR it is fully dark.
local DUSK_START_HOUR = 16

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
-- Dawn fades 1 -> 0 over 06:00-09:00, dusk rises 0 -> 1 over 16:00-18:00.
function ClockLogic.darknessAt(unixSeconds: number): number
	local hour = ClockLogic.utcHourAt(unixSeconds)
	if hour < SUNRISE_HOUR or hour >= SUNSET_HOUR then
		return 1
	elseif hour < DAY_WINDOW[1] then
		return 1 - smoothstep(SUNRISE_HOUR, DAY_WINDOW[1], hour)
	elseif hour < DUSK_START_HOUR then
		return 0
	end
	return smoothstep(DUSK_START_HOUR, SUNSET_HOUR, hour)
end

--- How "golden" the light is, 0 (neutral) .. 1 (peak amber), continuous everywhere.
-- Peaks at 08:00 and 17:00 and decays to 0 by 10:00 / 18:30: this is the warm tint LightingSystem
-- blends into Ambient / OutdoorAmbient / FogColor.
function ClockLogic.warmthAt(unixSeconds: number): number
	local hour = ClockLogic.utcHourAt(unixSeconds)
	local morning = goldenHump(hour, MORNING_GOLDEN_HOUR, MORNING_GOLDEN_SPAN)
	local evening = goldenHump(hour, EVENING_GOLDEN_HOUR, EVENING_GOLDEN_SPAN)
	return math.max(morning, evening)
end

--- Countdown text in "Hh Mm" form ("2h 39m"); negative input clamps to "0h 0m".
function ClockLogic.formatCountdown(seconds: number): string
	local total = math.max(0, math.floor(seconds))
	local hours = math.floor(total / 3600)
	local minutes = math.floor((total % 3600) / 60)
	return `{hours}h {minutes}m`
end

return ClockLogic
