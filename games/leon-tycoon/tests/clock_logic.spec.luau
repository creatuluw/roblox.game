--!strict
-- tests/clock_logic.spec.luau
-- Contract for src/shared/ClockLogic.luau: the settlement grid, the UTC trading windows and the
-- countdown text. Every fixture is an absolute epoch second built from ANCHOR, and os.date("!...")
-- is used only to CONSTRUCT/confirm fixtures - never to assert on "now", so the spec is stable
-- wherever and whenever it runs. Headless: `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local ClockLogic = m["game/ClockLogic"]

	local DAY = ClockLogic.DAY_SECONDS
	local ANCHOR = ClockLogic.ANCHOR

	--- UTC midnight of the ANCHOR's own UTC day: a stamp whose time-of-day is exactly 00:00.
	local function utcMidnight(): number
		return math.floor(ANCHOR / DAY) * DAY
	end

	--- The instant at hh:mm UTC on the ANCHOR's UTC day, confirmed against os.date so the fixture
	--- never depends on a hand-computed offset or the machine's timezone.
	local function atUtc(hour: number, minute: number): number
		local stamp = utcMidnight() + hour * 3600 + minute * 60
		local gotHour = tonumber(os.date("!%H", stamp))
		local gotMinute = tonumber(os.date("!%M", stamp))
		assert(
			gotHour == hour and gotMinute == minute,
			`fixture {stamp} is {gotHour}:{gotMinute} UTC, expected {hour}:{minute}`
		)
		return stamp
	end

	t:test("config constants are the documented values", function()
		assert(ClockLogic.SETTLEMENT_HOUR == 6, `SETTLEMENT_HOUR {ClockLogic.SETTLEMENT_HOUR}`)
		assert(ClockLogic.DAY_SECONDS == 86400, `DAY_SECONDS {ClockLogic.DAY_SECONDS}`)
		assert(ClockLogic.ANCHOR == 1796191200, `ANCHOR {ClockLogic.ANCHOR}`)
		local dayWindow = ClockLogic.DAY_WINDOW
		assert(dayWindow[1] == 9 and dayWindow[2] == 17, "DAY_WINDOW must be [9, 17)")
		local nightWindow = ClockLogic.NIGHT_WINDOW
		assert(nightWindow[1] == 18 and nightWindow[2] == 24, "NIGHT_WINDOW must be [18, 24)")
	end)

	t:test("nextSettlementAt is strictly greater than its input", function()
		assert(
			ClockLogic.nextSettlementAt(ANCHOR) == ANCHOR + DAY,
			`at ANCHOR got {ClockLogic.nextSettlementAt(ANCHOR)}`
		)
		assert(
			ClockLogic.nextSettlementAt(ANCHOR - 1) == ANCHOR,
			`1s before ANCHOR got {ClockLogic.nextSettlementAt(ANCHOR - 1)}`
		)
		assert(
			ClockLogic.nextSettlementAt(ANCHOR + 1) == ANCHOR + DAY,
			`1s after ANCHOR got {ClockLogic.nextSettlementAt(ANCHOR + 1)}`
		)
	end)

	t:test("lastSettlementAt is at or before its input", function()
		assert(
			ClockLogic.lastSettlementAt(ANCHOR + DAY - 1) == ANCHOR,
			`end of day 0 got {ClockLogic.lastSettlementAt(ANCHOR + DAY - 1)}`
		)
		assert(
			ClockLogic.lastSettlementAt(ANCHOR) == ANCHOR,
			`at ANCHOR got {ClockLogic.lastSettlementAt(ANCHOR)}`
		)
		assert(
			ClockLogic.lastSettlementAt(ANCHOR + DAY) == ANCHOR + DAY,
			`at day 1 got {ClockLogic.lastSettlementAt(ANCHOR + DAY)}`
		)
	end)

	t:test("dayIndexAt counts days from the anchor, both directions", function()
		assert(ClockLogic.dayIndexAt(ANCHOR) == 0, `at ANCHOR got {ClockLogic.dayIndexAt(ANCHOR)}`)
		assert(
			ClockLogic.dayIndexAt(ANCHOR + DAY) == 1,
			`at ANCHOR+1d got {ClockLogic.dayIndexAt(ANCHOR + DAY)}`
		)
		assert(
			ClockLogic.dayIndexAt(ANCHOR - 1) == -1,
			`1s before ANCHOR got {ClockLogic.dayIndexAt(ANCHOR - 1)}`
		)
		assert(
			ClockLogic.dayIndexAt(ANCHOR + DAY - 1) == 0,
			`last second of day 0 got {ClockLogic.dayIndexAt(ANCHOR + DAY - 1)}`
		)
	end)

	t:test("utcHourAt is a float hour of the UTC day, agreeing with os.date", function()
		local stamp = ANCHOR + 1234
		-- s for the whole hour: os.date truncates each field, so rebuild h, m AND s.
		local s = tonumber(os.date("!%S", stamp))
		local expected = tonumber(os.date("!%H", stamp))
			+ tonumber(os.date("!%M", stamp)) / 60
			+ s / 3600
		local got = ClockLogic.utcHourAt(stamp)
		assert(math.abs(got - expected) < 0.0001, `utcHourAt {got}, os.date says {expected}`)
		-- exact hour fixtures have zero seconds, so utcHourAt is the whole number there.
		assert(ClockLogic.utcHourAt(atUtc(10, 30)) == 10.5, "10:30 UTC must be hour 10.5")
		local hour = ClockLogic.utcHourAt(atUtc(23, 59))
		assert(hour >= 0 and hour < 24, `hour {hour} out of [0, 24)`)
	end)

	t:test("phaseAt follows the day / night / closed windows", function()
		local cases = {
			{ hour = 8, minute = 59, expected = "closed" },
			{ hour = 9, minute = 0, expected = "day" },
			{ hour = 16, minute = 59, expected = "day" },
			{ hour = 17, minute = 0, expected = "closed" },
			{ hour = 17, minute = 59, expected = "closed" },
			{ hour = 18, minute = 0, expected = "night" },
			{ hour = 23, minute = 59, expected = "night" },
			{ hour = 0, minute = 0, expected = "closed" },
			{ hour = 6, minute = 0, expected = "closed" },
		}
		for _, case in cases do
			local stamp = atUtc(case.hour, case.minute)
			local got = ClockLogic.phaseAt(stamp)
			assert(got == case.expected, `phase at {case.hour}:{case.minute} was {got}`)
		end
	end)

	t:test("isOpenForWindow: Bakery trades days, Diner nights, Hotel always", function()
		local tenAm = atUtc(10, 0)
		local eightPm = atUtc(20, 0)
		local threeAm = atUtc(3, 0)

		assert(ClockLogic.isOpenForWindow(tenAm, "day"), "day business must be open at 10:00")
		assert(not ClockLogic.isOpenForWindow(eightPm, "day"), "day business closed at 20:00")

		assert(ClockLogic.isOpenForWindow(eightPm, "night"), "night business open at 20:00")
		assert(not ClockLogic.isOpenForWindow(tenAm, "night"), "night business closed at 10:00")

		assert(ClockLogic.isOpenForWindow(threeAm, "all"), "all-window business open at 03:00")
	end)

	t:test("secondsUntilNextSettlement counts down inside the day", function()
		assert(
			ClockLogic.secondsUntilNextSettlement(ANCHOR) == DAY,
			`at ANCHOR got {ClockLogic.secondsUntilNextSettlement(ANCHOR)}`
		)
		local oneHourIn = ANCHOR + 3600
		assert(
			ClockLogic.nextSettlementAt(oneHourIn) == ANCHOR + DAY,
			`+1h next got {ClockLogic.nextSettlementAt(oneHourIn)}`
		)
		assert(
			ClockLogic.secondsUntilNextSettlement(oneHourIn) == 82800,
			`+1h remaining got {ClockLogic.secondsUntilNextSettlement(oneHourIn)}`
		)
	end)

	t:test("settlementsBetween counts the (from, to] range", function()
		assert(ClockLogic.settlementsBetween(ANCHOR, ANCHOR) == 0, "empty range must be 0")
		assert(
			ClockLogic.settlementsBetween(ANCHOR, ANCHOR + DAY) == 1,
			`one day got {ClockLogic.settlementsBetween(ANCHOR, ANCHOR + DAY)}`
		)
		assert(
			ClockLogic.settlementsBetween(ANCHOR, ANCHOR + 5 * DAY) == 5,
			`five days got {ClockLogic.settlementsBetween(ANCHOR, ANCHOR + 5 * DAY)}`
		)
		assert(
			ClockLogic.settlementsBetween(ANCHOR, ANCHOR - DAY) == 0,
			"backwards range must be 0"
		)
		assert(
			ClockLogic.settlementsBetween(ANCHOR + 1, ANCHOR + DAY - 1) == 0,
			"a range between two settlements contains none"
		)
		assert(
			ClockLogic.settlementsBetween(ANCHOR + 1, ANCHOR + 10 * DAY) == 10,
			"ten-day offline catch-up must replay 10 settlements"
		)
	end)

	t:test("formatCountdown renders Hh Mm and clamps negatives", function()
		assert(ClockLogic.formatCountdown(9540) == "2h 39m", ClockLogic.formatCountdown(9540))
		assert(ClockLogic.formatCountdown(3600) == "1h 0m", ClockLogic.formatCountdown(3600))
		assert(ClockLogic.formatCountdown(-5) == "0h 0m", ClockLogic.formatCountdown(-5))
		assert(ClockLogic.formatCountdown(0) == "0h 0m", ClockLogic.formatCountdown(0))
		assert(ClockLogic.formatCountdown(59) == "0h 0m", ClockLogic.formatCountdown(59))
	end)
end
