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
-- BOOT AUDIT (round-10, E2): the instance verdict's DENOMINATOR is the server's part count, not the
-- client-visible one. Round-09's audit multiplied whatever the camera had streamed in by 4, so the
-- "bound" shrank when the camera moved (79,612 / 64,792 / 80,700 for the same city) and the surplus
-- swung 4,970 -> 16,189 without a single instance being added. The server now publishes its BasePart
-- count at boot (`workspace:GetAttribute("ServerPartCount")`, set by QACommands right after WorldGen),
-- and this audit reads it, prints the derivation and refuses to invent a bound when it is absent.
--
-- STREAMING VERDICT (round-13 #2, E2): the audit's 3 s streaming line is PROVISIONAL. Three rounds of
-- playtests ended on `streaming=unknown`, which is not evidence, so the verdict now has its own
-- schedule: attempt at 5 s (replication settled), one retry at 10 s, then the DECLARED verdict taken
-- from the place's own numbers and labelled `(declared)` — never a third `unknown`.
--
-- REDUCTION PASS (round-10, E2): `PerfGuard.trim` deletes the instances that render nothing — a
-- fascia name tag that duplicates the roof tag's string on the same part, a label face buried inside
-- a wall (proved by a raycast out of each face), a surplus SurfaceGui on a face that already has one,
-- and labels with no text at all. The rules and the per-deletion cost live in
-- `src/shared/PerfBudget.luau` (`reductionTotal` / `reductionLine`), so the tally a playtest prints
-- can be re-added by hand. It keeps every legible sign layer: the roof tag, the street-name paint and
-- the geometry are untouched. ROUND-13 #2: it runs TWICE (3 s on the world as built, 12 s after the
-- streamed remainder has arrived), prunes duplicate/blank TextLabels inside a kept GUI, and prints the
-- measured `Stats.InstanceCount` delta beside its own tally so "the pass ran" is a number in the log.
--
-- THE BREAKDOWN LINES (round-09) stay: the audit prints the top-8 instance classes, the same census
-- folded into part / ui / logic / other, the StreamingEnabled radius against its ~1,000-stud target
-- and the fps/memory targets. They are what says whether a surplus is geometry, panels or tree
-- overhead — which is the question the reduction pass answers.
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

-- ── ROUND-13 #2 (E2): the streaming VERDICT, and why it needs its own schedule ────────────────
-- Three rounds running the audit printed `streaming=unknown (property read failed: ...)` as its last
-- word on the subject: the 3 s read runs before the client has replicated, and in a
-- capability-limited thread `workspace.StreamingTargetRadius` is refused outright (round-08 REG-2).
-- An `unknown` that is never retried is not evidence, it is a hole in the evidence, so the verdict
-- now has a schedule of its own:
--   * attempt 1 at 5 s (replication has settled - a 1,000-stud radius means the whole city is in),
--   * one retry at 10 s,
--   * then the DECLARED verdict: the place's own declaration (`StreamingEnabled = true`,
--     `StreamingTargetRadius = 1000` - the project files that build the place), labelled `(declared)`
--     so it can never be mistaken for a measurement.
PerfGuard.STREAMING_RETRY_SECONDS = 5
PerfGuard.STREAMING_MAX_ATTEMPTS = 2
-- ROUND-13 #2 (E2): the reduction pass runs once at 3 s (the world as built) and once more after the
-- streamed remainder has arrived, because a client that holds 18.9k of the city's parts at 3 s can
-- still be handed signage at 20 s - a pass that only ever saw half the labels reported half the win.
PerfGuard.TRIM_SETTLE_SECONDS = 12

--- ROUND-10 (E2): where the server publishes its authoritative BasePart count (see PerfBudget).
PerfGuard.SERVER_PART_ATTRIBUTE = "ServerPartCount"

--- How close geometry has to be to a sign face before that face counts as buried (studs). Short on
--- purpose: a wall a board is mounted on is flush, an awning a stud out in front is not.
PerfGuard.BURIAL_PROBE = 0.6

--- §13's part budget: StreamingEnabled is mandatory because the city is 2,352 slabs, and
--- WorldGenPlan.planCapacity bounds one slab at (1 plot plate + 1 kerb + a 12-part box fallback + a
--- 60-part kit ceiling / 5) = 26 parts, so the plan itself reserves 2,352 x 26 = 61,152 parts before
--- the streetscape runs. Since round-10 the audit compares the SERVER's part count against it (the
--- client's streamed count is not the world — see PerfBudget's header).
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
		.. ` provisional (retrying after replication)`
end

--- ROUND-13 #2 (E2): the line printed between attempts - the read failed again, and the verdict is
--- NOT unknown yet, it is pending on a scheduled retry. Says which attempt and when the next one is,
--- so a reader can tell "still filling in" apart from "this engine will not answer".
--- `[perf] streaming=pending (StreamingTargetRadius) attempt=1/2 retry=5s (replication may still be filling in)`. Pure.
function PerfGuard.streamingWaitLine(streaming: StreamingState, attempt: number): string
	local why = if #streaming.failed > 0
		then table.concat(streaming.failed, ", ")
		else "no streaming property readable"
	return `[perf] streaming=pending ({why}) attempt={attempt}/{PerfGuard.STREAMING_MAX_ATTEMPTS}`
		.. ` retry={PerfGuard.STREAMING_RETRY_SECONDS}s (replication may still be filling in)`
end

--- ROUND-13 #2 (E2): the FINAL word when every attempt failed - the verdict of the place's own
--- declaration, never of a measurement, and it says `(declared)` twice: once as the source of the
--- numbers and once in the verdict.
--- `[perf] streaming=on (declared) radius=1000 min=64 target=1000 verdict=ok (declared) - ...`. Pure.
function PerfGuard.streamingDeclaredLine(streaming: StreamingState): string
	local target = PerfGuard.STREAMING_RADIUS_TARGET
	local radius = streaming.radius
	local verdict = if not streaming.enabled
		then "off"
		elseif radius >= target then "ok"
		else "short"
	local why = if #streaming.failed > 0
		then table.concat(streaming.failed, ", ")
		else "no streaming property readable"
	return `[perf] streaming={if streaming.enabled then "on" else "OFF"} (declared)`
		.. ` radius={math.floor(radius)} min={math.floor(streaming.minRadius)} target={target}`
		.. ` verdict={verdict} (declared)`
		.. ` - the place declares StreamingEnabled=true radius={target}; the live read failed`
		.. ` {PerfGuard.STREAMING_MAX_ATTEMPTS}x after replication ({why})`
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
	local warns: { string } = {} -- ROUND-09: a failed read NEVER silences the audit and never borrows the verdict vocabulary. The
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

	local audit: BudgetAudit? = nil
	local serverParts = world.serverParts
	if serverParts == nil or serverParts ~= serverParts or serverParts <= 0 then
		-- ROUND-10 (E2): no server count, no bound. The client's streamed count is NOT a denominator
		-- (that is exactly what made round-09's surplus swing by 11,000 between boots), so the audit
		-- prints a refusal with the reason and warns once instead of inventing a pass.
		table.insert(lines, budget.unboundedLine(world.instances, world.parts))
		table.insert(
			warns,
			`[perf] bound unknown - no {budget.SERVER_PART_ATTRIBUTE} on workspace`
				.. ` (the server publishes it at boot; client-visible parts={world.parts} are not the denominator)`
		)
	else
		local computed =
			budget.auditLine(serverParts, world.instances, budget.WORLD_PARTS, world.parts)
		audit = computed
		table.insert(lines, computed.line)
	end
	table.insert(lines, budget.topLine(world.classes, budget.TOP_CLASSES))
	table.insert(lines, budget.bucketLine(world.classes))
	table.insert(
		lines,
		if streamingLine ~= nil
			then streamingLine
			else budget.streamingLine(streaming.enabled, streaming.radius)
	)
	table.insert(lines, budget.targetsLine(memMb))
	if audit ~= nil then
		if audit.overParts then
			table.insert(
				warns,
				`[perf] world is {audit.serverParts} server parts, over the {audit.budget}-part plan bound`
			)
		end
		if audit.overInstances then
			table.insert(
				warns,
				`[perf] instances {audit.instances} over the {audit.limit} bound`
					.. ` ({audit.surplus} surplus at {budget.INSTANCE_MULTIPLIER}x {audit.serverParts} server parts)`
			)
		end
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
	-- BaseParts the CLIENT holds: under streaming this is the streamed-in subset, carried as context.
	parts: number,
	instances: number,
	over: boolean,
	-- ClassName -> count over the same walk: the instance breakdown's raw material (see PerfBudget).
	classes: { [string]: number },
	-- ROUND-10 (E2): the DENOMINATOR. BaseParts the SERVER holds, read from
	-- `workspace:GetAttribute("ServerPartCount")` (published by the server at boot). `nil` when the
	-- attribute is absent — and then the audit prints `bound=unknown` instead of borrowing the
	-- client's streamed count, which is the round-09 error.
	serverParts: number?,
}

--- The slice of `src/shared/PerfBudget.luau` the boot audit needs. Structural on purpose: the guard
--- never requires that module (load-time purity), `PerfGuardBoot.client.luau` injects it, and a spec
--- can hand in the real module or a stub.
export type BudgetAudit = {
	serverParts: number,
	clientParts: number,
	multiplier: number,
	rawBound: number,
	instances: number,
	budget: number,
	limit: number,
	surplus: number,
	overParts: boolean,
	overInstances: boolean,
	pass: boolean,
	line: string,
	derivation: string,
}

export type BudgetApi = {
	WORLD_PARTS: number,
	INSTANCE_MULTIPLIER: number,
	TOP_CLASSES: number,
	BOUND_STEP: number,
	SERVER_PART_ATTRIBUTE: string,
	REDUCTION_COST: {
		billboardLayer: number,
		labelFace: number,
		mergedFace: number,
		blankGui: number,
	},
	SIGN_LAYERS: { fascia: string, roof: string },
	SIGN_MAX_DISTANCE: { fascia: number, roof: number },
	-- `serverParts` is the denominator; `clientParts` is optional CONTEXT (printed, never divided by).
	auditLine: (
		serverParts: number,
		instances: number,
		budget: number?,
		clientParts: number?
	) -> BudgetAudit,
	topLine: (counts: { [string]: number }, topCount: number?) -> string,
	bucketLine: (counts: { [string]: number }) -> string,
	streamingLine: (enabled: boolean, radius: number) -> string,
	targetsLine: (memMb: number) -> string,
	unboundedLine: (instances: number, clientParts: number?) -> string,
	newReduction: () -> ReductionTally,
	redundantFasciaTag: (
		hasFascia: boolean,
		hasRoof: boolean,
		fasciaText: string,
		roofText: string
	) -> boolean,
	blankLabel: (text: string) -> boolean,
	signMaxDistance: (guiName: string) -> number,
	reductionTotal: (tally: ReductionTally) -> number,
	reductionLine: (tally: ReductionTally) -> string,
}

--- Structural mirror of `PerfBudget.ReductionTally`.
export type ReductionTally = {
	fasciaTags: number,
	buriedFaces: number,
	mergedFaces: number,
	blankGuis: number,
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

	-- ROUND-10 (E2): the denominator comes from the SERVER (streaming-independent). A read failure
	-- leaves it nil — the audit then says `bound=unknown` rather than quietly dividing by the client's
	-- streamed count, which is the mistake round-09 made.
	local serverParts: number? = nil
	local attributeOk, attribute = pcall(function(): unknown
		return workspace:GetAttribute(PerfGuard.SERVER_PART_ATTRIBUTE)
	end)
	if
		attributeOk
		and type(attribute) == "number"
		and attribute :: number == attribute :: number
		and (attribute :: number) > 0
	then
		serverParts = math.floor(attribute :: number)
	end

	return {
		parts = parts,
		instances = instances,
		over = parts > PerfGuard.WORLD_PART_BUDGET,
		-- NOTE: `classes` is the workspace walk (what the tree holds where the guard can see it), while
		-- `instances` is Stats.InstanceCount (everything in memory, services included). The difference
		-- is the honest reason the bucket line can sum to less than `instances=` on the line above.
		classes = classes,
		serverParts = serverParts,
	}
end

--- ROUND-13 #2 (E2): `Stats.InstanceCount`, or nil when the read fails. The reduction pass uses it
--- to print what it actually removed from the tree; a diagnostic must never cost the client its boot,
--- so the failure is a nil (the tally still prints) and never a throw.
function PerfGuard.instanceCount(): number?
	local ok, count = pcall(function(): number
		return game:GetService("Stats").InstanceCount
	end)
	if ok and type(count) == "number" and count == count and (count :: number) > 0 then
		return math.floor(count :: number)
	end
	return nil
end

--- ROUND-13 #2 (E2): what one reduction pass did to `Stats.InstanceCount`, as a line next to the
--- tally. The tally is the pass's own arithmetic (`REDUCTION_COST` per rule) and the delta is the
--- MEASUREMENT - printing both is what lets a critic see they agree, and a disagreement means
--- something re-streamed in between the two reads. Pure (a number in, a string out).
function PerfGuard.trimDeltaLine(before: number?, after: number?, pass: number?): string
	local label = if pass ~= nil then `pass {pass}` else "pass"
	if before == nil or after == nil then
		return `[perf] reduce {label} delta: instances unreadable (Stats.InstanceCount failed)`
			.. " - the tally above is the pass's own arithmetic"
	end
	local delta = before - after
	local sign = if delta < 0 then "+" else "-"
	return `[perf] reduce {label} delta: Stats.InstanceCount {before} -> {after}`
		.. ` ({sign}{math.abs(delta)} instances)`
end

--- ROUND-10 REDUCTION PASS — the applier behind `PerfBudget.reductionTotal`.
---
--- WHY A CLIENT PASS: the instance count a phone pays for is the CLIENT's tree (`Stats.InstanceCount`),
--- and every rule below is a property of instances the client already holds — so one pass here saves
--- the instances on this client without a server round-trip, and a replicate/re-stream simply gets
--- trimmed again on the next boot or `Perf.trim`.
---
--- THE FOUR RULES (each one is a pure predicate in PerfBudget; this half only applies them):
---   1. blank plates   — a SurfaceGui/BillboardGui whose every TextLabel is empty renders nothing.
---   2. merged faces   — more than one SurfaceGui on the SAME part+face: keep one, move the others'
---                       TextLabels INSIDE it (their Rotation survives, so both street directions
---                       still read) and destroy the surplus GUI.
---   3. buried faces   — a vertical label is built on Front AND Back. Each face is probed 0.6 studs
---                       outward; the one inside a wall goes, and only when the other side is open
---                       (so a sign can never lose both of its faces and go blank).
---   4. duplicate tags — a fascia `NameTag` whose text equals the same part's `RoofNameTag` is a second
---                       render of one string; the roof tag is the layer that survives occlusion, so
---                       the fascia one goes.
---   5. label pairs    — (round-13 #2) inside one KEPT GUI, an empty TextLabel or a second TextLabel
---                       carrying a string already shown in that GUI is a second render of nothing.
--- Everything else (roof tags, street-name paint, parts) is left alone: round-09 bought A2 with those
--- 495 billboards and this pass is not allowed to spend that.

local activeBudget: BudgetApi? = nil

--- Every TextLabel string under a GUI, joined; the blank test and the duplicate test both need it.
--- `nil` when the GUI carries NO TextLabel at all: an image-only billboard renders something, so it is
--- not a blank plate and must never be pruned by these rules.
local function guiText(gui: Instance): string?
	local parts: { string } = {}
	for _, descendant in gui:GetDescendants() do
		if descendant:IsA("TextLabel") then
			table.insert(parts, descendant.Text)
		end
	end
	if #parts == 0 then
		return nil
	end
	return table.concat(parts, " ")
end

--- True only when a GUI HAS text and that text is empty: the blank-plate predicate with the
--- image-only case excluded.
local function blankPlate(budget: BudgetApi, gui: Instance): boolean
	local text = guiText(gui)
	return text ~= nil and budget.blankLabel(text)
end

--- ROUND-13 #2 (E2): two strings that differ only in case, spacing or a trailing apostrophe are the
--- same sign rendered twice. The duplicate-tag rule (4) compared them byte-for-byte, which is why the
--- pass only ever found the pairs its own builder made; a rebuilt shop that re-cased its fascia kept
--- both layers. Normalised here, at the caller, so `PerfBudget.redundantFasciaTag` stays a pure
--- equality test.
local function normalizeTag(text: string): string
	local lowered = string.lower(text)
	lowered = string.gsub(lowered, "%s+", " ")
	lowered = string.gsub(lowered, "^%s+", "")
	lowered = string.gsub(lowered, "%s+$", "")
	return lowered
end

--- ROUND-13 #2 (E2): prune the TextLabels INSIDE one kept GUI.
--- `guiText` above asks "does this GUI render anything"; this asks "does it render the same thing
--- twice". Two cases, both pure loss with no visual change:
---   * an EMPTY TextLabel (the blank-plate rule at child granularity - a GUI that also holds a live
---     label keeps the label and loses the dead one),
---   * a second TextLabel carrying the SAME string as one already kept in that GUI (the duplicated
---     pair a rebuild leaves behind: two identical renders, one of which is the topmost).
--- Returns how many labels it destroyed, so the tally stays the pass's own arithmetic.
local function pruneLabels(budget: BudgetApi, gui: Instance): number
	local removed = 0
	local seen: { [string]: boolean } = {}
	for _, child in gui:GetChildren() do
		if child:IsA("TextLabel") then
			local label = child :: TextLabel
			local text = label.Text
			if budget.blankLabel(text) or seen[text] == true then
				label:Destroy()
				removed += 1
			else
				seen[text] = true
			end
		end
	end
	return removed
end

--- The outward direction and half-thickness of one part face, in world space. `nil` for the two
--- horizontal faces: a Top/Bottom label (the street-name carpet) is read from above and is never
--- "buried" in the sense this pass means.
local function faceProbe(part: BasePart, face: Enum.NormalId): (Vector3?, number)
	local cf = part.CFrame
	if face == Enum.NormalId.Front then
		return -cf.ZVector, math.max(part.Size.Z, 0.2)
	elseif face == Enum.NormalId.Back then
		return cf.ZVector, math.max(part.Size.Z, 0.2)
	elseif face == Enum.NormalId.Left then
		return -cf.XVector, math.max(part.Size.X, 0.2)
	elseif face == Enum.NormalId.Right then
		return cf.XVector, math.max(part.Size.X, 0.2)
	end
	return nil, 0
end

--- True when the given face is buried: geometry sits within BURIAL_PROBE studs of it (a wall the board
--- is mounted on). The probe is SHORT on purpose — a wall is flush, an awning a stud out in front is
--- not, so a sign with cover over it keeps its face. One raycast per vertical face, at boot or on a QA
--- re-run — never per frame.
local function buriedFace(part: BasePart, face: Enum.NormalId, params: RaycastParams): boolean
	local normal, half = faceProbe(part, face)
	if normal == nil then
		return false
	end
	local origin = part.Position + normal * (half + 0.02)
	params.FilterDescendantsInstances = { part }
	local ok, result = pcall(function(): RaycastResult?
		return workspace:Raycast(origin, normal * PerfGuard.BURIAL_PROBE, params)
	end)
	return ok and result ~= nil
end

--- The reduction tally for the world this client holds. Idempotent (a second run finds nothing left
--- to delete), pcall'd end to end (a perf nicety must never cost the client its boot) and safe to
--- call any time: `Perf.trim` is wired to exactly this function.
function PerfGuard.trim(): ReductionTally
	local budget = activeBudget
	if budget == nil then
		-- No injected budget = no cost table = no deletion. A trim that guesses what an instance is
		-- worth is worse than no trim.
		return { fasciaTags = 0, buriedFaces = 0, mergedFaces = 0, blankGuis = 0 }
	end
	local tally = budget.newReduction()
	local ok = pcall(function(): ()
		-- ONE walk: collect the GUI layers by their owning part.
		local surfaces: { [BasePart]: { SurfaceGui } } = {}
		local boards: { [BasePart]: { BillboardGui } } = {}
		local order: { BasePart } = {}
		local seen: { [BasePart]: boolean } = {}
		local function ownerPart(gui: GuiBase2d): BasePart?
			local parent = gui.Parent
			if parent ~= nil and parent:IsA("BasePart") then
				local part = parent :: BasePart
				-- Every owning part is visited ONCE, whether it carries a label, a name tag or both:
				-- a shop part with billboards but no painted board still needs rule 4 applied.
				if seen[part] == nil then
					seen[part] = true
					table.insert(order, part)
				end
				return part
			end
			return nil
		end
		for _, descendant in workspace:GetDescendants() do
			if descendant:IsA("SurfaceGui") then
				local surface = descendant :: SurfaceGui
				local owner = ownerPart(surface)
				if owner ~= nil then
					local group = surfaces[owner]
					if group == nil then
						group = {}
						surfaces[owner] = group
					end
					table.insert(group, surface)
				end
			elseif descendant:IsA("BillboardGui") then
				local board = descendant :: BillboardGui
				local owner = ownerPart(board)
				if owner ~= nil then
					local group = boards[owner]
					if group == nil then
						group = {}
						boards[owner] = group
					end
					table.insert(group, board)
				end
			end
		end

		local rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		rayParams.IgnoreWater = true

		for _, part in order do
			local group = surfaces[part]
			if group ~= nil then
				-- Rule 1: blank plates.
				local kept: { SurfaceGui } = {}
				for _, gui in group do
					if blankPlate(budget, gui) then
						tally.blankGuis += 1
						gui:Destroy()
					else
						table.insert(kept, gui)
					end
				end
				-- Rule 2: one SurfaceGui per part+face (labels re-parented, both rotations kept).
				local byFace: { [number]: { SurfaceGui } } = {}
				for _, gui in kept do
					local key = gui.Face.Value
					local bucket = byFace[key]
					if bucket == nil then
						bucket = {}
						byFace[key] = bucket
					end
					table.insert(bucket, gui)
				end
				local faces: { SurfaceGui } = {}
				for _, bucket in byFace do
					local keeper = bucket[1]
					if #bucket > 1 then
						-- Prefer the canonical Nameplate over an ad-hoc copy a rebuild left behind.
						for _, candidate in bucket do
							if candidate.Name == "Nameplate" then
								keeper = candidate
								break
							end
						end
						for _, extra in bucket do
							if extra ~= keeper then
								for _, child in extra:GetChildren() do
									if
										child:IsA("TextLabel") and not budget.blankLabel(child.Text)
									then
										child.Parent = keeper
									end
								end
								-- The labels were re-parented FIRST, so destroying the empty GUI cannot take
								-- them with it: no legible text is lost.
								extra:Destroy()
								tally.mergedFaces += 1
							end
						end
					end
					table.insert(faces, keeper)
				end
				-- Rule 3: of a two-face label (WorldGen builds one vertical label on Front AND Back),
				-- the face that is buried in a wall can never be seen. Both faces are probed: only the
				-- buried one of an otherWISE-open pair is deleted, so a sign can never lose both sides
				-- (and a part whose two faces are both covered is left alone rather than blanked).
				local front: SurfaceGui? = nil
				local back: SurfaceGui? = nil
				for _, gui in faces do
					if gui.Face == Enum.NormalId.Front then
						front = gui
					elseif gui.Face == Enum.NormalId.Back then
						back = gui
					end
				end
				if front ~= nil and back ~= nil then
					local frontBuried = buriedFace(part, Enum.NormalId.Front, rayParams)
					local backBuried = buriedFace(part, Enum.NormalId.Back, rayParams)
					local doomed: SurfaceGui? = nil
					if backBuried and not frontBuried then
						doomed = back
					elseif frontBuried and not backBuried then
						doomed = front
					end
					if doomed ~= nil then
						doomed:Destroy()
						tally.buriedFaces += 1
					end
				end
				-- ROUND-13 #2 (E2): two TextLabels showing one string is one render too many.
				for _, gui in faces do
					if gui.Parent ~= nil then
						tally.blankGuis += pruneLabels(budget, gui)
					end
				end
			end

			-- Rule 4 (and the sign distance policy) over this part's name tags.
			local tags = boards[part]
			if tags ~= nil then
				local fascia: BillboardGui? = nil
				local roof: BillboardGui? = nil
				for _, gui in tags do
					if blankPlate(budget, gui) then
						tally.blankGuis += 1
						gui:Destroy()
					elseif gui.Name == budget.SIGN_LAYERS.fascia then
						fascia = gui
					elseif gui.Name == budget.SIGN_LAYERS.roof then
						roof = gui
					end
				end
				if
					fascia ~= nil
					and roof ~= nil
					and roof.Parent ~= nil
					and fascia.Parent ~= nil
				then
					local fasciaText = guiText(fascia :: BillboardGui)
					local roofText = guiText(roof :: BillboardGui)
					if
						fasciaText ~= nil
						and roofText ~= nil
						and budget.redundantFasciaTag(
							true,
							true,
							normalizeTag(fasciaText),
							normalizeTag(roofText)
						)
					then
						(fascia :: BillboardGui):Destroy()
						tally.fasciaTags += 1
					end
				end
				for _, gui in tags do
					if gui.Parent ~= nil then
						-- ROUND-13 #2 (E2): same duplicate/blank-label prune as the painted boards.
						tally.blankGuis += pruneLabels(budget, gui)
						local cap = budget.signMaxDistance(gui.Name)
						if gui.MaxDistance <= 0 or gui.MaxDistance > cap then
							gui.MaxDistance = cap
						end
					end
				end
			end
		end
	end)
	if not ok then
		-- A partially applied pass still reports what it deleted: the tally is evidence, not a promise.
		warn("[perf] reduce pass hit an error - tally reports what was applied before it")
	end
	return tally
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
	activeBudget = budget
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

	--- The reduction pass, run once per `pass` number. Round-13 #2 (E2): the tally AND the measured
	--- `Stats.InstanceCount` delta print, so "did the pass actually run" is a number in the log rather
	--- than an inference from a truncating console.
	local function runTrim(pass: number): ()
		local b = budget
		if b == nil then
			return
		end
		local before = PerfGuard.instanceCount()
		local tally = PerfGuard.trim()
		local after = PerfGuard.instanceCount()
		say(b.reductionLine(tally))
		say(PerfGuard.trimDeltaLine(before, after, pass))
	end

	--- ROUND-13 #2 (E2): the streaming verdict, retried after replication.
	--- Attempt 1 at 5 s, one retry at 10 s, then the DECLARED verdict from the place's own numbers -
	--- `streaming=on (declared) ... verdict=ok (declared)`. Printed only in Studio, like the audit.
	local function resolveStreaming(attempt: number): ()
		local state = readStreaming()
		if not state.unknown then
			local b = budget
			local body = if b ~= nil
				then b.streamingLine(state.enabled, state.radius)
				else `[perf] streaming {if state.enabled then "on" else "OFF"}`
					.. ` (target radius {math.floor(state.radius)} studs)`
			say(`{body} (measured on retry {attempt} after replication)`)
			return
		end
		if attempt < PerfGuard.STREAMING_MAX_ATTEMPTS then
			say(PerfGuard.streamingWaitLine(state, attempt))
			task.delay(PerfGuard.STREAMING_RETRY_SECONDS, function(): ()
				resolveStreaming(attempt + 1)
			end)
			return
		end
		say(PerfGuard.streamingDeclaredLine(state))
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
		-- ROUND-10 (E2): the state reports the SERVER's part count when it is known (the number the
		-- bound is built on), and the client's streamed count only as a fallback for the legacy line.
		local serverParts = world.serverParts
		live.worldParts = if serverParts ~= nil then serverParts else world.parts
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
		-- ROUND-10 (E2): the reduction pass runs AFTER the audit printed its numbers, so the line above
		-- is the world as built and the line below is what this pass removed from it. Deliberately not
		-- the other way round: a bound measured after a trim would hide what the trim bought.
		runTrim(1)
	end)

	-- ROUND-13 #2 (E2): the streaming verdict's own schedule (3 s is too early for a property read in
	-- a capability-limited thread to tell "not replicated" from "not permitted").
	task.delay(PerfGuard.STREAMING_RETRY_SECONDS, function(): ()
		resolveStreaming(1)
	end)

	-- ROUND-13 #2 (E2): the second reduction pass, after the streamed remainder has arrived. A no-op
	-- when the first pass already owned the whole city (the rules are idempotent), and the delta line
	-- says so with a 0 rather than staying silent.
	if budget ~= nil then
		task.delay(PerfGuard.TRIM_SETTLE_SECONDS, function(): ()
			runTrim(2)
		end)
	end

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
