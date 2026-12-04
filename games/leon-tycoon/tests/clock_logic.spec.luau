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
		-- LTY-25 sun anchors: sunrise 06:00, solar noon 12:00, sunset 18:00 UTC.
		assert(ClockLogic.SUNRISE_HOUR == 6, `SUNRISE_HOUR {ClockLogic.SUNRISE_HOUR}`)
		assert(ClockLogic.NOON_HOUR == 12, `NOON_HOUR {ClockLogic.NOON_HOUR}`)
		assert(ClockLogic.SUNSET_HOUR == 18, `SUNSET_HOUR {ClockLogic.SUNSET_HOUR}`)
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

	-- -------------------------------------------------------------------------------------------
	-- LTY-25: the sun mapping the lighting rig consumes. LightingSystem only blends a palette with
	-- these numbers, so pinning them here pins what the sky does at every hour of the real day.
	-- -------------------------------------------------------------------------------------------

	t:test("sunClockTimeAt is the UTC hour, so 12:00 UTC is solar noon", function()
		-- Lighting.ClockTime: 6 = sunrise, 12 = noon overhead, 18 = sunset.
		local cases = {
			{ hour = 0, minute = 0, clock = 0 },
			{ hour = 6, minute = 0, clock = 6 },
			{ hour = 9, minute = 30, clock = 9.5 },
			{ hour = 12, minute = 0, clock = 12 },
			{ hour = 17, minute = 0, clock = 17 },
			{ hour = 18, minute = 0, clock = 18 },
			{ hour = 23, minute = 59, clock = 23 + 59 / 60 },
		}
		for _, case in cases do
			local got = ClockLogic.sunClockTimeAt(atUtc(case.hour, case.minute))
			assert(
				math.abs(got - case.clock) < 0.0001,
				`sun at {case.hour}:{case.minute} was {got}, expected {case.clock}`
			)
			assert(got >= 0 and got < 24, `sun clock {got} out of [0, 24)`)
		end
		-- Identity with the trading clock: the sun is highest exactly when the city trades hardest.
		local noon = atUtc(12, 0)
		assert(ClockLogic.sunClockTimeAt(noon) == ClockLogic.utcHourAt(noon), "sun must track UTC")
	end)

	t:test("lightBucketAt splits the day into night / dawn / day / golden", function()
		local cases = {
			{ hour = 0, minute = 0, bucket = "night" },
			{ hour = 5, minute = 59, bucket = "night" },
			{ hour = 6, minute = 0, bucket = "dawn" },
			{ hour = 8, minute = 0, bucket = "dawn" },
			{ hour = 8, minute = 59, bucket = "dawn" },
			{ hour = 9, minute = 0, bucket = "day" },
			{ hour = 12, minute = 0, bucket = "day" },
			{ hour = 16, minute = 59, bucket = "day" },
			{ hour = 17, minute = 0, bucket = "golden" },
			{ hour = 17, minute = 59, bucket = "golden" },
			{ hour = 18, minute = 0, bucket = "night" },
			{ hour = 23, minute = 59, bucket = "night" },
		}
		for _, case in cases do
			local stamp = atUtc(case.hour, case.minute)
			local got = ClockLogic.lightBucketAt(stamp)
			assert(got == case.bucket, `bucket at {case.hour}:{case.minute} was {got}`)
		end
		-- The sky bucket is NOT the trading phase: 07:00 is dark-ish dawn but still closed, and
		-- 17:00 is the golden handover where every business has shut its till.
		assert(ClockLogic.phaseAt(atUtc(7, 0)) == "closed", "07:00 must still be closed for trade")
		assert(ClockLogic.phaseAt(atUtc(17, 0)) == "closed", "17:00 must still be closed for trade")
	end)

	t:test("darknessAt: night is the whole 18:00-06:00 dark window", function()
		assert(ClockLogic.darknessAt(atUtc(12, 0)) == 0, "midday must be fully lit")
		assert(ClockLogic.darknessAt(atUtc(2, 0)) == 1, "02:00 must be fully dark")
		assert(ClockLogic.darknessAt(atUtc(18, 0)) == 1, "lights-up hour must be fully dark")
		assert(ClockLogic.darknessAt(atUtc(23, 59)) == 1, "23:59 must be fully dark")
		assert(ClockLogic.darknessAt(atUtc(6, 0)) == 1, "dawn starts from full dark")
		assert(ClockLogic.darknessAt(atUtc(9, 0)) == 0, "dawn ends fully lit")
		assert(ClockLogic.darknessAt(atUtc(16, 0)) == 0, "dusk starts from full day")
		-- Dawn ramps 1 -> 0 and dusk ramps 0 -> 1, monotonically.
		local previous = ClockLogic.darknessAt(atUtc(6, 0))
		for minute = 6 * 60 + 1, 9 * 60 do
			local value = ClockLogic.darknessAt(utcMidnight() + minute * 60)
			assert(value <= previous + 0.0001, `dawn must not brighten then darken at {minute}m`)
			previous = value
		end
		previous = ClockLogic.darknessAt(atUtc(16, 0))
		for minute = 16 * 60 + 1, 18 * 60 do
			local value = ClockLogic.darknessAt(utcMidnight() + minute * 60)
			assert(value >= previous - 0.0001, `dusk must not darken then brighten at {minute}m`)
			previous = value
		end
		-- Half way through dusk the sky is half way dark. Round-13 moved that midpoint to 17:30: dusk
		-- is compressed into the golden hour, so 17:00 is still the plain day palette.
		local halfDusk = ClockLogic.darknessAt(atUtc(17, 30))
		assert(math.abs(halfDusk - 0.5) < 0.01, `17:30 darkness {halfDusk} should be ~0.5`)
		assert(ClockLogic.darknessAt(atUtc(17, 0)) == 0, "17:00 is still full day, not half dusk")
	end)

	-- -------------------------------------------------------------------------------------------
	-- ROUND-13 dusk curve (critic gap 3): the old 16:00-18:00 smoothstep put darkness at 0.84 by
	-- 17:30 and 0.93 by 17:40, so every evening capture read as night and the golden pose was
	-- unusable. The contract now: darkness <= 0.5 until 17:30, full dark at the 18:00 lamps-on hour,
	-- the 18:00-06:00 window exact, noon (and the whole trading day) exactly 0, and monotone.
	-- -------------------------------------------------------------------------------------------

	t:test("darknessAt: dusk is compressed into the golden hour", function()
		-- Anchors a critic measures against a capture.
		assert(ClockLogic.darknessAt(atUtc(12, 0)) == 0, "noon must stay the exact day palette")
		assert(
			ClockLogic.darknessAt(atUtc(16, 45)) == 0,
			"16:45 (the golden pose) must be full day"
		)
		assert(ClockLogic.darknessAt(atUtc(17, 0)) == 0, "17:00 must still be full day")
		assert(
			ClockLogic.darknessAt(atUtc(17, 30)) <= 0.5,
			"darkness(17:30) must be <= 0.5 or evening frames read as night"
		)
		assert(ClockLogic.darknessAt(atUtc(18, 0)) == 1, "18:00 (lamps on) must be fully dark")
		assert(ClockLogic.darknessAt(atUtc(18, 30)) == 1, "18:30 must be fully dark")
		assert(ClockLogic.darknessAt(atUtc(22, 0)) == 1, "22:00 must be fully dark")

		-- <= 0.5 at EVERY instant up to 17:30, not just at the anchor: one sample per minute from the
		-- end of dawn to the lamps-on hour. This is the actual fix — the old curve crossed 0.5 at 17:00
		-- and was at 0.93 by 17:40.
		local base = utcMidnight()
		local previous = ClockLogic.darknessAt(base + 16 * 3600)
		for minute = 16 * 60 + 1, 17 * 60 + 30 do
			local stamp = base + minute * 60
			local value = ClockLogic.darknessAt(stamp)
			assert(value >= previous - 0.0001, `dusk must stay monotone at {minute}m`)
			assert(
				value <= 0.5 + 1e-9,
				`darkness {value} at {minute}m exceeds 0.5 before 17:30 - evening frames go near-night`
			)
			previous = value
		end
		-- ...and it still REACHES full night at 18:00, without ever going back up (monotone to sunset).
		for minute = 17 * 60 + 31, 18 * 60 do
			local value = ClockLogic.darknessAt(base + minute * 60)
			assert(value >= previous - 0.0001, `dusk must stay monotone at {minute}m`)
			assert(value <= 1, `darkness {value} at {minute}m exceeds 1`)
			previous = value
		end
		assert(math.abs(previous - 1) < 1e-6, `dusk must end at full dark, got {previous}`)

		-- The console evidence line LightingSystem prints at boot reads the same samples, so a playtest
		-- log can be checked against these numbers instead of trusting a comment.
		local rows = ClockLogic.duskEvidence()
		local byLabel: { [string]: number } = {}
		for _, row in rows do
			byLabel[row.label] = row.darkness
		end
		assert(#rows >= 6, `dusk evidence should sample >= 6 anchors, got {#rows}`)
		assert(byLabel["16:45"] == 0, "evidence: 16:45 must read 0.00")
		assert(byLabel["17:30"] <= 0.5, "evidence: 17:30 must read <= 0.50")
		assert(byLabel["18:00"] == 1, "evidence: 18:00 must read 1.00")
		assert(byLabel["22:00"] == 1, "evidence: 22:00 must read 1.00")
		local line = ClockLogic.duskEvidenceLine()
		assert(string.find(line, "17:30=0.50", 1, true) ~= nil, `evidence line: {line}`)
		assert(string.find(line, "18:00=1.00", 1, true) ~= nil, `evidence line: {line}`)
		assert(string.find(line, "16:45=0.00", 1, true) ~= nil, `evidence line: {line}`)
	end)

	t:test("warmthAt peaks at 08:00 and 17:00 and is zero at noon and midnight", function()
		assert(math.abs(ClockLogic.warmthAt(atUtc(8, 0)) - 1) < 0.0001, "08:00 must be full golden")
		assert(
			math.abs(ClockLogic.warmthAt(atUtc(17, 0)) - 1) < 0.0001,
			"17:00 must be full golden"
		)
		for _, hour in { 0, 2, 12, 13, 14, 15, 21, 23 } do
			local value = ClockLogic.warmthAt(atUtc(hour, 0))
			assert(value == 0, `{hour}:00 warmth {value} should be neutral`)
		end
		-- Both ramps rise into their peak and fall out of it again.
		local previous = 0
		for minute = 6 * 60, 8 * 60 do
			local value = ClockLogic.warmthAt(utcMidnight() + minute * 60)
			assert(value >= previous - 0.0001, `morning warmth must rise at {minute}m`)
			previous = value
		end
		previous = ClockLogic.warmthAt(atUtc(8, 0))
		for minute = 8 * 60 + 1, 10 * 60 do
			local value = ClockLogic.warmthAt(utcMidnight() + minute * 60)
			assert(value <= previous + 0.0001, `morning warmth must fall after 08:00, at {minute}m`)
			previous = value
		end
	end)

	t:test("the 24 h sweep is continuous - no popping sky", function()
		-- One sample every 15 s for a whole game day: the rig writes these values every 0.25 s, so a
		-- discontinuity would be a visible pop. The step may move, but never jump.
		--
		-- ROUND-13: the sampling got 4x finer and the darkness bound is stated per step, because the
		-- COMPRESSED dusk (round-13 contract: darkness <= 0.5 at 17:30, 1 at 18:00) forces the half of
		-- the ramp into the last 30 minutes: 0.5 of darkness over 1800 s. A smoothstep over that window
		-- peaks at 1.5 * 0.5 / 1800 = 0.00042 per second, i.e. 0.00625 per 15 s step - the old 0.02 per
		-- 60 s bound (0.005 per 15 s) is now mathematically unreachable for any eased 30-minute ramp,
		-- so the bound is 0.008 per 15 s. That is still 0.0005 of darkness per second, four orders of
		-- magnitude below the 0..1 range the palette blends on, and the 0.25 s tick test below asserts
		-- the number that actually reaches Lighting (0.0001 per write, bound 0.01).
		local DARKNESS_STEP_BOUND = 0.008
		local WARMTH_STEP_BOUND = 0.005
		local base = utcMidnight()
		local previousSun = ClockLogic.sunClockTimeAt(base)
		local previousDarkness = ClockLogic.darknessAt(base)
		local previousWarmth = ClockLogic.warmthAt(base)
		for step = 1, 24 * 60 * 4 do
			local stamp = base + step * 15
			local sun = ClockLogic.sunClockTimeAt(stamp)
			local darkness = ClockLogic.darknessAt(stamp)
			local warmth = ClockLogic.warmthAt(stamp)
			-- The sun wraps 24 -> 0 once a day: that is the clock, not a pop.
			local sunStep = math.abs(sun - previousSun)
			if sunStep > 12 then
				sunStep = 24 - sunStep
			end
			assert(sunStep <= 1 / 240 + 0.0001, `sun jumped {sunStep} h at step {step}`)
			assert(
				math.abs(darkness - previousDarkness) < DARKNESS_STEP_BOUND,
				`darkness jumped at step {step} ({previousDarkness} -> {darkness})`
			)
			assert(
				math.abs(warmth - previousWarmth) < WARMTH_STEP_BOUND,
				`warmth jumped at step {step} ({previousWarmth} -> {warmth})`
			)
			previousSun, previousDarkness, previousWarmth = sun, darkness, warmth
		end
	end)

	-- -------------------------------------------------------------------------------------------
	-- LTY-25 round-02: the contracts LightingSystem's cycle has to honour. These are pure-clock
	-- assertions (the engine shell itself is not Lune-testable), pinned where the live bug was:
	-- `Clock.set{hour=22}` must move the sun on the next tick, and no tick may make the sky pop.
	-- -------------------------------------------------------------------------------------------

	--- QACommands.Clock.set's forward-only target: the delta that lands on <hour>:<minute> UTC.
	local function clockSetDelta(stamp: number, hour: number, minute: number): number
		local secondsOfDay = stamp % DAY
		local target = hour * 3600 + minute * 60
		return (target - secondsOfDay) % DAY
	end

	t:test("Clock.set lands on the target hour and the sky follows on the next tick", function()
		-- Every target the critic types: 06:00 dawn, 12:00 day, 17:30 golden, 22:00 night.
		local targets = {
			{ hour = 6, minute = 0, bucket = "dawn", darkness = 1, warmth = 0 },
			{ hour = 12, minute = 0, bucket = "day", darkness = 0, warmth = 0 },
			{ hour = 17, minute = 30, bucket = "golden", darkness = 0.5, warmth = 0.7407 },
			{ hour = 22, minute = 0, bucket = "night", darkness = 1, warmth = 0 },
		}
		-- Start from ordinary server times, including one already past the target (tomorrow).
		local bases = { { 8, 0 }, { 12, 0 }, { 22, 30 }, { 23, 59 }, { 0, 0 }, { 6, 0 } }
		for _, base in bases do
			local from = atUtc(base[1], base[2])
			for _, target in targets do
				local delta = clockSetDelta(from, target.hour, target.minute)
				assert(delta >= 0 and delta < DAY, `Clock.set delta {delta} outside one day`)
				local landed = from + delta
				local secondsOfDay = landed % DAY
				assert(
					secondsOfDay == target.hour * 3600 + target.minute * 60,
					`landed at {secondsOfDay}s of day, want {target.hour}:{target.minute}`
				)
				local wantBucket = string.format(
					"bucket after Clock.set{hour = %d, minute = %d} was %s, want %s",
					target.hour,
					target.minute,
					tostring(ClockLogic.lightBucketAt(landed)),
					tostring(target.bucket)
				)
				assert(ClockLogic.lightBucketAt(landed) == target.bucket, wantBucket)
				assert(
					math.abs(ClockLogic.sunClockTimeAt(landed) - (target.hour + target.minute / 60))
						< 1e-9,
					"the sun must land on the requested hour"
				)
				-- The palette inputs the rig blends with: 22:00 is fully dark, noon fully lit.
				assert(
					math.abs(ClockLogic.darknessAt(landed) - target.darkness) < 0.001,
					`darkness at {target.hour}:{target.minute} was {ClockLogic.darknessAt(landed)}`
				)
				if target.hour == 22 then
					assert(
						ClockLogic.darknessAt(landed) == 1,
						"Clock.set{hour=22} must reach the fully dark palette"
					)
				end
			end
		end
	end)

	t:test("the QA offset is read live - a new offset repaints the sky in one tick", function()
		-- The round-01 bug: the offset was captured once, so Clock.set changed nothing. The cycle
		-- now reads `QACommands.state.timeOffset` on every tick, which is exactly this arithmetic:
		-- the SAME base stamp produces a different sky the moment the offset changes.
		local noon = atUtc(12, 0)
		assert(ClockLogic.darknessAt(noon) == 0, "noon must start fully lit")
		local cases = {
			-- QA offsets a critic actually types: +8 h = 20:00, +10 h = 22:00, -4 h = 08:00.
			{ hours = 10, bucket = "night", warmth = 0, dark = true },
			{ hours = 8, bucket = "night", warmth = 0, dark = true },
			{ hours = 5.5, bucket = "golden", warmth = 0.7407, dark = false },
			{ hours = -4, bucket = "dawn", warmth = 1, dark = false },
			{ hours = -12, bucket = "night", warmth = 0, dark = true },
		}
		for _, case in cases do
			local shifted = noon + case.hours * 3600
			local bucket = ClockLogic.lightBucketAt(shifted)
			assert(
				bucket == case.bucket,
				`offset {case.hours}h gave bucket {bucket}, want {case.bucket}`
			)
			assert(
				math.abs(ClockLogic.warmthAt(shifted) - case.warmth) < 0.001,
				`offset {case.hours}h gave warmth {ClockLogic.warmthAt(shifted)}`
			)
			if case.dark then
				assert(
					ClockLogic.darknessAt(shifted) == 1,
					`offset {case.hours}h must be full night`
				)
			else
				assert(
					ClockLogic.darknessAt(shifted) ~= ClockLogic.darknessAt(noon),
					`offset {case.hours}h did not change the palette input`
				)
			end
		end
		-- And the offset is absolute, not cumulative: re-reading it twice gives the same sky.
		local stamp = noon + 10 * 3600
		assert(
			ClockLogic.lightBucketAt(stamp) == ClockLogic.lightBucketAt(stamp),
			"re-reading a live offset must be idempotent"
		)
	end)

	t:test("a 0.25 s cycle tick can never pop the sky", function()
		-- LightingSystem writes every 0.25 s (UPDATE_INTERVAL). Whatever the phase, the step between
		-- two consecutive writes must be below what an eye can see, at every second of the day.
		local TICK = 0.25
		local base = utcMidnight()
		local previousDarkness = ClockLogic.darknessAt(base)
		local previousWarmth = ClockLogic.warmthAt(base)
		local previousSun = ClockLogic.sunClockTimeAt(base)
		local worstDarkness, worstWarmth, worstSun = 0, 0, 0
		for second = 1, DAY do
			local stamp = base + second
			local darkness = ClockLogic.darknessAt(stamp)
			local warmth = ClockLogic.warmthAt(stamp)
			local sun = ClockLogic.sunClockTimeAt(stamp)
			local sunStep = math.abs(sun - previousSun) % 24
			if sunStep > 12 then
				sunStep = 24 - sunStep
			end
			worstDarkness = math.max(worstDarkness, math.abs(darkness - previousDarkness) * TICK)
			worstWarmth = math.max(worstWarmth, math.abs(warmth - previousWarmth) * TICK)
			worstSun = math.max(worstSun, sunStep * TICK)
			previousDarkness, previousWarmth, previousSun = darkness, warmth, sun
		end
		-- 0.01 of darkness or 0.005 of warmth per write is invisible; the sun must creep.
		assert(worstDarkness < 0.01, `darkness steps {worstDarkness} per tick - that pops`)
		assert(worstWarmth < 0.005, `warmth steps {worstWarmth} per tick - that pops`)
		assert(worstSun < 0.001, `sun steps {worstSun} h per tick - that pops`)
	end)

	t:test("the day / night palette blend stays warm and bounded", function()
		-- Mirror of LightingSystem's §7 palette (day = warm golden hour, night = cold blue). The blend
		-- input is `darknessAt`, so this pins what the city actually looks like at each anchor.
		local DAY_BRIGHTNESS, NIGHT_BRIGHTNESS = 3, 0.9
		local DAY_EXPOSURE, NIGHT_EXPOSURE = 0.15, 0.4
		local TINT_STRENGTH = 0.35
		local function blend(day: number, night: number, darkness: number): number
			return day + (night - day) * darkness
		end

		-- Anchors: noon is the warm day palette exactly, 22:00 the night palette exactly.
		local noon = atUtc(12, 0)
		assert(
			blend(DAY_BRIGHTNESS, NIGHT_BRIGHTNESS, ClockLogic.darknessAt(noon)) == 3,
			"noon brightness must be the full day value"
		)
		assert(
			blend(DAY_EXPOSURE, NIGHT_EXPOSURE, ClockLogic.darknessAt(noon)) == 0.15,
			"noon exposure must be the full day value"
		)
		local night = atUtc(22, 0)
		assert(
			math.abs(blend(DAY_BRIGHTNESS, NIGHT_BRIGHTNESS, ClockLogic.darknessAt(night)) - 0.9)
				< 1e-9,
			"22:00 must sit on the night palette"
		)

		-- Every second of the day: brightness/exposure/tint inside the palette's own edges.
		local base = utcMidnight()
		for second = 0, DAY - 1, 60 do
			local stamp = base + second
			local darkness = ClockLogic.darknessAt(stamp)
			local warmth = ClockLogic.warmthAt(stamp)
			assert(darkness >= 0 and darkness <= 1, `darkness {darkness} at {second}s`)
			assert(warmth >= 0 and warmth <= 1, `warmth {warmth} at {second}s`)
			local brightness = blend(DAY_BRIGHTNESS, NIGHT_BRIGHTNESS, darkness)
			assert(
				brightness >= NIGHT_BRIGHTNESS - 1e-9 and brightness <= DAY_BRIGHTNESS + 1e-9,
				`brightness {brightness} outside the palette at {second}s`
			)
			local tint = math.clamp(warmth * (1 - darkness * 0.6), 0, 1) * TINT_STRENGTH
			assert(tint >= 0 and tint <= TINT_STRENGTH, `tint {tint} out of range at {second}s`)
		end
	end)
end
