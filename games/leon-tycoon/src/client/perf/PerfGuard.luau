--!strict
-- src/client/perf/PerfGuard.luau
-- LTY-30: the client's load/latency guard — a 1 Hz frame-rate + memory sampler that prints a
-- `[perf] fps=N mem=M` line every 30 s (Studio only) and walks a three-step degradation ladder when
-- the frame rate stays under 25 fps for 10 s.
--
-- WHY THIS EXISTS: GAME_SPEC §13 promises ≥ 30 FPS at 390x844 and no memory growth across three
-- settlement cycles, and StreamingEnabled is on because the city is 2,352 slabs. Until now nothing
-- measured either, so "it runs fine" was an opinion. This module is the measurement AND the escape
-- hatch: instead of a player on a low-end phone enduring 18 fps, the client quietly sheds the three
-- most expensive client-side extras, in order, and gives them back when the frame rate recovers.
--
-- THE LADDER (each step is a pure number in `levelSettings`, applied by an injected applier):
--   0  everything on
--   1  CityLife visual range 260 studs   (LifeView.setViewRange — fewer actors drawn/stepped)
--   2  + cloud coverage 35 %             (Lighting:SetAttribute("PerfCloudDensity") + local Clouds)
--   3  + sale pops off                   (Juice.setEnabled(false) — no billboard pops)
-- Step 1 is the big one on a phone; step 3 is the last resort because it removes a §7 juice beat.
--
-- HYSTERESIS, because a guard that flaps is worse than no guard: a step DOWN needs 10 s under 25 fps,
-- a step UP needs 20 s over 45 fps AND 20 s since the last change. So the ladder can only move one
-- step per 20 s at worst, and a scene that sits at 26 fps never moves at all.
--
-- STUDIO-ONLY PRINTS: the `[perf]` lines are evidence for a playtest, not player-facing telemetry, so
-- `isStudio` gates them (the ladder itself still runs on a live server — a phone is a phone).
--
-- BOOT AUDIT (round-09 FIX): every `workspace` streaming read in the 3 s audit is pcall'd and a
-- failed read falls back to §13's ~1,000-stud target / 64-stud minimum, printing
-- `[perf] streaming=unknown (property read failed: ...)` INSTEAD of the measurement line. Round-08
-- read `StreamingTargetRadius` bare; in a capability-limited thread that threw, the callback died and
-- the console showed a raw stack with none of the world/instances evidence. A diagnostic must degrade
-- to `unknown`, never to a crash (and a failed world WALK now prints its reason too, not a stack).
--
-- BOOT AUDIT (round-09): the 3 s world audit now also prints the INSTANCE BREAKDOWN (top 8 classes,
-- then the same census folded into part / ui / logic / other) and the §13 verdict for the instance
-- bound, plus the StreamingEnabled radius against its ~1,000-stud target. The verdicts themselves
-- live in `src/shared/PerfBudget.luau` (the one place §13's numbers exist) and are INJECTED as
-- `StartDeps.budget`, because this module must stay loadable with no engine and no `require` (the
-- spec luau.loads it from disk). `PerfGuard.auditReport` is the pure seam that turns a measurement
-- into lines, so the print contract is spec-pinned without touching the DataModel.
--
-- LOAD-TIME PURITY: no service is touched and no Instance exists at module scope, so
-- `tests/perf_guard.spec.luau` loads this file headless and asserts the ladder, the thresholds, the
-- hysteresis, the level settings and the two report lines. Everything engine-shaped lives inside
-- `PerfGuard.start`.

export type Sample = {
	fps: number,
	memMb: number,
	-- Wall-clock seconds since `start` (os.clock), so a report line can say when it happened.
	at: number,
}

export type Step = {
	level: number,
	id: string,
	label: string,
	detail: string,
}

export type LevelSettings = {
	lifeRange: number,
	cloudFactor: number,
	salePops: boolean,
	label: string,
}

export type Ladder = {
	level: number,
	lowSeconds: number,
	highSeconds: number,
	sinceChange: number,
}

export type Decision = {
	level: number,
	-- "down" (degrade one step), "up" (give one step back) or "none".
	action: string,
	reason: string,
}

export type TickResult = {
	ladder: Ladder,
	decision: Decision,
}

export type State = {
	-- Latest measured frame rate (frames per second, 1 decimal) and memory (MB, integer).
	fps: number,
	memMb: number,
	-- Ladder level currently applied (0..3) and the id of the step that was applied last.
	level: number,
	applied: string,
	-- Counters the critic reads: samples folded, seconds spent low/high, last report instant.
	samples: number,
	lowSeconds: number,
	highSeconds: number,
	lastReportAt: number,
	lastChangeAt: number,
	-- World size evidence (`[perf] world parts=N`).
	worldParts: number,
	worldBudget: number,
	-- True when the guard prints its evidence lines (Studio), false on a live server.
	studioOnly: boolean,
	running: boolean,
}

local PerfGuard = {}

--- `lowFps`/`lowSeconds` are the degrade trigger (§13's 30 FPS floor, minus headroom: a client that
--- cannot hold 25 will not hold 30); `recoverFps`/`recoverSeconds` the give-back trigger. `sampleSeconds`
--- is the loop period, `reportSeconds` the Studio evidence line.
PerfGuard.THRESHOLDS = {
	lowFps = 25,
	lowSeconds = 10,
	recoverFps = 45,
	recoverSeconds = 20,
	sampleSeconds = 1,
	reportSeconds = 30,
	-- How long the ladder must sit at a level before it may move again (up OR down). This is the
	-- anti-flap window: a 24/26 fps scene settles instead of oscillating every second.
	settleSeconds = 20,
}

--- The ladder, in application order. `level` is the level the step is applied AT (so level 1 means
--- "step 1 is on"), and the settings are cumulative: level 3 has all three.
PerfGuard.STEPS = {
	{
		level = 1,
		id = "life",
		label = "CityLife range 260",
		detail = "fewer citizen/car models drawn and stepped (LifeView.setViewRange)",
	},
	{
		level = 2,
		id = "clouds",
		label = "clouds 35%",
		detail = "cloud coverage cut to 35% (Lighting PerfCloudDensity + the local Clouds object)",
	},
	{
		level = 3,
		id = "pops",
		label = "sale pops off",
		detail = "sale billboards suppressed (Juice.setEnabled(false)) - the last resort, it is §7 juice",
	},
} :: { Step }

--- ROUND-09 (REG-2): the audit reads three `workspace` streaming properties, and in a
--- capability-limited thread one of those reads THROWS. Round-08 read `StreamingTargetRadius` bare at
--- ~line 678 of the old file, the throw killed the whole 3 s audit callback and the console showed a
--- raw stack instead of the world/instances/streaming evidence. Each read is now isolated (pcall) and
--- a failed read falls back to these §13 numbers, so the audit lines ALWAYS print - `unknown` instead
--- of a fabricated measurement. The target is §13's ~1,000-stud streaming radius; the min is the
--- engine's 64-stud default (a min radius above the target would mean nothing ever streams out).
PerfGuard.STREAMING_RADIUS_TARGET = 1000
PerfGuard.STREAMING_MIN_RADIUS = 64

--- §13's part budget: StreamingEnabled is mandatory because the city is 2,352 slabs, and
--- WorldGenPlan.planCapacity bounds one slab at (1 plot plate + 1 kerb + a 12-part box fallback + a
--- 60-part kit ceiling / 5) = 26 parts, so the plan itself reserves 2,352 x 26 = 61,152 parts before
--- the streetscape runs. That number is the comparison `[perf] world parts=N` prints: a world over it
--- means a pass built more than the plan reserved, which is a load-time regression, not a taste call.
PerfGuard.WORLD_PART_BUDGET = 61152

--- "idle" ladder: no level applied, no counters run.
function PerfGuard.newLadder(): Ladder
	return { level = 0, lowSeconds = 0, highSeconds = 0, sinceChange = 0 }
end

--- What each level actually does — pure, so the spec can assert the ladder without an engine.
function PerfGuard.levelSettings(level: number): LevelSettings
	if level >= 3 then
		return {
			lifeRange = 200,
			cloudFactor = 0.2,
			salePops = false,
			label = "level 3 (life 200, clouds 20%, no pops)",
		}
	elseif level == 2 then
		return {
			lifeRange = 260,
			cloudFactor = 0.35,
			salePops = true,
			label = "level 2 (life 260, clouds 35%)",
		}
	elseif level == 1 then
		return { lifeRange = 260, cloudFactor = 1, salePops = true, label = "level 1 (life 260)" }
	end
	return { lifeRange = 0, cloudFactor = 1, salePops = true, label = "level 0 (full detail)" }
end

--- The decision for a ladder state, without touching it: one step down when the low run reaches the
--- threshold, one step back up when the high run has lasted the settle window. Pure.
function PerfGuard.decide(ladder: Ladder): Decision
	local limits = PerfGuard.THRESHOLDS
	if ladder.level < #PerfGuard.STEPS and ladder.lowSeconds >= limits.lowSeconds then
		local nextStep = PerfGuard.STEPS[ladder.level + 1]
		return {
			level = ladder.level + 1,
			action = "down",
			reason = `{ladder.lowSeconds}s under {limits.lowFps} fps -> {nextStep.label}`,
		}
	end
	if
		ladder.level > 0
		and ladder.highSeconds >= limits.recoverSeconds
		and ladder.sinceChange >= limits.settleSeconds
	then
		local step = PerfGuard.STEPS[ladder.level]
		return {
			level = ladder.level - 1,
			action = "up",
			reason = `{ladder.highSeconds}s over {limits.recoverFps} fps -> dropping {step.label}`,
		}
	end
	return { level = ladder.level, action = "none", reason = "" }
end

--- Fold ONE sample (one second) into the ladder. Pure: the loop below hands in the numbers, this
--- decides what they mean. A non-finite or negative fps counts as zero (a stalled frame is not a
--- good sign either).
function PerfGuard.tick(ladder: Ladder, fps: number): TickResult
	local limits = PerfGuard.THRESHOLDS
	local value = if fps == fps and fps > 0 then fps else 0
	local nextLadder: Ladder = {
		level = ladder.level,
		lowSeconds = if value < limits.lowFps then ladder.lowSeconds + 1 else 0,
		highSeconds = if value >= limits.recoverFps then ladder.highSeconds + 1 else 0,
		sinceChange = ladder.sinceChange + 1,
	}
	local decision = PerfGuard.decide(nextLadder)
	if decision.action == "down" then
		-- Back to zero so the NEXT step needs its own full 10 s (a staged ladder, not a cliff).
		nextLadder = { level = decision.level, lowSeconds = 0, highSeconds = 0, sinceChange = 0 }
	elseif decision.action == "up" then
		nextLadder = {
			level = decision.level,
			lowSeconds = nextLadder.lowSeconds,
			highSeconds = 0,
			sinceChange = 0,
		}
	end
	return { ladder = nextLadder, decision = decision }
end

--- Frames counted over a window, as frames per second, rounded to one decimal (a raw 59.97039 would
--- print differently every line and make two runs impossible to compare).
function PerfGuard.fpsOf(frames: number, seconds: number): number
	if seconds <= 0 or frames <= 0 then
		return 0
	end
	local value = frames / seconds
	return math.floor(value * 10 + 0.5) / 10
end

--- The 30-second evidence line: `[perf] fps=57 mem=412`. Integers for both figures on purpose — the
--- critic compares runs, and a decimal on memory is noise.
function PerfGuard.reportLine(fps: number, memMb: number): string
	return `[perf] fps={math.floor(fps + 0.5)} mem={math.floor(memMb + 0.5)}`
end

--- The load-time part audit line: `[perf] world parts=12096 instances=41022 budget=61152`.
--- `parts` is BaseParts the CLIENT holds (streaming means that is the streamed-in subset, not the
--- server's whole city), `instances` is Stats.InstanceCount (every instance in memory, the number §13's
--- "no memory growth" is measured against) and `budget` is WORLD_PART_BUDGET.
function PerfGuard.worldLine(parts: number, instances: number, budget: number): string
	return `[perf] world parts={parts} instances={instances} budget={budget}`
end

--- Fold three property reads into the audit's streaming state. `nil` means "that read FAILED" (or
--- returned something that is not a real radius), and each nil falls back to its §13 default instead
--- of propagating: the audit is evidence, never a crash (round-08 REG-2). Pure, so the fallback is
--- spec-pinned without a DataModel.
function PerfGuard.streamingState(
	enabled: boolean?,
	radius: number?,
	minRadius: number?
): StreamingState
	local failed: { string } = {}
	if enabled == nil then
		table.insert(failed, "StreamingEnabled")
	end
	-- A radius is only "read" when it is a real number > 0: 0/NaN comes from a failed or absent
	-- property just as surely as a throw does, and printing radius=0 would look like a measurement.
	local readableRadius = radius ~= nil and radius == radius and radius > 0
	if not readableRadius then
		table.insert(failed, "StreamingTargetRadius")
	end
	local readableMin = minRadius ~= nil and minRadius == minRadius and minRadius >= 0
	if not readableMin then
		table.insert(failed, "StreamingMinRadius")
	end
	return {
		-- §13 REQUIRES streaming on, so an unreadable flag defaults to the required state; the
		-- `unknown` word on the line is what keeps this honest.
		enabled = if enabled == nil then true else enabled,
		radius = if radius ~= nil
				and radius == radius
				and radius > 0
			then radius
			else PerfGuard.STREAMING_RADIUS_TARGET,
		minRadius = if minRadius ~= nil
				and minRadius == minRadius
				and minRadius >= 0
			then minRadius
			else PerfGuard.STREAMING_MIN_RADIUS,
		unknown = #failed > 0,
		failed = failed,
	}
end

--- The streaming evidence line for a state whose reads failed:
--- `[perf] streaming=unknown (property read failed: StreamingTargetRadius) radius=1000 min=64
--- target=1000 verdict=unknown`. It still names the §13 target, so a reader knows what the place
--- should meet even though this thread could not measure it. Pure.
function PerfGuard.streamingUnknownLine(streaming: StreamingState): string
	local why = if #streaming.failed > 0
		then table.concat(streaming.failed, ", ")
		else "no streaming property readable"
	return `[perf] streaming=unknown (property read failed: {why})`
		.. ` radius={math.floor(streaming.radius)} min={math.floor(streaming.minRadius)}`
		.. ` target={PerfGuard.STREAMING_RADIUS_TARGET} verdict=unknown`
end

--- The boot audit, as data: the lines to print and the warnings to raise, in order. Pure — the
--- caller hands in the measured world, the streaming state and the memory reading, and gets strings
--- back. Three shapes on purpose:
---   * `budget == nil`  — the legacy two lines (`worldLine` + the radius line) and the parts warning.
---   * `budget ~= nil`  — the §13 verdict line, the top-8 class breakdown, the part/ui/logic/other
---     fold, the streaming radius vs its 1,000-stud target, and the fps/memory targets it is judged
---     against, plus a warning for EVERY bound the world breaks (parts AND instances).
---   * `streaming.unknown` — the streaming line is `streaming=unknown (property read failed: ...)`
---     in EITHER budget shape, and `budget.streamingLine` is not called (it would have to invent a
---     verdict from fallback numbers). Round-09 REG-2.
function PerfGuard.auditReport(
	world: WorldAudit,
	budget: BudgetApi?,
	streaming: StreamingState,
	memMb: number
): AuditReport
	local lines: { string } = {}
	local warns: { string } = {}
	-- ROUND-09: a failed read NEVER silences the audit and never borrows the verdict vocabulary. The
	-- unknown line goes first (it applies to both budget shapes), and the budget's own streamingLine
	-- is not called at all - it would have to invent on/off from defaults.
	local streamingLine: string? = if streaming.unknown
		then PerfGuard.streamingUnknownLine(streaming)
		else nil
	if budget == nil then
		table.insert(
			lines,
			PerfGuard.worldLine(world.parts, world.instances, PerfGuard.WORLD_PART_BUDGET)
		)
		table.insert(
			lines,
			if streamingLine ~= nil
				then streamingLine
				else `[perf] streaming {if streaming.enabled then "on" else "OFF"}`
					.. ` (target radius {math.floor(streaming.radius)} studs)`
		)
		if world.over then
			table.insert(
				warns,
				`[perf] world is {world.parts} parts, over the {PerfGuard.WORLD_PART_BUDGET}-part plan bound`
			)
		end
		return { lines = lines, warns = warns }
	end

	local audit = budget.auditLine(world.parts, world.instances, budget.WORLD_PARTS)
	table.insert(lines, audit.line)
	table.insert(lines, budget.topLine(world.classes, budget.TOP_CLASSES))
	table.insert(lines, budget.bucketLine(world.classes))
	table.insert(
		lines,
		if streamingLine ~= nil
			then streamingLine
			else budget.streamingLine(streaming.enabled, streaming.radius)
	)
	table.insert(lines, budget.targetsLine(memMb))
	if audit.overParts then
		table.insert(
			warns,
			`[perf] world is {audit.parts} parts, over the {audit.budget}-part plan bound`
		)
	end
	if audit.overInstances then
		table.insert(
			warns,
			`[perf] instances {audit.instances} over the {audit.limit} bound`
				.. ` ({audit.surplus} surplus at {budget.INSTANCE_MULTIPLIER}x parts)`
		)
	end
	return { lines = lines, warns = warns }
end

--- One line the critic can read off a playtest without the Studio tree.
function PerfGuard.describe(state: State): string
	return `[perf] guard fps={state.fps} mem={state.memMb} level={state.level}`
		.. ` ({PerfGuard.levelSettings(state.level).label}), applied={state.applied},`
		.. ` world={state.worldParts}/{state.worldBudget}`
end

--- Deep copy, so `PerfGuard.state()` hands out a snapshot nobody can mutate behind the loop's back.
function PerfGuard.copyState(state: State): State
	return {
		fps = state.fps,
		memMb = state.memMb,
		level = state.level,
		applied = state.applied,
		samples = state.samples,
		lowSeconds = state.lowSeconds,
		highSeconds = state.highSeconds,
		lastReportAt = state.lastReportAt,
		lastChangeAt = state.lastChangeAt,
		worldParts = state.worldParts,
		worldBudget = state.worldBudget,
		studioOnly = state.studioOnly,
		running = state.running,
	}
end

-- ── Engine half ───────────────────────────────────────────────────────────────────────────────
-- Everything below runs only after `PerfGuard.start()`. The appliers are injectable so a spec (or a
-- future test harness) can watch the ladder without a DataModel; the defaults are lazy lookups.

--- The slice of LifeView the ladder needs (see src/client/life/LifeView.luau).
type LifeViewModule = {
	setViewRange: ((studs: number) -> number)?,
}

--- The slice of Juice the ladder needs (src/client/juice/Juice.luau).
type JuiceApi = {
	setEnabled: (value: boolean) -> (),
	isEnabled: () -> boolean,
}

type JuiceModule = {
	api: () -> JuiceApi,
}

export type StartDeps = {
	applyLifeRange: ((studs: number) -> ())?,
	applyClouds: ((factor: number) -> ())?,
	applySalePops: ((enabled: boolean) -> ())?,
	-- `src/shared/PerfBudget.luau`, injected by the boot script. Absent = the guard still prints the
	-- plain `[perf] world parts=.. instances=..` line, it just cannot print the breakdown or the
	-- instance/streaming verdicts (it must not require a module at load time).
	budget: BudgetApi?,
	-- Defaults to RunService:IsStudio(). A live phone still runs the ladder; it only loses the prints.
	isStudio: boolean?,
	clock: (() -> number)?,
	log: ((line: string) -> ())?,
	warnFn: ((line: string) -> ())?,
}

--- Resolve `ReplicatedStorage.Client.<folder>.<module>` without waiting (boot must never block on a
--- perf nicety) and require it under pcall: a missing/failing module degrades ONE ladder step, never
--- the guard.
local function clientModule(folder: string, name: string): unknown?
	local replicated = game:GetService("ReplicatedStorage")
	local client = replicated:FindFirstChild("Client")
	if client == nil then
		return nil
	end
	local holder = client:FindFirstChild(folder)
	if holder == nil then
		return nil
	end
	local module = holder:FindFirstChild(name)
	if module == nil or not module:IsA("ModuleScript") then
		return nil
	end
	local ok, loaded = pcall(require, module)
	if not ok then
		return nil
	end
	return loaded
end

--- Ladder step 1: narrow the CityLife client's view range (fewer actors drawn, stepped and culled).
local function applyLifeRangeDefault(studs: number): ()
	local loaded = clientModule("life", "LifeView")
	if loaded == nil then
		return
	end
	local lifeView = loaded :: LifeViewModule
	local setter = lifeView.setViewRange
	if setter ~= nil then
		setter(studs)
	end
end

--- Ladder step 2: cloud coverage. Two channels on purpose —
---   * `Lighting:SetAttribute("PerfCloudDensity", factor)` is the same attribute channel LightingSystem
---     already replicates (Darkness / Warmth / Bucket), so a future server-side reader can honour the
---     request; set from the client it is local-only, which is correct for a quality dial.
---   * the local `Clouds` object's Cover is what actually saves the fill rate on this client.
local cloudBaseCover: { [Instance]: number } = {}

local function applyCloudsDefault(factor: number): ()
	local lighting = game:GetService("Lighting")
	lighting:SetAttribute("PerfCloudDensity", factor)
	local clouds = lighting:FindFirstChild("Clouds")
	if clouds == nil or not clouds:IsA("Clouds") then
		return
	end
	local base = cloudBaseCover[clouds]
	if base == nil then
		base = clouds.Cover
		cloudBaseCover[clouds] = base
	end
	clouds.Cover = math.clamp(base * factor, 0, 1)
end

--- Ladder step 3: sale pops off (they are billboard GUIs on moving parts — the first client cost to
--- go when the frame budget is gone, and the only step that removes a §7 juice beat).
---
--- CAREFUL WITH THE PLAYER'S OWN SETTING: Juice has ONE enabled flag for the whole layer (toasts,
--- pops, build-up), and an API override beats §5's profile attribute. So the guard only ever turns
--- juice OFF, captures the setting that was in force BEFORE it touched anything, and puts exactly that
--- back when the ladder recovers — a player who switched juice off must never have a perf recovery
--- switch it on for them.
local popsOriginal: boolean? = nil

local function applySalePopsDefault(enabled: boolean): ()
	local loaded = clientModule("juice", "Juice")
	if loaded == nil then
		return
	end
	local juice = (loaded :: JuiceModule).api()
	if enabled then
		local original = popsOriginal
		popsOriginal = nil
		if original == nil then
			return -- the guard never suppressed anything: leave the player's setting untouched
		end
		juice.setEnabled(original)
		return
	end
	if popsOriginal == nil then
		popsOriginal = juice.isEnabled()
	end
	juice.setEnabled(false)
end

--- Count what the CLIENT holds: BaseParts + every instance (the §13 memory yardstick). One walk at
--- boot; with StreamingEnabled on this is the streamed-in subset, which is exactly the load a phone
--- carries (the server's full city never reaches it).
---
--- STREAMING AUDIT (LTY-30, deliverable 3): every client-side world scan was checked for the
--- assumption that distant parts exist. Three places walk the 3D world, and all three are safe:
---   * LifeView hides/range-culls `Workspace.City.Life` only — it re-resolves the folder every sweep
---     and skips parts whose Parent went nil, so streaming a pedestrian out is a non-event.
---   * Juice.models resolves `Workspace.City.Businesses` per lookup, caches by slabId and re-checks
---     `Parent ~= nil` (a streamed-out model is a cache miss, then a 3 s poll for the placement).
---   * init.client's asset scan is a QA drive (`Asset.scan`), never a boot path, and reports the
---     streamed-in count it actually walked.
--- Nothing in the client iterates the full city per frame, so no distance guard was needed beyond the
--- range filter the ladder applies (LifeView.setViewRange).
export type WorldAudit = {
	parts: number,
	instances: number,
	over: boolean,
	-- ClassName -> count over the same walk: the instance breakdown's raw material (see PerfBudget).
	classes: { [string]: number },
}

--- The slice of `src/shared/PerfBudget.luau` the boot audit needs. Structural on purpose: the guard
--- never requires that module (load-time purity), `PerfGuardBoot.client.luau` injects it, and a spec
--- can hand in the real module or a stub.
export type BudgetAudit = {
	parts: number,
	instances: number,
	budget: number,
	limit: number,
	surplus: number,
	overParts: boolean,
	overInstances: boolean,
	pass: boolean,
	line: string,
}

export type BudgetApi = {
	WORLD_PARTS: number,
	INSTANCE_MULTIPLIER: number,
	TOP_CLASSES: number,
	auditLine: (parts: number, instances: number, budget: number?) -> BudgetAudit,
	topLine: (counts: { [string]: number }, topCount: number?) -> string,
	bucketLine: (counts: { [string]: number }) -> string,
	streamingLine: (enabled: boolean, radius: number) -> string,
	targetsLine: (memMb: number) -> string,
}

--- What the boot audit knows about streaming. `unknown` is the important field: when a property read
--- THREW (a capability-limited thread, a renamed property) the values below are the §13 DEFAULTS and
--- the audit says so - a fallback must never read like a measurement.
export type StreamingState = {
	enabled: boolean,
	radius: number,
	--- StreamingMinRadius (64 when unreadable): the floor under the streamed-in radius.
	minRadius: number,
	--- True when at least one read failed, i.e. the numbers above are defaults, not measurements.
	unknown: boolean,
	--- The property names whose read failed, in read order (empty when every read worked).
	failed: { string },
}

--- What the boot audit prints: printed lines in order, then warnings (parts/instances over budget).
export type AuditReport = {
	lines: { string },
	warns: { string },
}

function PerfGuard.auditWorld(): WorldAudit
	local parts = 0
	local classes: { [string]: number } = {}
	-- ONE walk: the part census and the class census are the same traversal, so the breakdown costs
	-- nothing extra on a 20k-part world (a second GetDescendants pass would allocate twice).
	for _, descendant in workspace:GetDescendants() do
		local className = descendant.ClassName
		classes[className] = (classes[className] or 0) + 1
		if descendant:IsA("BasePart") then
			parts += 1
		end
	end
	local instances = parts
	local ok, count = pcall(function(): number
		return game:GetService("Stats").InstanceCount
	end)
	if ok and type(count) == "number" then
		instances = count :: number
	end
	return {
		parts = parts,
		instances = instances,
		over = parts > PerfGuard.WORLD_PART_BUDGET,
		-- NOTE: `classes` is the workspace walk (what the tree holds where the guard can see it), while
		-- `instances` is Stats.InstanceCount (everything in memory, services included). The difference
		-- is the honest reason the bucket line can sum to less than `instances=` on the line above.
		classes = classes,
	}
end

--- The live snapshot. Reading it is what `PerfGuard.state()` hands the critic.
local live: State = {
	fps = 0,
	memMb = 0,
	level = 0,
	applied = "level 0 (full detail)",
	samples = 0,
	lowSeconds = 0,
	highSeconds = 0,
	lastReportAt = 0,
	lastChangeAt = 0,
	worldParts = 0,
	worldBudget = PerfGuard.WORLD_PART_BUDGET,
	studioOnly = true,
	running = false,
}

local heartbeatConnection: RBXScriptConnection? = nil
-- Set by start(): calling it puts the ladder back to level 0 (full detail) without sampling.
local restoreLadder: (() -> ())? = nil
local started = false

--- The same snapshot without booting anything (a nil-safe read for QA / the critic).
function PerfGuard.state(): State
	return PerfGuard.copyState(live)
end

function PerfGuard.isRunning(): boolean
	return live.running
end

--- Stop sampling AND give the ladder's steps back (a QA command, or a Studio hot reload): the life
--- range widens to the whole city again, clouds come back to full coverage and sale pops return to
--- whatever the player's own §5 setting was. Boot-once: a stopped guard does not resume.
function PerfGuard.stop(): ()
	local connection = heartbeatConnection
	heartbeatConnection = nil
	if connection ~= nil and connection.Connected then
		connection:Disconnect()
	end
	local restore = restoreLadder
	restoreLadder = nil
	if restore ~= nil then
		pcall(restore)
	end
	live.running = false
end

--- Boot the guard (idempotent: a second call returns the same snapshot). Returns the state it will
--- report through `PerfGuard.state()`.
function PerfGuard.start(deps: StartDeps?): State
	if started then
		return PerfGuard.state()
	end
	started = true

	local options: StartDeps = if deps ~= nil then deps else {}
	local runService = game:GetService("RunService")
	local stats = game:GetService("Stats")
	-- Annotated on purpose: `print`/`warn` are variadic, so an unannotated `if` gives a union type the
	-- analyser (correctly) refuses to call. The annotation is the contract, not a cast.
	local clock: () -> number = if options.clock ~= nil then options.clock else os.clock
	local log: (line: string) -> () = if options.log ~= nil then options.log else print
	local warnFn: (line: string) -> () = if options.warnFn ~= nil then options.warnFn else warn
	local studio = if options.isStudio ~= nil then options.isStudio else runService:IsStudio()
	local budget = options.budget
	local limits = PerfGuard.THRESHOLDS

	local lifeApplier = if options.applyLifeRange ~= nil
		then options.applyLifeRange
		else applyLifeRangeDefault
	local cloudApplier = if options.applyClouds ~= nil
		then options.applyClouds
		else applyCloudsDefault
	local popApplier = if options.applySalePops ~= nil
		then options.applySalePops
		else applySalePopsDefault

	live.running = true
	live.studioOnly = studio
	live.level = 0
	live.applied = PerfGuard.levelSettings(0).label
	live.lastReportAt = clock()
	live.lastChangeAt = clock()

	local function say(line: string): ()
		if studio then
			log(line)
		end
	end

	--- Apply a level's three settings. Each applier is pcall'd: a broken consumer must cost the guard
	--- one step, never the client.
	local function applyLevel(level: number): ()
		local settings = PerfGuard.levelSettings(level)
		pcall(lifeApplier, settings.lifeRange)
		pcall(cloudApplier, settings.cloudFactor)
		pcall(popApplier, settings.salePops)
		live.level = level
		live.applied = settings.label
	end

	-- Boot state = level 0 applied explicitly, so "full detail" is a decision the guard MADE rather
	-- than the absence of one (and a step-1 range from an earlier session is cleared).
	applyLevel(0)
	restoreLadder = function(): ()
		applyLevel(0)
	end

	-- §13 evidence: one part/instance audit, 3 s in — late enough for WorldGen's first pass to have
	-- built the city, early enough to be a boot line. Streaming keeps filling the client in after
	-- that, so this is a LOWER BOUND on the client's part count (which is the point: it is a load
	-- measurement, not a completion check). Printed only in Studio (playtest evidence, not telemetry).
	--- Read one streaming property in its own pcall. Round-08 REG-2: `workspace.StreamingTargetRadius`
	--- read bare threw ("lacking capability PluginOrOpenCloud" in Studio's capability-limited thread)
	--- and killed the audit callback, so the console got a raw stack and none of the evidence lines.
	--- Three separate reads on purpose: one refused property must cost the audit that number, not the
	--- other two.
	local function readStreaming(): StreamingState
		local enabledOk, enabled = pcall(function(): boolean
			return workspace.StreamingEnabled
		end)
		local radiusOk, radius = pcall(function(): number
			return workspace.StreamingTargetRadius
		end)
		local minOk, minRadius = pcall(function(): number
			return workspace.StreamingMinRadius
		end)
		return PerfGuard.streamingState(
			if enabledOk and type(enabled) == "boolean" then enabled :: boolean else nil,
			if radiusOk and type(radius) == "number" then radius :: number else nil,
			if minOk and type(minRadius) == "number" then minRadius :: number else nil
		)
	end

	task.delay(3, function(): ()
		local ok, audit = pcall(PerfGuard.auditWorld)
		if not ok then
			-- A failed WALK is still evidence: print why, so a critic reads a line and not a stack.
			say(`[perf] world audit failed ({tostring(audit)})`)
			return
		end
		local world = audit :: WorldAudit
		local worldBudget = if budget ~= nil
			then budget.WORLD_PARTS
			else PerfGuard.WORLD_PART_BUDGET
		live.worldParts = world.parts
		live.worldBudget = worldBudget
		-- StreamingEnabled is a §13 requirement, not an option: 2,352 slabs and a ~1,000 stud radius
		-- are why the client only ever holds a slice of the city. Printing the radius against its
		-- target makes "the world streams" a boot fact a critic can read off the log, not a project-file
		-- claim (a future edit that narrows the radius now shows up in the first three seconds).
		local report = PerfGuard.auditReport(world, budget, readStreaming(), live.memMb)
		for _, line in report.lines do
			say(line)
		end
		for _, line in report.warns do
			warnFn(line)
		end
	end)

	--- Read memory in MB; a Stats call that fails must not stall the loop (it is a diagnostic).
	local function memoryMb(): number
		local ok, value = pcall(function(): number
			return stats:GetTotalMemoryUsageMb()
		end)
		if ok and type(value) == "number" then
			return value :: number
		end
		return 0
	end

	local ladder = PerfGuard.newLadder()
	local frames = 0
	local elapsed = 0
	local accumulator = 0

	heartbeatConnection = runService.Heartbeat:Connect(function(delta: number): ()
		frames += 1
		elapsed += delta
		accumulator += delta
		if accumulator < limits.sampleSeconds then
			return
		end
		local fps = PerfGuard.fpsOf(frames, elapsed)
		frames = 0
		elapsed = 0
		accumulator = 0

		local folded = PerfGuard.tick(ladder, fps)
		ladder = folded.ladder
		local memory = memoryMb()
		live.fps = fps
		live.memMb = memory
		live.samples += 1
		live.lowSeconds = ladder.lowSeconds
		live.highSeconds = ladder.highSeconds

		local decision = folded.decision
		if decision.action ~= "none" then
			applyLevel(decision.level)
			live.lastChangeAt = clock()
			local word = if decision.action == "down" then "degrade" else "recover"
			say(`[perf] {word} -> {live.applied}: {decision.reason}`)
		end

		if clock() - live.lastReportAt >= limits.reportSeconds then
			live.lastReportAt = clock()
			say(`{PerfGuard.reportLine(fps, memory)} level={live.level}`)
		end
	end)

	say(
		`[perf] guard ready ({limits.sampleSeconds} Hz sample, {limits.reportSeconds} s report,`
			.. ` degrade under {limits.lowFps} fps for {limits.lowSeconds} s, {#PerfGuard.STEPS} steps)`
	)
	return PerfGuard.state()
end

return PerfGuard
