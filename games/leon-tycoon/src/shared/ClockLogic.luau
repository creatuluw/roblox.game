--!strict
-- src/shared/ClockLogic.luau
-- Pure game-clock math for LeonTycoon: one game day is 24 real hours, the city settles its books
-- once per game day, and businesses trade in fixed UTC windows (day / night / all).
--
-- Every function takes `unixSeconds` as an argument and NEVER reads the clock itself: the caller
-- supplies `os.time()` in production and a fixture in tests. That is what makes the daily
-- settlement, the offline catch-up replay and the trading windows deterministic and testable.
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

ClockLogic.SETTLEMENT_HOUR = SETTLEMENT_HOUR
ClockLogic.DAY_SECONDS = DAY_SECONDS
ClockLogic.ANCHOR = ANCHOR
ClockLogic.DAY_WINDOW = DAY_WINDOW
ClockLogic.NIGHT_WINDOW = NIGHT_WINDOW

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

--- Countdown text in "Hh Mm" form ("2h 39m"); negative input clamps to "0h 0m".
function ClockLogic.formatCountdown(seconds: number): string
	local total = math.max(0, math.floor(seconds))
	local hours = math.floor(total / 3600)
	local minutes = math.floor((total % 3600) / 60)
	return `{hours}h {minutes}m`
end

return ClockLogic
