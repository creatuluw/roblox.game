--!strict
-- tests/perf_guard.spec.luau
-- LTY-30: the pure half of src/client/perf/PerfGuard.luau — the 1 Hz sampler's DECISIONS, which is
-- the only part of a perf loop that can be wrong in a way nobody notices until a low-end phone drops
-- to 18 fps and the ladder either never fires or flaps between levels.
--
-- What is asserted here (numbers, never Instances):
--   * the §13-derived thresholds (under 25 fps for 10 s degrades; 45 fps for 20 s recovers),
--   * the three-step ladder and its cumulative settings (life range -> clouds -> sale pops),
--   * the anti-flap rules: one step per settle window, a staged 10 s per further step, and no step
--     deeper than the ladder is long,
--   * the two evidence lines a critic reads off a playtest (`[perf] fps=.. mem=..`,
--     `[perf] world parts=.. instances=.. budget=..`) and the §13 part budget arithmetic.
-- The module is loaded from disk (src/client is outside the runner's module map); it must stay
-- engine-free at load time, and this spec is what proves it does.

return function(t, m)
	local fs = require("@lune/fs")
	local process = require("@lune/process")
	local luau = require("@lune/luau")
	-- The module map is not needed (PerfGuard is client-only) but reading it keeps the runner
	-- contract explicit: no map means the runner is broken, not this spec.
	assert(type(m) == "table" and next(m) ~= nil, "the runner must hand over the module map")

	local function resolvePath(relative: string): string
		local candidates = { `{process.cwd}/{relative}`, `{process.cwd}/../../{relative}` }
		for _, candidate in candidates do
			if fs.isFile(candidate) then
				return candidate
			end
		end
		error(`cannot find {relative} from {process.cwd}`)
	end

	local PerfGuard = luau.load(
		fs.readFile(resolvePath("games/leon-tycoon/src/client/perf/PerfGuard.luau")),
		{ debugName = "PerfGuard.luau" }
	)()

	t:test(
		"thresholds match the brief: under 25 fps for 10 s, back over 45 fps for 20 s",
		function()
			local limits = PerfGuard.THRESHOLDS
			assert(limits.lowFps == 25, `degrade line is {limits.lowFps} fps`)
			assert(limits.lowSeconds == 10, `degrade window is {limits.lowSeconds} s`)
			assert(limits.recoverFps == 45, `recover line is {limits.recoverFps} fps`)
			assert(limits.recoverSeconds == 20, `recover window is {limits.recoverSeconds} s`)
			assert(limits.sampleSeconds == 1, "the loop samples at 1 Hz")
			assert(limits.reportSeconds == 30, "the Studio report prints every 30 s")
			assert(
				limits.settleSeconds >= limits.recoverSeconds,
				"a level must not move again before the recover window has passed (anti-flap)"
			)
			assert(
				limits.recoverFps > limits.lowFps,
				"the recover line must sit above the degrade line"
			)
		end
	)

	t:test("the ladder is three ordered steps: life range, clouds, sale pops", function()
		local steps = PerfGuard.STEPS
		assert(#steps == 3, `the ladder has {#steps} steps, expected 3`)
		assert(steps[1].id == "life", `step 1 is {steps[1].id}`)
		assert(steps[2].id == "clouds", `step 2 is {steps[2].id}`)
		assert(steps[3].id == "pops", `step 3 is {steps[3].id}`)
		for index, step in steps do
			assert(step.level == index, `step {index} carries level {step.level}`)
			assert(#step.label > 0 and #step.detail > 0, `step {index} has no description`)
		end
	end)

	t:test("levelSettings is cumulative and never adds work", function()
		local idle = PerfGuard.levelSettings(0)
		assert(idle.lifeRange == 0, "level 0 applies no range limit")
		assert(idle.cloudFactor == 1, "level 0 keeps every cloud")
		assert(idle.salePops, "level 0 keeps sale pops")

		local one = PerfGuard.levelSettings(1)
		assert(one.lifeRange == 260, `step 1 range is {one.lifeRange}`)
		assert(one.cloudFactor == 1 and one.salePops, "step 1 must not touch clouds or pops")

		local two = PerfGuard.levelSettings(2)
		assert(two.lifeRange <= one.lifeRange, "step 2 must not widen the range back")
		assert(two.cloudFactor < 1 and two.cloudFactor > 0, "step 2 cuts cloud coverage")
		assert(two.salePops, "step 2 still keeps sale pops")

		local three = PerfGuard.levelSettings(3)
		assert(three.cloudFactor <= two.cloudFactor, "step 3 must not raise cloud density")
		assert(three.lifeRange <= two.lifeRange, "step 3 must not widen the range back")
		assert(three.salePops == false, "step 3 turns sale pops off")

		-- Out-of-range levels clamp instead of indexing nil (a corrupted level must not crash a phone).
		assert(
			PerfGuard.levelSettings(9).salePops == false,
			"a level past the end stays at the last step"
		)
		assert(PerfGuard.levelSettings(-1).lifeRange == 0, "a negative level is level 0")
	end)

	t:test("newLadder starts at level 0 with every counter at zero", function()
		local ladder = PerfGuard.newLadder()
		assert(ladder.level == 0 and ladder.lowSeconds == 0, "a fresh ladder is idle")
		assert(ladder.highSeconds == 0 and ladder.sinceChange == 0, "a fresh ladder has no history")
	end)

	t:test("decide: one step down when the low run reaches 10 s, not before", function()
		local idle = PerfGuard.newLadder()
		idle.lowSeconds = 9
		local early = PerfGuard.decide(idle)
		assert(early.action == "none", "9 s under the line is not a degradation")
		assert(early.level == 0, "a no-op decision keeps the level")

		idle.lowSeconds = 10
		local fired = PerfGuard.decide(idle)
		assert(fired.action == "down", "10 s under 25 fps must degrade")
		assert(fired.level == 1, `the first step lands on level {fired.level}`)
		assert(#fired.reason > 0, "a decision explains itself for the log line")
	end)

	t:test("decide: never deeper than the ladder, and recovery needs BOTH windows", function()
		local deep = PerfGuard.newLadder()
		deep.level = #PerfGuard.STEPS
		deep.lowSeconds = 600
		assert(PerfGuard.decide(deep).action == "none", "there is nothing left to turn off")

		local warm = PerfGuard.newLadder()
		warm.level = 2
		warm.highSeconds = 20
		warm.sinceChange = 5
		assert(
			PerfGuard.decide(warm).action == "none",
			"20 s of headroom immediately after a change must not flap back up"
		)
		warm.sinceChange = 20
		local recovered = PerfGuard.decide(warm)
		assert(recovered.action == "up", "20 s of headroom and a settled level gives a step back")
		assert(recovered.level == 1, `recovery drops one step (got {recovered.level})`)

		local idle = PerfGuard.newLadder()
		idle.highSeconds = 600
		idle.sinceChange = 600
		assert(PerfGuard.decide(idle).action == "none", "level 0 has nothing to recover")
	end)

	t:test("tick: 10 low samples degrade once, then the next step needs its own 10 s", function()
		local ladder = PerfGuard.newLadder()
		local downs = 0
		for _ = 1, 10 do
			local folded = PerfGuard.tick(ladder, 18)
			ladder = folded.ladder
			if folded.decision.action == "down" then
				downs += 1
			end
		end
		assert(downs == 1, `10 slow samples produced {downs} degradations`)
		assert(ladder.level == 1, `the ladder sits at level {ladder.level}`)
		assert(ladder.lowSeconds == 0, "the low run restarts after a step (staged, not a cliff)")
		assert(ladder.sinceChange == 0, "a change resets the settle window")

		-- Still slow, but only 9 further seconds: no second step yet.
		for _ = 1, 9 do
			ladder = PerfGuard.tick(ladder, 18).ladder
		end
		assert(ladder.level == 1, "a second step must wait for a second full window")
		ladder = PerfGuard.tick(ladder, 18).ladder
		assert(
			ladder.level == 2,
			`the ladder escalates after 20 slow seconds (level {ladder.level})`
		)
	end)

	t:test("tick: a good frame resets the low run, and recovery needs a settled level", function()
		local ladder = PerfGuard.newLadder()
		for _ = 1, 9 do
			ladder = PerfGuard.tick(ladder, 20).ladder
		end
		assert(ladder.lowSeconds == 9, "nine slow samples are counted")
		ladder = PerfGuard.tick(ladder, 60).ladder
		assert(ladder.lowSeconds == 0, "one good sample breaks the run (no degradation)")
		assert(ladder.level == 0, "the client never degraded")

		-- Drop to level 1, then 20 healthy seconds: one step back up, and the level settles again.
		for _ = 1, 10 do
			ladder = PerfGuard.tick(ladder, 12).ladder
		end
		assert(ladder.level == 1, "the slow run degraded the client")
		local ups = 0
		for _ = 1, 20 do
			local folded = PerfGuard.tick(ladder, 58)
			ladder = folded.ladder
			if folded.decision.action == "up" then
				ups += 1
			end
		end
		assert(ups == 1, `20 healthy seconds produced {ups} recoveries`)
		assert(ladder.level == 0, "the client is back to full detail")
	end)

	t:test("tick: a stalled or non-finite frame rate counts as zero, not as an error", function()
		local ladder = PerfGuard.newLadder()
		for _ = 1, 10 do
			ladder = PerfGuard.tick(ladder, 0 / 0).ladder
		end
		assert(ladder.level == 1, "NaN fps degrades like a stall (a stalled client is not healthy)")
		assert(ladder.level == 1 and ladder.lowSeconds == 0, "the counters stayed sane")
	end)

	t:test("fpsOf: frames over a window, one decimal, no division by zero", function()
		assert(PerfGuard.fpsOf(60, 1) == 60, "60 frames in a second is 60 fps")
		assert(
			PerfGuard.fpsOf(1, 3) == 0.3,
			`1 frame over 3 s is 0.3 fps (got {PerfGuard.fpsOf(1, 3)})`
		)
		assert(PerfGuard.fpsOf(0, 0) == 0, "no window means no reading, not an infinity")
		assert(PerfGuard.fpsOf(5, 0) == 0, "a zero-length window is a zero reading")
		assert(
			PerfGuard.fpsOf(1197, 20) == 59.9,
			"the reading is rounded to one decimal (59.85 -> 59.9)"
		)
	end)

	t:test("reportLine and worldLine are the two playtest evidence lines", function()
		assert(
			PerfGuard.reportLine(57.4, 412.2) == "[perf] fps=57 mem=412",
			PerfGuard.reportLine(57.4, 412.2)
		)
		assert(
			PerfGuard.reportLine(56.6, 411.9) == "[perf] fps=57 mem=412",
			"both figures round, not floor"
		)
		assert(PerfGuard.reportLine(0, 0) == "[perf] fps=0 mem=0", "a boot reading prints as zeros")

		local line = PerfGuard.worldLine(12096, 41022, PerfGuard.WORLD_PART_BUDGET)
		assert(
			line == `[perf] world parts=12096 instances=41022 budget={PerfGuard.WORLD_PART_BUDGET}`,
			line
		)
	end)

	t:test("WORLD_PART_BUDGET is the §13 arithmetic: 2,352 slabs x 26 parts", function()
		assert(PerfGuard.WORLD_PART_BUDGET == 2352 * 26, `budget {PerfGuard.WORLD_PART_BUDGET}`)
		assert(PerfGuard.WORLD_PART_BUDGET > 2352 * 3, "a slab needs more than three parts")
	end)

	t:test("state() is readable before start(): an idle snapshot, never an error", function()
		-- The critic reads `require(...).state()` from the command bar; before the guard boots (or in a
		-- place where it was disabled) that must answer with zeros, not throw.
		local state = PerfGuard.state()
		assert(state.running == false, "the guard has not booted in a headless load")
		assert(state.fps == 0 and state.memMb == 0, "no samples yet, so no readings")
		assert(state.level == 0, "an idle guard applies no degradation")
		assert(state.worldBudget == PerfGuard.WORLD_PART_BUDGET, "the budget is always reported")
		assert(PerfGuard.isRunning() == false, "isRunning agrees with the snapshot")
	end)

	t:test("copyState is a snapshot: a reader cannot mutate the loop's state", function()
		local state = {
			fps = 60,
			memMb = 400,
			level = 0,
			applied = "level 0 (full detail)",
			samples = 10,
			lowSeconds = 0,
			highSeconds = 3,
			lastReportAt = 12,
			lastChangeAt = 4,
			worldParts = 12096,
			worldBudget = PerfGuard.WORLD_PART_BUDGET,
			studioOnly = true,
			running = true,
		}
		local copy = PerfGuard.copyState(state)
		copy.level = 3
		copy.fps = 1
		assert(state.level == 0 and state.fps == 60, "the copy shares no fields with the original")
		assert(copy.worldBudget == state.worldBudget, "the copy carries every field")

		local line = PerfGuard.describe(copy)
		assert(string.find(line, "level=3", 1, true) ~= nil, line)
		assert(string.find(line, "world=12096/", 1, true) ~= nil, line)
	end)
end
