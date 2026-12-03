--!strict
-- tests/perf_budget.spec.luau
-- The §13 budget, pinned. `src/shared/PerfBudget.luau` is the ONE place the technical budget's
-- numbers and verdict strings live, so this spec is what stops four copies of "61,152" (spec prose,
-- WorldGenPlan.planCapacity's comment, PerfGuard.WORLD_PART_BUDGET, a critic's memory) from drifting.
--
-- Asserted here, all pure (no Instances, no services, no clock):
--   * every §13 number: 61,152 parts, the 4x instance bound, 55/30 fps, 600 MB, 400/120/6 life caps,
--     the ~1,000-stud streaming radius,
--   * the instance-limit arithmetic and its floor-at-zero behaviour,
--   * classifyInstance's four buckets, including the suffix/prefix fallbacks and the "unknown class
--     lands in other" rule (a new Roblox class must never silently inflate "part"),
--   * summarise's totals, bucket fold and deterministic top-N order (count desc, name asc),
--   * the exact evidence lines a critic reads off a playtest, with the REAL measured world
--     (19,903 parts / 83,360 instances) as the failing fixture.

return function(t, m)
	local PerfBudget = m["game/PerfBudget"]
	local LifePlan = m["game/LifePlan"]
	assert(type(PerfBudget) == "table", "the runner must expose m['game/PerfBudget']")

	-- The real playtest measurement the bounds were derived from (see the module header):
	-- 19,903 parts, 83,360 instances, budget 61,152, instance limit 79,612, surplus 3,748.
	local MEASURED_PARTS = 19903
	local MEASURED_INSTANCES = 83360

	t:test("§13 numbers: 61,152 parts, 4x instances, 55/30 fps, 600 MB, 1,000 studs", function()
		assert(
			PerfBudget.WORLD_PARTS == 2352 * 26,
			`world budget {PerfBudget.WORLD_PARTS} is not the 2,352 slabs x 26 parts arithmetic`
		)
		assert(PerfBudget.WORLD_PARTS == 61152, `world budget {PerfBudget.WORLD_PARTS}`)
		assert(
			PerfBudget.INSTANCE_MULTIPLIER == 4,
			`instance multiplier {PerfBudget.INSTANCE_MULTIPLIER}`
		)
		assert(PerfBudget.DESKTOP_FPS == 55, `desktop target {PerfBudget.DESKTOP_FPS}`)
		assert(PerfBudget.PHONE_FPS == 30, `phone target {PerfBudget.PHONE_FPS}`)
		assert(PerfBudget.MEMORY_MB == 600, `memory budget {PerfBudget.MEMORY_MB}`)
		assert(
			PerfBudget.STREAMING_RADIUS == 1000,
			`streaming target {PerfBudget.STREAMING_RADIUS}`
		)
		assert(PerfBudget.TOP_CLASSES == 8, `boot line prints {PerfBudget.TOP_CLASSES} classes`)
		assert(
			PerfBudget.DESKTOP_FPS > PerfBudget.PHONE_FPS,
			"a desktop is held to a higher bar than a 390x844 phone"
		)
	end)

	t:test("life caps are §13/ADR-009 and agree with LifePlan.LIMITS", function()
		local caps = PerfBudget.LIFE_CAPS
		assert(caps.people == 400, `people cap {caps.people}`)
		assert(caps.cars == 120, `car cap {caps.cars}`)
		assert(caps.buses == 6, `bus cap {caps.buses}`)
		-- The runtime cap lives in LifePlan; this module owns the BUDGET version of it. Both must
		-- quote the same §13 sentence, and a change to one without the other is a spec violation.
		local limits = LifePlan.LIMITS
		assert(type(limits) == "table", "LifePlan must export LIMITS")
		assert(
			limits.people == caps.people,
			`LifePlan people {limits.people} vs budget {caps.people}`
		)
		assert(limits.cars == caps.cars, `LifePlan cars {limits.cars} vs budget {caps.cars}`)
		assert(limits.buses == caps.buses, `LifePlan buses {limits.buses} vs budget {caps.buses}`)
	end)

	t:test("instanceLimit: parts x 4, and a broken count never buys negative headroom", function()
		assert(
			PerfBudget.instanceLimit(MEASURED_PARTS) == 79612,
			`limit for {MEASURED_PARTS} parts is {PerfBudget.instanceLimit(MEASURED_PARTS)}`
		)
		assert(PerfBudget.instanceLimit(0) == 0, "no parts means no instance allowance")
		assert(PerfBudget.instanceLimit(-40) == 0, "a negative census is a zero allowance")
		assert(
			PerfBudget.instanceLimit(12096) == 48384,
			"the limit scales with the streamed-in world"
		)
		assert(
			PerfBudget.instanceLimit(PerfBudget.WORLD_PARTS) == PerfBudget.WORLD_PARTS * 4,
			"a world at the part budget may hold four instances per part"
		)
	end)

	t:test("classifyInstance: parts, ui, logic, other", function()
		for _, className in
			{ "Part", "MeshPart", "WedgePart", "TrussPart", "Terrain", "SpawnLocation" }
		do
			assert(
				PerfBudget.classifyInstance(className) == "part",
				`{className} should classify as a part`
			)
		end
		for _, className in
			{
				"TextLabel",
				"TextButton",
				"Frame",
				"ScrollingFrame",
				"ScreenGui",
				"SurfaceGui",
				"BillboardGui",
				"UIListLayout",
				"UIPadding",
				"UICorner",
			}
		do
			assert(
				PerfBudget.classifyInstance(className) == "ui",
				`{className} should classify as ui`
			)
		end
		for _, className in
			{
				"Folder",
				"Model",
				"ModuleScript",
				"Script",
				"LocalScript",
				"Attachment",
				"Weld",
				"Humanoid",
				"StringValue",
				"NumberValue",
				"RemoteEvent",
				"RemoteFunction",
			}
		do
			assert(
				PerfBudget.classifyInstance(className) == "logic",
				`{className} should classify as logic`
			)
		end
		for _, className in { "Sound", "PointLight", "ParticleEmitter", "Decal", "Sky", "Camera" } do
			assert(
				PerfBudget.classifyInstance(className) == "other",
				`{className} should classify as other`
			)
		end
		-- The rule that keeps the audit honest: an unknown class is visible in "other" instead of
		-- being guessed into a bucket the critic trusts.
		assert(
			PerfBudget.classifyInstance("SomeFutureRobloxClass") == "other",
			"an unknown class must land in other"
		)
		-- Nothing outside BaseParts ends in "Part": the suffix fallback cannot steal a GUI or a Model.
		assert(
			PerfBudget.classifyInstance("HumanoidRootPart") == "part",
			"a rig root is a BasePart"
		)
	end)

	t:test("summarise: totals, bucket fold and a deterministic top-N", function()
		local counts = {
			Part = 100,
			MeshPart = 20,
			TextLabel = 50,
			Frame = 10,
			Model = 30,
			StringValue = 5,
			Sound = 3,
			MysteryClass = 2,
		}
		local summary = PerfBudget.summarise(counts, 8)
		assert(summary.total == 220, `total is {summary.total}`)
		assert(summary.buckets.part == 120, `part bucket is {summary.buckets.part}`)
		assert(summary.buckets.ui == 60, `ui bucket is {summary.buckets.ui}`)
		assert(summary.buckets.logic == 35, `logic bucket is {summary.buckets.logic}`)
		assert(summary.buckets.other == 5, `other bucket is {summary.buckets.other}`)
		local buckets = summary.buckets
		assert(
			buckets.part + buckets.ui + buckets.logic + buckets.other == summary.total,
			"the four buckets must add up to the total (nothing is double counted or dropped)"
		)
		assert(#summary.top == 8, `top list has {#summary.top} entries`)

		local order = {}
		for index, entry in summary.top do
			order[index] = entry.class
		end
		assert(
			table.concat(order, ",")
				== "Part,TextLabel,Model,MeshPart,Frame,StringValue,Sound,MysteryClass",
			`top order is {table.concat(order, ",")}`
		)

		-- Ties break on the class name ascending, so two runs (and two machines) print one order.
		local tied = PerfBudget.summarise({ Beta = 5, Alpha = 5, Gamma = 7 }, 3)
		assert(tied.top[1].class == "Gamma", `first is {tied.top[1].class}`)
		assert(tied.top[2].class == "Alpha", `tie at 5 resolves to {tied.top[2].class}`)
		assert(tied.top[3].class == "Beta", `tie at 5 resolves to {tied.top[3].class}`)

		-- Clamping: asking for more classes than exist is not an error, and a zero-length top list is
		-- legal (bucketLine only wants the bucket sums).
		local tiny = PerfBudget.summarise({ Part = 4 }, 8)
		assert(#tiny.top == 1, "top is clamped to the classes seen")
		local none = PerfBudget.summarise({ Part = 4 }, 0)
		assert(#none.top == 0, "topCount 0 keeps no classes")
		assert(none.buckets.part == 4, "the buckets are still folded")

		-- A census never reports a negative or zero instance; both are dropped.
		local clean = PerfBudget.summarise({ Part = 4, Ghost = 0, Weird = -3 })
		assert(clean.total == 4, `total is {clean.total}`)
		assert(clean.buckets.other == 0, "a zero/negative count is not an instance")
	end)

	t:test("percent: one decimal, and never nan/inf", function()
		assert(PerfBudget.percent(120, 220) == 54.5, `120/220 is {PerfBudget.percent(120, 220)}`)
		assert(PerfBudget.percent(60, 220) == 27.3, `60/220 is {PerfBudget.percent(60, 220)}`)
		assert(PerfBudget.percent(220, 220) == 100, "a full bucket is 100%")
		assert(PerfBudget.percent(0, 220) == 0, "an empty bucket is 0%")
		assert(PerfBudget.percent(5, 0) == 0, "a zero whole is 0%, not an infinity")
		assert(PerfBudget.percent(5, -10) == 0, "a negative whole is 0%")
	end)

	t:test("auditLine: the measured world FAILS the instance bound, and says why", function()
		local audit =
			PerfBudget.auditLine(MEASURED_PARTS, MEASURED_INSTANCES, PerfBudget.WORLD_PARTS)
		assert(
			audit.parts == MEASURED_PARTS and audit.instances == MEASURED_INSTANCES,
			"numbers echo"
		)
		assert(audit.budget == 61152, `budget echoed as {audit.budget}`)
		assert(audit.limit == 79612, `limit is {audit.limit}`)
		assert(audit.surplus == 3748, `surplus is {audit.surplus}`)
		assert(audit.overParts == false, "19,903 parts is well inside the 61,152-part budget")
		assert(audit.overInstances == true, "83,360 instances is over the 79,612 bound")
		assert(audit.pass == false, "one broken bound fails the audit")
		assert(
			audit.line
				== "[perf] world parts=19903 instances=83360 budget=61152 limit=79612"
					.. " parts=ok instances=over surplus=3748",
			audit.line
		)
	end)

	t:test("auditLine: a healthy world passes, and the budget defaults to §13's", function()
		-- The server's whole city (19,903 parts) at the instance bound exactly: 0 surplus is a pass.
		local exact = PerfBudget.auditLine(MEASURED_PARTS, 79612)
		assert(exact.surplus == 0, `surplus is {exact.surplus}`)
		assert(exact.overInstances == false, "the bound is inclusive: at the limit is inside it")
		assert(exact.pass == true, "at both bounds the audit passes")

		-- A streamed-in client slice: fewer parts, plenty of headroom.
		local streamed = PerfBudget.auditLine(12096, 41022)
		assert(streamed.limit == 48384, `limit is {streamed.limit}`)
		assert(streamed.surplus == -7362, `surplus is {streamed.surplus}`)
		assert(streamed.pass == true, streamed.line)
		assert(
			streamed.line
				== "[perf] world parts=12096 instances=41022 budget=61152 limit=48384"
					.. " parts=ok instances=ok surplus=-7362",
			streamed.line
		)

		-- Over the PART budget: the primary §13 bound, and it fails on its own.
		local heavy = PerfBudget.auditLine(70000, 70000)
		assert(heavy.overParts == true, "70,000 parts is over the plan reserve")
		assert(heavy.overInstances == false, "70,000 instances is inside the 280,000 limit")
		assert(heavy.pass == false, "one broken bound is enough")
		assert(string.find(heavy.line, "parts=over", 1, true) ~= nil, heavy.line)

		-- An empty world is a measurement bug, not a pass: 0 parts limits 0 instances, so 1 instance
		-- is already over. That is deliberate — the audit never reports "pass" for no data.
		local empty = PerfBudget.auditLine(0, 1)
		assert(empty.overInstances == true, "one instance on zero parts is over a zero limit")
		assert(PerfBudget.auditLine(0, 0).pass == true, "a truly empty world passes trivially")
	end)

	t:test("topLine and bucketLine are the breakdown lines", function()
		local counts = { Part = 100, TextLabel = 50, Model = 30, Sound = 3 }
		assert(
			PerfBudget.topLine(counts, 8)
				== "[perf] instances top8: Part=100 TextLabel=50 Model=30 Sound=3",
			PerfBudget.topLine(counts, 8)
		)
		assert(
			PerfBudget.topLine(counts, 2) == "[perf] instances top2: Part=100 TextLabel=50",
			PerfBudget.topLine(counts, 2)
		)
		assert(
			PerfBudget.topLine({}, 8) == "[perf] instances top8: (none)",
			"an empty census prints (none), not a bare label"
		)
		assert(
			PerfBudget.topLine(counts) == PerfBudget.topLine(counts, PerfBudget.TOP_CLASSES),
			"the default top count is TOP_CLASSES"
		)

		local mixed = { Part = 100, MeshPart = 20, TextLabel = 50, Frame = 10, Model = 30 }
		assert(
			PerfBudget.bucketLine(mixed)
				== "[perf] instances by kind: part=120 (57.1%) ui=60 (28.6%) logic=30 (14.3%) other=0 (0%)",
			PerfBudget.bucketLine(mixed)
		)
		assert(
			PerfBudget.bucketLine({})
				== "[perf] instances by kind: part=0 (0%) ui=0 (0%)"
					.. " logic=0 (0%) other=0 (0%)",
			"an empty census still prints all four buckets (a missing line looks like a bug)"
		)
	end)

	t:test("streamingLine: on/off and radius vs the ~1,000-stud target", function()
		assert(
			PerfBudget.streamingLine(true, 1024)
				== "[perf] streaming=on radius=1024 target=1000 verdict=ok",
			PerfBudget.streamingLine(true, 1024)
		)
		assert(
			PerfBudget.streamingLine(true, 1000)
				== "[perf] streaming=on radius=1000 target=1000 verdict=ok",
			"the target itself is met, not 'short'"
		)
		assert(
			PerfBudget.streamingLine(true, 512)
				== "[perf] streaming=on radius=512 target=1000 verdict=short",
			PerfBudget.streamingLine(true, 512)
		)
		assert(
			PerfBudget.streamingLine(false, 1000)
				== "[perf] streaming=off radius=1000 target=1000 verdict=off",
			PerfBudget.streamingLine(false, 1000)
		)
		assert(
			PerfBudget.streamingLine(true, 0 / 0)
				== "[perf] streaming=on radius=0 target=1000 verdict=short",
			"a NaN radius prints 0, never nan"
		)
	end)

	t:test("targetsLine: the bar the playtest is judged against, plus the boot memory", function()
		assert(
			PerfBudget.targetsLine(412.4)
				== "[perf] targets desktop>=55 fps phone>=30 fps mem<=600 MB (boot mem=412 MB ok)",
			PerfBudget.targetsLine(412.4)
		)
		assert(
			PerfBudget.targetsLine(712)
				== "[perf] targets desktop>=55 fps phone>=30 fps mem<=600 MB (boot mem=712 MB over)",
			PerfBudget.targetsLine(712)
		)
		assert(
			PerfBudget.targetsLine(0)
				== "[perf] targets desktop>=55 fps phone>=30 fps mem<=600 MB"
					.. " (boot mem=no reading unknown)",
			"an unreadable memory reading says so instead of printing 0 MB"
		)
		assert(PerfBudget.memoryVerdict(600) == "ok", "the budget is inclusive")
		assert(PerfBudget.memoryVerdict(601) == "over", "601 MB is over")
		assert(PerfBudget.memoryVerdict(0) == "unknown", "no reading is not a pass")
		assert(PerfBudget.memoryVerdict(0 / 0) == "unknown", "NaN is not a pass")
	end)

	t:test("fpsTarget: phone gets the 30 FPS bar, everything else the desktop bar", function()
		assert(PerfBudget.fpsTarget("phone") == 30, `phone target {PerfBudget.fpsTarget("phone")}`)
		assert(PerfBudget.fpsTarget("desktop") == 55, `desktop {PerfBudget.fpsTarget("desktop")}`)
		assert(PerfBudget.fpsTarget("console") == 55, "a TV is held to the desktop bar")
		assert(PerfBudget.fpsTarget("") == 55, "an unknown device gets the stricter target")
	end)
end
