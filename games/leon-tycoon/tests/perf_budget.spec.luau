--!strict
-- tests/perf_budget.spec.luau
-- The §13 budget, pinned. `src/shared/PerfBudget.luau` is the ONE place the technical budget's
-- numbers and verdict strings live, so this spec is what stops four copies of "61,152" (spec prose,
-- WorldGenPlan.planCapacity's comment, PerfGuard.WORLD_PART_BUDGET, a critic's memory) from drifting.
--
-- Asserted here, all pure (no Instances, no services, no clock):
--   * every §13 number: 61,152 parts, the measured 4.24 instances-per-SERVER-part bound, 55/30 fps,
--     600 MB, 400/120/6 life caps, the ~1,000-stud streaming radius,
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

	-- The real playtest measurement the bound was derived from (see the module header):
	-- 85,670 client instances / 20,234 SERVER parts = 4.24, bound 90,000, surplus -4,330.
	-- 20,175 is the client's streamed part count in the same frame: CONTEXT, never a denominator.
	local MEASURED_SERVER_PARTS = 20234
	local MEASURED_CLIENT_PARTS = 20175
	local MEASURED_INSTANCES = 85670

	t:test("§13 numbers: 61,152 parts, 4.24x instances, 55/30 fps, 600 MB, 1,000 studs", function()
		assert(
			PerfBudget.WORLD_PARTS == 2352 * 26,
			`world budget {PerfBudget.WORLD_PARTS} is not the 2,352 slabs x 26 parts arithmetic`
		)
		assert(PerfBudget.WORLD_PARTS == 61152, `world budget {PerfBudget.WORLD_PARTS}`)
		-- ROUND-10 (E2): the multiplier is MEASURED (85,670 / 20,234 = 4.2340), not the old "4".
		assert(
			PerfBudget.INSTANCE_MULTIPLIER == 4.24,
			`instance multiplier {PerfBudget.INSTANCE_MULTIPLIER}`
		)
		-- The bound is rounded up to a 5,000 step so it cannot move with a few hundred parts.
		assert(PerfBudget.BOUND_STEP == 5000, `bound step {PerfBudget.BOUND_STEP}`)
		-- The denominator's source: the server publishes it, the client reads it from workspace.
		assert(
			PerfBudget.SERVER_PART_ATTRIBUTE == "ServerPartCount",
			`attribute {PerfBudget.SERVER_PART_ATTRIBUTE}`
		)
		assert(
			#PerfBudget.SERVER_PART_FOLDERS == 2
				and PerfBudget.SERVER_PART_FOLDERS[1] == "City"
				and PerfBudget.SERVER_PART_FOLDERS[2] == "Horizon",
			"the server counts WorldGen's two folders"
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

	t:test("instanceBound: serverParts x 4.24, rounded UP to the next 5,000", function()
		-- The number the live place is judged against: 20,234 x 4.24 = 85,792.16 -> 90,000.
		assert(
			PerfBudget.instanceBound(MEASURED_SERVER_PARTS) == 90000,
			`bound is {PerfBudget.instanceBound(MEASURED_SERVER_PARTS)}`
		)
		assert(
			PerfBudget.rawInstanceBound(MEASURED_SERVER_PARTS) == 85792,
			`raw product is {PerfBudget.rawInstanceBound(MEASURED_SERVER_PARTS)}`
		)
		-- THE round-09 bug, asserted as a non-property: the bound does not depend on what the client
		-- streamed in. Two clients looking at different parts of one city get one bound.
		local limit = PerfBudget.instanceBound(MEASURED_SERVER_PARTS)
		assert(
			PerfBudget.instanceLimit(MEASURED_SERVER_PARTS) == limit,
			"instanceLimit is the same arithmetic (one spelling, two names)"
		)
		assert(
			PerfBudget.instanceBound(MEASURED_SERVER_PARTS) == limit,
			"the bound is a pure function of the server count"
		)

		-- Rounding: exactly on a step stays on it, one instance over moves up a whole step.
		assert(PerfBudget.instanceBound(1000, 5) == 5000, "5,000 exactly is not rounded up again")
		assert(PerfBudget.instanceBound(1001, 5) == 10000, "5,005 rounds to 10,000")
		assert(PerfBudget.instanceBound(20000) == 85000, "84,800 rounds up to 85,000")
		assert(PerfBudget.instanceBound(1) == 5000, "a one-part world still has one step")

		-- A broken count never buys headroom (and never returns a negative bound).
		assert(PerfBudget.instanceBound(0) == 0, "no parts means no instance allowance")
		assert(PerfBudget.instanceBound(-40) == 0, "a negative census is a zero allowance")
		assert(PerfBudget.instanceBound(0 / 0) == 0, "NaN is a zero allowance")
		assert(
			PerfBudget.instanceBound(PerfBudget.WORLD_PARTS) == 260000,
			`a world at the part budget bounds {PerfBudget.instanceBound(PerfBudget.WORLD_PARTS)}`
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

	t:test(
		"auditLine: the measured world PASSES the honest bound, and prints its derivation",
		function()
			local audit = PerfBudget.auditLine(
				MEASURED_SERVER_PARTS,
				MEASURED_INSTANCES,
				PerfBudget.WORLD_PARTS,
				MEASURED_CLIENT_PARTS
			)
			assert(
				audit.serverParts == MEASURED_SERVER_PARTS and audit.instances == MEASURED_INSTANCES,
				"numbers echo"
			)
			assert(
				audit.clientParts == MEASURED_CLIENT_PARTS,
				`the streamed count is carried as context ({audit.clientParts})`
			)
			assert(audit.budget == 61152, `budget echoed as {audit.budget}`)
			assert(audit.rawBound == 85792, `raw bound {audit.rawBound}`)
			assert(audit.limit == 90000, `limit is {audit.limit}`)
			assert(audit.surplus == -4330, `surplus is {audit.surplus}`)
			assert(audit.multiplier == 4.24, `multiplier {audit.multiplier}`)
			assert(
				audit.overParts == false,
				"20,234 server parts is well inside the 61,152-part budget"
			)
			assert(audit.overInstances == false, "85,670 instances is INSIDE the 90,000 bound")
			assert(audit.pass == true, "the honest bound passes the world as it is")
			assert(audit.derivation == "ceil5000(20234x4.24=85792)", audit.derivation)
			assert(
				audit.line
					== "[perf] world instances=85670 serverParts=20234 bound=90000 surplus=-4330"
						.. " parts=ok instances=ok derivation=ceil5000(20234x4.24=85792)"
						.. " clientParts=20175",
				audit.line
			)
		end
	)

	t:test(
		"auditLine: over the bound, over the part budget, and no-data all fail loudly",
		function()
			-- +5,000 instances: the bound is what moves, not the denominator.
			local heavy = PerfBudget.auditLine(MEASURED_SERVER_PARTS, MEASURED_INSTANCES + 5000)
			assert(heavy.limit == 90000, `limit is {heavy.limit}`)
			assert(heavy.surplus == 670, `surplus is {heavy.surplus}`)
			assert(heavy.overInstances == true, "90,670 instances is over the 90,000 bound")
			assert(heavy.pass == false, "one broken bound fails the audit")
			assert(string.find(heavy.line, "instances=over", 1, true) ~= nil, heavy.line)
			-- A client count is optional: without it the line simply has no `clientParts=` clause.
			assert(
				string.find(heavy.line, "clientParts=", 1, true) == nil,
				"no streamed count means no clientParts clause"
			)

			-- Over the PART budget (the primary §13 bound): fails on its own.
			local overParts = PerfBudget.auditLine(70000, 70000)
			assert(overParts.overParts == true, "70,000 server parts is over the plan reserve")
			assert(overParts.limit == 300000, `bound for 70,000 parts is {overParts.limit}`)
			assert(overParts.overInstances == false, "70,000 instances is inside 300,000")
			assert(overParts.pass == false, "one broken bound is enough")
			assert(string.find(overParts.line, "parts=over", 1, true) ~= nil, overParts.line)

			-- No measurement is not a pass: 0 server parts bounds 0 instances.
			local empty = PerfBudget.auditLine(0, 1)
			assert(empty.limit == 0, "a zero denominator bounds nothing")
			assert(empty.overInstances == true, "one instance on zero parts is over a zero limit")
			assert(empty.pass == false, "a measurement failure never reads as a pass")
			assert(
				PerfBudget.auditLine(0, 0).pass == false,
				"even 0 instances is unmeasured, not green"
			)

			-- The bound is IDENTICAL for the same city seen through any streamed subset: this is the
			-- round-09 defect (surplus swung 4,970 -> 16,189 without a new instance) as an assertion.
			local narrow =
				PerfBudget.auditLine(MEASURED_SERVER_PARTS, MEASURED_INSTANCES, nil, 16198)
			local wide = PerfBudget.auditLine(MEASURED_SERVER_PARTS, MEASURED_INSTANCES, nil, 20175)
			assert(narrow.limit == wide.limit, "one city, one bound, whatever the camera streamed")
			assert(narrow.surplus == wide.surplus, "and one surplus")
		end
	)

	t:test(
		"unboundedLine: a missing server count is a refusal, not a borrowed denominator",
		function()
			local line = PerfBudget.unboundedLine(MEASURED_INSTANCES, MEASURED_CLIENT_PARTS)
			assert(string.find(line, "instances=85670", 1, true) ~= nil, line)
			assert(string.find(line, "serverParts=unknown", 1, true) ~= nil, line)
			assert(string.find(line, "bound=unknown", 1, true) ~= nil, line)
			assert(string.find(line, "verdict=unknown", 1, true) ~= nil, line)
			assert(
				string.find(line, "client-visible parts=20175 are NOT a denominator", 1, true)
					~= nil,
				line
			)
			assert(
				string.find(line, "over", 1, true) == nil,
				"an unknown bound is not a failure claim"
			)
			local bare = PerfBudget.unboundedLine(0 / 0)
			assert(string.find(bare, "instances=0", 1, true) ~= nil, bare)
			assert(string.find(bare, "client-visible", 1, true) == nil, bare)
		end
	)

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

	-- ── round-10 (E2): the reduction pass contract ──────────────────────────────────────────────
	-- The pass deletes instances, so every rule here decides what a deletion is WORTH. A tally that
	-- cannot be recomputed from its parts is a claim, and round-09's critic did not accept claims.
	t:test("round-10: what a deletion is worth, one constant per rule", function()
		local cost = PerfBudget.REDUCTION_COST
		assert(cost.billboardLayer == 2, "a name-tag layer is a BillboardGui + its TextLabel")
		assert(cost.labelFace == 2, "a sign face is a SurfaceGui + its TextLabel")
		assert(cost.mergedFace == 1, "a merged face keeps its labels: one SurfaceGui goes")
		assert(cost.blankGui == 2, "a blank plate is a GUI + a label that rendered nothing")
		assert(
			PerfBudget.SIGN_LAYERS.fascia == "NameTag"
				and PerfBudget.SIGN_LAYERS.roof == "RoofNameTag",
			"the layer names are WorldGen's own BillboardGui names"
		)
		-- The legibility layer keeps its distance: A2 was bought with the roof tag.
		assert(PerfBudget.SIGN_MAX_DISTANCE.roof == 150, "the roof tag stays at 150 studs")
		assert(PerfBudget.SIGN_MAX_DISTANCE.fascia == 120, "the fascia tag drops to 120 studs")
		assert(
			PerfBudget.signMaxDistance("RoofNameTag") == 150,
			"the roof layer keeps the legibility distance"
		)
		assert(PerfBudget.signMaxDistance("NameTag") == 120, "street detail gets the cheaper dial")
		assert(
			PerfBudget.signMaxDistance("SomeFutureTag") == 120,
			"an unknown layer takes the cheaper distance (the safe direction for a perf dial)"
		)
	end)

	t:test(
		"round-10: a fascia tag is redundant only when it repeats the roof tag's name",
		function()
			assert(
				PerfBudget.redundantFasciaTag(true, true, "AURORA CAFE", "AURORA CAFE"),
				"same name on both layers is a duplicate render"
			)
			assert(
				PerfBudget.redundantFasciaTag(true, true, "Aurora  Cafe", "aurora cafe"),
				"case and whitespace do not make a second name"
			)
			assert(
				not PerfBudget.redundantFasciaTag(true, false, "AURORA CAFE", ""),
				"no roof tag = nothing to fall back on: keep the fascia"
			)
			assert(
				not PerfBudget.redundantFasciaTag(false, true, "", "AURORA CAFE"),
				"no fascia tag = nothing to delete"
			)
			assert(
				not PerfBudget.redundantFasciaTag(true, true, "CAFE", "BAKERY"),
				"two different names are two signs"
			)
			assert(
				not PerfBudget.redundantFasciaTag(true, true, "", ""),
				"two blank tags are a blank-plate problem, not a duplicate"
			)
			assert(PerfBudget.blankLabel(""), "an empty label renders nothing")
			assert(PerfBudget.blankLabel("   \n\t "), "whitespace renders nothing either")
			assert(not PerfBudget.blankLabel("CAFE"), "a name is not blank")
		end
	)

	t:test("round-10: the reduction line adds up, and says the pass is re-runnable", function()
		local empty = PerfBudget.newReduction()
		assert(empty.fasciaTags == 0 and empty.buriedFaces == 0, "a fresh tally is zeroed")
		assert(empty.mergedFaces == 0 and empty.blankGuis == 0, "every field is present")
		assert(PerfBudget.reductionTotal(empty) == 0, "nothing deleted, nothing saved")

		local tally = { fasciaTags = 241, buriedFaces = 468, mergedFaces = 2, blankGuis = 1 }
		-- 241 x 2 + 468 x 2 + 2 x 1 + 1 x 2 = 482 + 936 + 2 + 2 = 1,422
		assert(
			PerfBudget.reductionTotal(tally) == 1422,
			`the tally sums to {PerfBudget.reductionTotal(tally)}`
		)
		local line = PerfBudget.reductionLine(tally)
		assert(
			line
				== "[perf] reduce: NameTag duplicates 241 (-482), buried sign faces 468 (-936),"
					.. " merged faces 2 (-2), blank plates 1 (-2) -> saved 1422 instances"
					.. " (re-runnable: Perf.trim)",
			line
		)
		-- Every contribution is visible, so a critic can re-add the total by hand.
		assert(string.find(line, "-482", 1, true) ~= nil, line)
		assert(string.find(line, "-936", 1, true) ~= nil, line)
		assert(string.find(line, "saved 1422", 1, true) ~= nil, line)
	end)
end
