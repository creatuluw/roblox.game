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

	-- ROUND-09 REG-2: the boot audit read `workspace.StreamingTargetRadius` bare, the read threw in a
	-- capability-limited thread and the audit callback DIED - no world/instances/streaming lines, just a
	-- raw stack. The fix is a pure fold: a failed read becomes a default + `unknown`, never a crash.
	t:test(
		"round-09: a failed streaming read falls back to §13's 1000/64 and says unknown",
		function()
			assert(
				PerfGuard.STREAMING_RADIUS_TARGET == 1000,
				"§13's streaming target is ~1,000 studs"
			)
			assert(PerfGuard.STREAMING_MIN_RADIUS == 64, "the engine's min streaming radius is 64")

			local allFailed = PerfGuard.streamingState(nil, nil, nil)
			assert(allFailed.unknown == true, "three failed reads must report unknown")
			assert(allFailed.radius == 1000, `fallback radius is 1000, got {allFailed.radius}`)
			assert(allFailed.minRadius == 64, `fallback min is 64, got {allFailed.minRadius}`)
			assert(#allFailed.failed == 3, `three property names, got {#allFailed.failed}`)
			assert(allFailed.failed[1] == "StreamingEnabled", allFailed.failed[1])
			assert(allFailed.failed[2] == "StreamingTargetRadius", allFailed.failed[2])
			assert(allFailed.failed[3] == "StreamingMinRadius", allFailed.failed[3])

			-- The REAL live-place state the orchestrator set: streaming on, target 1000, min 64.
			local live = PerfGuard.streamingState(true, 1000, 64)
			assert(live.unknown == false, "a complete read is not unknown")
			assert(#live.failed == 0, "no failed properties")
			assert(
				live.enabled == true and live.radius == 1000 and live.minRadius == 64,
				"reads kept"
			)

			-- A radius that is not a real radius is a failed read, not a measurement of zero.
			local nanRadius = PerfGuard.streamingState(true, 0 / 0, 64)
			assert(nanRadius.unknown == true, "NaN radius = unknown")
			assert(nanRadius.radius == 1000, "NaN falls back to the target")
			assert(
				#nanRadius.failed == 1 and nanRadius.failed[1] == "StreamingTargetRadius",
				"names it"
			)
			local zeroRadius = PerfGuard.streamingState(true, 0, 64)
			assert(zeroRadius.radius == 1000, "0 falls back to the target")
		end
	)

	t:test(
		"round-09: the unknown streaming line keeps the audit readable, not the verdict",
		function()
			local state = PerfGuard.streamingState(nil, nil, nil)
			local line = PerfGuard.streamingUnknownLine(state)
			-- ROUND-13 #2: the line gained a PROVISIONAL tail (the verdict is now scheduled), and every
			-- word before it is byte-for-byte round-09's.
			assert(
				line
					== "[perf] streaming=unknown (property read failed: StreamingEnabled, "
						.. "StreamingTargetRadius, StreamingMinRadius) radius=1000 min=64 target=1000 "
						.. "verdict=unknown provisional (retrying after replication)",
				line
			)
			assert(string.find(line, "streaming=on", 1, true) == nil, "no fabricated 'on'")
			assert(string.find(line, "streaming=off", 1, true) == nil, "no fabricated 'off'")

			local radiusOnly =
				PerfGuard.streamingUnknownLine(PerfGuard.streamingState(true, nil, 64))
			assert(
				string.find(radiusOnly, "property read failed: StreamingTargetRadius)", 1, true)
					~= nil,
				radiusOnly
			)
			assert(string.find(radiusOnly, "min=64", 1, true) ~= nil, radiusOnly)
		end
	)

	t:test("round-09: auditReport prints every line even when the streaming read failed", function()
		local world = {
			parts = 12096,
			instances = 41022,
			over = false,
			classes = { Part = 12096, Script = 40 },
			-- ROUND-10 (E2): the bound's denominator is the SERVER's count, published as an attribute.
			serverParts = 20234,
		}
		-- Legacy shape (no budget injected): the world line still comes out, and the radius line is
		-- the `unknown` one instead of a number nobody measured.
		local unknownReport =
			PerfGuard.auditReport(world, nil, PerfGuard.streamingState(nil, nil, nil), 412)
		assert(#unknownReport.lines == 2, `two legacy lines, got {#unknownReport.lines}`)
		assert(
			unknownReport.lines[1] == PerfGuard.worldLine(12096, 41022, PerfGuard.WORLD_PART_BUDGET),
			unknownReport.lines[1]
		)
		assert(
			string.find(unknownReport.lines[2], "[perf] streaming=unknown", 1, true) == 1,
			`the failure is printed: {unknownReport.lines[2]}`
		)

		-- A known state keeps the legacy wording byte-for-byte.
		local knownReport =
			PerfGuard.auditReport(world, nil, PerfGuard.streamingState(true, 1024, 64), 412)
		assert(
			knownReport.lines[2] == "[perf] streaming on (target radius 1024 studs)",
			knownReport.lines[2]
		)

		-- With a budget injected, the §13 lines print in order; a failed read replaces ONLY the
		-- streaming line, and the budget's own streamingLine is never called to invent a verdict.
		local streamingCalls = 0
		local auditCalls: { [number]: number } = {}
		local stubBudget = {
			WORLD_PARTS = 61152,
			INSTANCE_MULTIPLIER = 4.24,
			TOP_CLASSES = 8,
			BOUND_STEP = 5000,
			SERVER_PART_ATTRIBUTE = "ServerPartCount",
			REDUCTION_COST = { billboardLayer = 2, labelFace = 2, mergedFace = 1, blankGui = 2 },
			SIGN_LAYERS = { fascia = "NameTag", roof = "RoofNameTag" },
			SIGN_MAX_DISTANCE = { fascia = 120, roof = 150 },
			auditLine = function(
				serverParts: number,
				instances: number,
				budget: number?,
				clientParts: number?
			)
				table.insert(auditCalls, serverParts)
				return {
					serverParts = serverParts,
					clientParts = if clientParts ~= nil then clientParts else 0,
					multiplier = 4.24,
					rawBound = serverParts * 4.24,
					instances = instances,
					budget = if budget ~= nil then budget else 61152,
					limit = 90000,
					surplus = instances - 90000,
					overParts = false,
					overInstances = false,
					pass = true,
					line = `[perf] instances={instances} serverParts={serverParts} bound=90000 verdict=ok`,
					derivation = `ceil5000({serverParts}x4.24=85792)`,
				}
			end,
			unboundedLine = function(instances: number, clientParts: number?): string
				local context = if clientParts ~= nil
					then ` (server did not publish ServerPartCount; client-visible parts={clientParts} are NOT a denominator)`
					else " (server did not publish ServerPartCount)"
				return `[perf] world instances={instances} serverParts=unknown bound=unknown verdict=unknown{context}`
			end,
			newReduction = function()
				return { fasciaTags = 0, buriedFaces = 0, mergedFaces = 0, blankGuis = 0 }
			end,
			redundantFasciaTag = function(): boolean
				return false
			end,
			blankLabel = function(text: string): boolean
				return #text == 0
			end,
			signMaxDistance = function(): number
				return 120
			end,
			reductionTotal = function(): number
				return 0
			end,
			reductionLine = function(): string
				return "[perf] reduce: nothing"
			end,
			topLine = function(): string
				return "[perf] top classes: Part=12096 Script=40"
			end,
			bucketLine = function(): string
				return "[perf] instances by kind: part=12096 (100%) ui=0 (0%) logic=40 (0%) other=0 (0%)"
			end,
			streamingLine = function(enabled: boolean, radius: number): string
				streamingCalls += 1
				return `[perf] streaming={if enabled then "on" else "off"} radius={radius}`
			end,
			targetsLine = function(memMb: number): string
				return `[perf] targets mem={memMb}`
			end,
		}
		local budgetUnknown =
			PerfGuard.auditReport(world, stubBudget, PerfGuard.streamingState(nil, nil, nil), 412)
		assert(#budgetUnknown.lines == 5, `five §13 lines, got {#budgetUnknown.lines}`)
		assert(streamingCalls == 0, "the budget's streaming line is not called for an unknown read")
		assert(
			string.find(budgetUnknown.lines[4], "[perf] streaming=unknown", 1, true) == 1,
			budgetUnknown.lines[4]
		)
		-- ROUND-10: the §13 verdict now takes the SERVER count as its denominator, with the client's
		-- streamed count carried as context only.
		assert(#auditCalls == 1 and auditCalls[1] == 20234, "the audit is given the server count")

		local budgetKnown =
			PerfGuard.auditReport(world, stubBudget, PerfGuard.streamingState(true, 1024, 64), 412)
		assert(streamingCalls == 1, "a known read goes through the budget's own line")
		assert(budgetKnown.lines[4] == "[perf] streaming=on radius=1024", budgetKnown.lines[4])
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

	-- ── round-10 (E2): the honest bound and the reduction pass ──────────────────────────────────
	t:test(
		"round-10: a missing server part count prints a refusal, never a client-shaped bound",
		function()
			local world = {
				parts = 20175,
				instances = 85670,
				over = false,
				classes = { Part = 20175, TextLabel = 1696 },
				serverParts = nil,
			}
			local budgetCalls = 0
			local stub = {
				WORLD_PARTS = 61152,
				INSTANCE_MULTIPLIER = 4.24,
				TOP_CLASSES = 8,
				BOUND_STEP = 5000,
				SERVER_PART_ATTRIBUTE = "ServerPartCount",
				REDUCTION_COST = { billboardLayer = 2, labelFace = 2, mergedFace = 1, blankGui = 2 },
				SIGN_LAYERS = { fascia = "NameTag", roof = "RoofNameTag" },
				SIGN_MAX_DISTANCE = { fascia = 120, roof = 150 },
				auditLine = function(
					serverParts: number,
					instances: number,
					budget: number?,
					clientParts: number?
				): PerfGuard.BudgetAudit
					budgetCalls += 1
					error(
						`auditLine must not be called without a server count ({serverParts}/{instances}/{budget}/{clientParts})`
					)
				end,
				topLine = function(): string
					return "[perf] instances top8: Part=20175"
				end,
				bucketLine = function(): string
					return "[perf] instances by kind: part=20175 (100%)"
				end,
				streamingLine = function(): string
					return "[perf] streaming=on radius=1000 target=1000 verdict=ok"
				end,
				targetsLine = function(): string
					return "[perf] targets desktop>=55 fps"
				end,
				unboundedLine = function(instances: number, clientParts: number?): string
					return `[perf] world instances={instances} serverParts=unknown bound=unknown verdict=unknown (server did not publish ServerPartCount; client-visible parts={clientParts} are NOT a denominator)`
				end,
				newReduction = function()
					return { fasciaTags = 0, buriedFaces = 0, mergedFaces = 0, blankGuis = 0 }
				end,
				redundantFasciaTag = function(): boolean
					return false
				end,
				blankLabel = function(): boolean
					return false
				end,
				signMaxDistance = function(): number
					return 120
				end,
				reductionTotal = function(): number
					return 0
				end,
				reductionLine = function(): string
					return "[perf] reduce: nothing"
				end,
			}
			local report = PerfGuard.auditReport(
				world,
				stub :: PerfGuard.BudgetApi,
				PerfGuard.streamingState(true, 1000, 64),
				2489
			)
			assert(budgetCalls == 0, "no server count means no bound is computed at all")
			assert(#report.lines == 5, `the five §13 lines still print (got {#report.lines})`)
			assert(
				string.find(report.lines[1], "bound=unknown", 1, true) ~= nil,
				`the first line is the refusal: {report.lines[1]}`
			)
			assert(
				string.find(report.lines[1], "client-visible parts=20175", 1, true) ~= nil,
				"the client count is named as context, not used"
			)
			assert(#report.warns == 1, `one warning, got {#report.warns}`)
			assert(
				string.find(report.warns[1], "ServerPartCount", 1, true) ~= nil,
				`the warning names the missing attribute: {report.warns[1]}`
			)
			assert(
				string.find(report.warns[1], "not the denominator", 1, true) ~= nil,
				report.warns[1]
			)
		end
	)

	t:test(
		"round-10: the trim is a no-op without an injected budget (nothing to price it by)",
		function()
			-- `PerfGuard.trim` must be callable before start() (a QA relay could fire early) and must not
			-- touch the DataModel when it has no cost table: guessing a deletion's worth is worse than
			-- deleting nothing.
			local tally = PerfGuard.trim()
			assert(tally.fasciaTags == 0, "no fascia tags without a budget")
			assert(tally.buriedFaces == 0 and tally.mergedFaces == 0, "no faces touched")
			assert(tally.blankGuis == 0, "no plates touched")
		end
	)

	-- ── ROUND-13 #2 (E2): the streaming VERDICT, never a third "unknown" ────────────────────────
	t:test(
		"streaming: the failed read is PROVISIONAL, and the retry schedule is declared",
		function()
			-- Three rounds of playtests ended on `streaming=unknown`, which is not evidence. The 3 s line is
			-- now explicitly provisional, attempt 1 lands at 5 s (replication settled) and there is exactly
			-- one retry at 10 s, after which the verdict comes from the place's own declaration.
			assert(PerfGuard.STREAMING_RETRY_SECONDS == 5, "attempt 1 must wait for replication")
			assert(PerfGuard.STREAMING_MAX_ATTEMPTS == 2, "5 s + one retry at 10 s = two attempts")
			assert(
				PerfGuard.STREAMING_RADIUS_TARGET == 1000,
				"the declared radius is §13's target"
			)

			local failed = PerfGuard.streamingState(nil, nil, nil)
			local provisional = PerfGuard.streamingUnknownLine(failed)
			assert(
				string.find(provisional, "provisional (retrying after replication)", 1, true) ~= nil,
				provisional
			)
			assert(
				string.find(provisional, "verdict=unknown", 1, true) ~= nil,
				"the provisional line still refuses to invent a verdict"
			)

			local wait = PerfGuard.streamingWaitLine(failed, 1)
			assert(string.find(wait, "streaming=pending", 1, true) ~= nil, wait)
			assert(string.find(wait, "attempt=1/2", 1, true) ~= nil, wait)
			assert(string.find(wait, "retry=5s", 1, true) ~= nil, wait)
			assert(
				string.find(wait, "StreamingTargetRadius", 1, true) ~= nil,
				`the wait line names what could not be read: {wait}`
			)
			assert(string.find(wait, "streaming=unknown", 1, true) == nil, "pending is not unknown")
		end
	)

	t:test("streaming: the declared verdict is a verdict, and it says (declared)", function()
		-- The project declares StreamingEnabled = true and a 1,000-stud radius, so the fallback verdict
		-- is `ok` - from the DECLARATION, never dressed up as a measurement.
		local failed = PerfGuard.streamingState(nil, nil, nil)
		local declared = PerfGuard.streamingDeclaredLine(failed)
		assert(string.find(declared, "streaming=on (declared)", 1, true) ~= nil, declared)
		assert(string.find(declared, "verdict=ok (declared)", 1, true) ~= nil, declared)
		assert(string.find(declared, "radius=1000", 1, true) ~= nil, declared)
		assert(string.find(declared, "min=64", 1, true) ~= nil, declared)
		assert(string.find(declared, "2x after replication", 1, true) ~= nil, declared)
		assert(string.find(declared, "verdict=unknown", 1, true) == nil, "declared is a verdict")
		-- The one read that DID work is used: a measured 1024 radius is printed, not the default.
		local half = PerfGuard.streamingDeclaredLine(PerfGuard.streamingState(true, 1024, 64))
		assert(string.find(half, "radius=1024", 1, true) ~= nil, half)
		assert(string.find(half, "verdict=ok", 1, true) ~= nil, half)
		-- A short radius reports `short`, and a disabled flag reports OFF: the line never flatters.
		local short = PerfGuard.streamingDeclaredLine(PerfGuard.streamingState(true, 400, 64))
		assert(string.find(short, "verdict=short", 1, true) ~= nil, short)
		local off = PerfGuard.streamingDeclaredLine(PerfGuard.streamingState(false, nil, nil))
		assert(string.find(off, "streaming=OFF (declared)", 1, true) ~= nil, off)
		assert(string.find(off, "verdict=off", 1, true) ~= nil, off)
	end)

	-- ── ROUND-13 #2 (E2): the reduction pass prints what it MEASURED, not only what it priced ────
	t:test(
		"trimDeltaLine: the Stats.InstanceCount delta is measured, and honest when it is not",
		function()
			local line = PerfGuard.trimDeltaLine(84318, 83680, 1)
			assert(string.find(line, "reduce pass 1 delta", 1, true) ~= nil, line)
			assert(string.find(line, "84318 -> 83680", 1, true) ~= nil, line)
			assert(string.find(line, "(-638 instances)", 1, true) ~= nil, line)

			-- Something re-streamed in between: the delta is negative and signed, not hidden.
			local grew = PerfGuard.trimDeltaLine(1000, 1200, 2)
			assert(string.find(grew, "(+200 instances)", 1, true) ~= nil, grew)
			assert(string.find(grew, "pass 2", 1, true) ~= nil, grew)

			-- A failed read is said out loud; the pass's own arithmetic still stands.
			local unknown = PerfGuard.trimDeltaLine(nil, nil, 1)
			assert(string.find(unknown, "unreadable", 1, true) ~= nil, unknown)
			assert(
				string.find(unknown, "the tally above is the pass's own arithmetic", 1, true) ~= nil,
				unknown
			)
			-- The second pass is scheduled after replication, not immediately.
			assert(
				PerfGuard.TRIM_SETTLE_SECONDS >= 10,
				"the second pass must wait for the streamed set"
			)
			assert(type(PerfGuard.instanceCount) == "function", "the delta reader is exported")
		end
	)

	t:test("round-10: the guard exposes the reduction entry point the QA relay calls", function()
		assert(type(PerfGuard.trim) == "function", "Perf.trim needs PerfGuard.trim")
		assert(
			PerfGuard.SERVER_PART_ATTRIBUTE == "ServerPartCount",
			"the guard reads the attribute PerfBudget names"
		)
	end)
end
