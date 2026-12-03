--!strict
-- src/shared/PerfBudget.luau
-- §13's technical budget in ONE place, plus the pure helpers that turn a world measurement into a
-- verdict string. Nothing here touches an Instance, a service or the clock, so Lune runs it headless
-- and `tests/perf_budget.spec.luau` pins every number and every format.
--
-- WHY A MODULE AND NOT THREE MAGIC NUMBERS: the §13 budget was previously quoted in prose (the spec),
-- re-derived in a comment in WorldGenPlan.planCapacity ("2,352 slabs x 26 parts"), hard-coded a third
-- time in PerfGuard.WORLD_PART_BUDGET, and demanded of a playtest by hand. Four copies of one number
-- is four chances to drift. This module is the number; the guard reads it and prints the verdict.
--
-- THE INSTANCE MULTIPLIER (the part §13 never wrote down): §13 budgets PARTS, but memory, streaming
-- and Heartbeat cost are paid per INSTANCE. A measured playtest of the current world:
--     19,903 parts  /  83,360 instances  =  4.19 instances per part
-- The structural reason a part is not alone in the tree: every named plate carries a SurfaceGui AND
-- its TextLabel (2 instances per label face), every shop tag a BillboardGui AND its TextLabel, every
-- business a Model, every lamp a PointLight, and the client HUD is a few thousand GuiObjects on top.
-- So "one part, one container, one label, one small extra" — 4 — is the bound the content budget was
-- really written against, and 4.19 means the shipped world sits 4.7% OVER it. That is deliberately a
-- failing verdict rather than a comfortable round-up: the surplus is the number a critic should watch
-- per round, and a bound of 5 would have hidden it. `instanceLimit` is the enforceable form.

local PerfBudget = {}

--- §13 world budget in parts: WorldGenPlan.planCapacity reserves 2,352 slabs x 26 parts (1 plot plate
--- + 1 kerb + a 12-part box fallback ceiling + a 60-part kit ceiling / 5). A pass that builds more
--- than this is a load-time regression, not a taste call.
PerfBudget.WORLD_PARTS = 61152

--- Instance ceiling per part (see the header measurement: 4.19 measured, 4 allowed).
PerfBudget.INSTANCE_MULTIPLIER = 4

--- §13 frame-rate targets: ≥ 55 FPS desktop, ≥ 30 FPS on a 390x844 phone.
PerfBudget.DESKTOP_FPS = 55
PerfBudget.PHONE_FPS = 30

--- §13 memory budget at boot and across three settlement cycles (MB).
PerfBudget.MEMORY_MB = 600

--- §13 / ADR-009 cosmetic crowd caps. LifePlan.LIMITS owns the runtime numbers; this module owns the
--- BUDGET version of them, and the spec asserts the two agree so neither can drift alone.
PerfBudget.LIFE_CAPS = {
	people = 400,
	cars = 120,
	buses = 6,
}

--- §13 StreamingEnabled target radius in studs (2,352 slabs demand streaming).
PerfBudget.STREAMING_RADIUS = 1000

--- Render order of the instance breakdown: parts first (the thing §13 counts), then the two buckets
--- that grow silently (UI, logic), then everything else. Fixed, so two runs print comparable lines.
local BUCKETS: { Bucket } = { "part", "ui", "logic", "other" }
PerfBudget.BUCKETS = BUCKETS

--- Bucket order as a type, so `classifyInstance` cannot return anything off the list.
export type Bucket = "part" | "ui" | "logic" | "other"

export type ClassCounts = { [string]: number }

export type TopClass = {
	class: string,
	count: number,
}

export type Summary = {
	total: number,
	buckets: { [Bucket]: number },
	-- Highest count first, class name ascending on a tie (deterministic for two runs / two specs).
	top: { TopClass },
}

export type Audit = {
	parts: number,
	-- Instances the client actually holds (Stats.InstanceCount), which includes everything below.
	instances: number,
	budget: number,
	limit: number,
	-- instances - limit: positive means over the bound, negative means headroom.
	surplus: number,
	overParts: boolean,
	overInstances: boolean,
	-- Both checks pass. The single boolean a monotonic CI/QA check should read.
	pass: boolean,
	line: string,
}

--- The default number of classes the boot line prints (top 8 is what fits on one console line and
--- still names every bucket that matters: parts, labels, models, GUIs).
PerfBudget.TOP_CLASSES = 8

-- ── Classification ───────────────────────────────────────────────────────────────────────────
-- Explicit sets first, then a suffix/prefix fallback, so a class Roblox adds tomorrow lands in
-- "other" (visible) instead of silently inflating "part" or "ui". The suffix rules are chosen to be
-- unambiguous: nothing outside BaseParts ends in "Part", nothing outside GUIs ends in "Gui"/"Label".

local PART_CLASSES: { [string]: boolean } = {
	Terrain = true,
	PartOperation = true,
	UnionOperation = true,
	IntersectOperation = true,
	Seat = true,
	VehicleSeat = true,
	SpawnLocation = true,
}

local UI_CLASSES: { [string]: boolean } = {
	ScreenGui = true,
	SurfaceGui = true,
	BillboardGui = true,
	Frame = true,
	ScrollingFrame = true,
	ViewportFrame = true,
	CanvasGroup = true,
	TextLabel = true,
	TextButton = true,
	TextBox = true,
	ImageLabel = true,
	ImageButton = true,
}

local LOGIC_CLASSES: { [string]: boolean } = {
	Folder = true,
	Model = true,
	WorldModel = true,
	Configuration = true,
	Humanoid = true,
	Animator = true,
	Animation = true,
	-- NOTE: HumanoidRootPart / any part rig is caught by the "Part" suffix rule below, and a Camera
	-- deliberately stays "other" (it is not tree overhead the content budget can spend).
	Attachment = true,
	Bone = true,
	Motor6D = true,
	Weld = true,
	WeldConstraint = true,
	RigidConstraint = true,
	HingeConstraint = true,
	BallSocketConstraint = true,
	NoCollisionConstraint = true,
	Snap = true,
}

--- Suffix rules per bucket, checked in BUCKETS order (part, ui, logic). `other` deliberately has NO
--- rule — it is the fallback bucket, so nothing is re-bucketed into it — which is why the value type
--- is optional: the loop below skips a bucket without rules instead of iterating nil.
local SUFFIX: { [Bucket]: { string }? } = {
	part = { "Part" },
	ui = { "Gui", "Label", "Button" },
	logic = { "Script", "Value", "Event", "Function" },
}

local function endsWith(value: string, suffix: string): boolean
	return #value >= #suffix and string.sub(value, #value - #suffix + 1) == suffix
end

--- Which bucket an instance class belongs to:
---   part  — geometry §13 counts (BaseParts and Terrain)
---   ui    — GuiObjects + their layers/layouts: the bucket that grows with every panel
---   logic — tree/script/state overhead: folders, models, scripts, values, remotes, joints, Humanoids
---   other — audio, VFX, lighting, decorations, anything the engine adds later
function PerfBudget.classifyInstance(className: string): Bucket
	if PART_CLASSES[className] then
		return "part"
	end
	if UI_CLASSES[className] or string.sub(className, 1, 2) == "UI" then
		return "ui"
	end
	if LOGIC_CLASSES[className] then
		return "logic"
	end
	-- NOTE: `bucket` is annotated, not inferred. Generalized iteration over `{ Bucket }` widens the
	-- literal union to `string`, which then cannot be returned as a `Bucket` (luau-lsp strict).
	for _, bucket: Bucket in BUCKETS do
		local suffixes = SUFFIX[bucket]
		if suffixes ~= nil then
			for _, suffix in suffixes do
				if endsWith(className, suffix) then
					return bucket
				end
			end
		end
	end
	return "other"
end

-- ── Arithmetic ──────────────────────────────────────────────────────────────────────────────

--- The instance ceiling for a part count: parts x INSTANCE_MULTIPLIER, floored at zero (a negative
--- or fractional count is a measurement bug, not a reason to report negative headroom).
function PerfBudget.instanceLimit(parts: number): number
	if parts ~= parts or parts <= 0 then
		return 0
	end
	return math.floor(parts) * PerfBudget.INSTANCE_MULTIPLIER
end

--- `part` as a percentage of `whole`, one decimal. Zero for a zero/negative/NaN whole, so a line can
--- never print "nan%" or "inf%".
function PerfBudget.percent(part: number, whole: number): number
	if whole ~= whole or whole <= 0 or part ~= part then
		return 0
	end
	return math.round(part / whole * 1000) / 10
end

--- Fold a class census into totals + per-bucket sums + a deterministic top-N list. Non-positive
--- counts are ignored (a census never reports a negative instance), and `topCount` is clamped to the
--- number of classes seen.
function PerfBudget.summarise(counts: ClassCounts, topCount: number?): Summary
	local buckets: { [Bucket]: number } = { part = 0, ui = 0, logic = 0, other = 0 }
	local top: { TopClass } = {}
	local total = 0
	for className, count in counts do
		if count > 0 then
			total += count
			-- Annotated: an inferred local widens the union to `string`, which is not a `[Bucket]` key.
			local bucket: Bucket = PerfBudget.classifyInstance(className)
			buckets[bucket] += count
			table.insert(top, { class = className, count = count })
		end
	end
	table.sort(top, function(a, b)
		if a.count ~= b.count then
			return a.count > b.count
		end
		return a.class < b.class
	end)
	local wanted = if topCount ~= nil
		then math.max(0, math.floor(topCount))
		else PerfBudget.TOP_CLASSES
	while #top > wanted do
		table.remove(top)
	end
	return { total = total, buckets = buckets, top = top }
end

--- `[perf] instances top8: Part=19903 TextLabel=14210 ...` — the first line a critic reads when the
--- instance count is suspicious: it names the class that grew.
function PerfBudget.topLine(counts: ClassCounts, topCount: number?): string
	local wanted = if topCount ~= nil
		then math.max(0, math.floor(topCount))
		else PerfBudget.TOP_CLASSES
	local summary = PerfBudget.summarise(counts, wanted)
	local parts: { string } = {}
	for _, entry in summary.top do
		table.insert(parts, `{entry.class}={math.floor(entry.count)}`)
	end
	if #parts == 0 then
		return `[perf] instances top{wanted}: (none)`
	end
	return `[perf] instances top{wanted}: {table.concat(parts, " ")}`
end

--- `[perf] instances by kind: part=19903 (23.9%) ui=... logic=... other=...` — the same census,
--- folded into the four buckets. This is the line that says whether the surplus is geometry, panels
--- or tree overhead.
function PerfBudget.bucketLine(counts: ClassCounts): string
	local summary = PerfBudget.summarise(counts, 0)
	local parts: { string } = {}
	for _, bucket: Bucket in BUCKETS do
		local count = summary.buckets[bucket]
		table.insert(parts, `{bucket}={count} ({PerfBudget.percent(count, summary.total)}%)`)
	end
	return `[perf] instances by kind: {table.concat(parts, " ")}`
end

-- ── Verdicts ───────────────────────────────────────────────────────────────────────────────

--- The §13 world verdict, as numbers plus the one-line print:
---   `[perf] world parts=19903 instances=83360 budget=61152 limit=79612 parts=ok instances=over surplus=3748`
--- `budget` defaults to WORLD_PARTS; `parts` is what the client holds (with streaming on that is the
--- streamed-in subset, a lower bound on the server's city — which is the point: it is a load
--- measurement, not a completion check).
function PerfBudget.auditLine(parts: number, instances: number, budget: number?): Audit
	local cap = if budget ~= nil then budget else PerfBudget.WORLD_PARTS
	local limit = PerfBudget.instanceLimit(parts)
	local overParts = parts > cap
	local overInstances = instances > limit
	local pass = not overParts and not overInstances
	local line = `[perf] world parts={math.floor(parts)} instances={math.floor(instances)}`
		.. ` budget={math.floor(cap)} limit={limit}`
		.. ` parts={if overParts then "over" else "ok"}`
		.. ` instances={if overInstances then "over" else "ok"}`
		.. ` surplus={math.floor(instances) - limit}`
	return {
		parts = parts,
		instances = instances,
		budget = cap,
		limit = limit,
		surplus = math.floor(instances) - limit,
		overParts = overParts,
		overInstances = overInstances,
		pass = pass,
		line = line,
	}
end

--- `[perf] streaming=on radius=1024 target=1000 verdict=ok`. StreamingEnabled is a §13 requirement,
--- not an option, so the verdict reads "off" when it is disabled — the loudest state a boot line can
--- carry without being a warning.
function PerfBudget.streamingLine(enabled: boolean, radius: number): string
	local verdict: string
	if not enabled then
		verdict = "off"
	elseif radius >= PerfBudget.STREAMING_RADIUS then
		verdict = "ok"
	else
		verdict = "short"
	end
	local shown = if radius == radius and radius > 0 then math.floor(radius) else 0
	return `[perf] streaming={if enabled then "on" else "off"} radius={shown}`
		.. ` target={PerfBudget.STREAMING_RADIUS} verdict={verdict}`
end

--- Memory verdict for a reading in MB: "unknown" when nothing could be read (Stats failures are
--- diagnostics, not crashes), "ok" inside the budget, "over" above it.
function PerfBudget.memoryVerdict(memMb: number): string
	if memMb ~= memMb or memMb <= 0 then
		return "unknown"
	end
	if memMb > PerfBudget.MEMORY_MB then
		return "over"
	end
	return "ok"
end

--- The §13 frame-rate target for a device class. Anything that is not explicitly "phone" gets the
--- desktop target (a TV / console is held to the higher bar).
function PerfBudget.fpsTarget(device: string): number
	if device == "phone" then
		return PerfBudget.PHONE_FPS
	end
	return PerfBudget.DESKTOP_FPS
end

--- `[perf] targets desktop>=55 fps phone>=30 fps mem<=600 MB (boot mem=412 MB ok)` — printed once at
--- boot so a playtest log states the bar it is being judged against.
function PerfBudget.targetsLine(memMb: number): string
	local shown = if memMb == memMb and memMb > 0 then math.floor(memMb + 0.5) else 0
	local reading = if shown > 0 then `{shown} MB` else "no reading"
	return `[perf] targets desktop>={PerfBudget.fpsTarget("desktop")} fps`
		.. ` phone>={PerfBudget.fpsTarget("phone")} fps mem<={PerfBudget.MEMORY_MB} MB`
		.. ` (boot mem={reading} {PerfBudget.memoryVerdict(memMb)})`
end

return PerfBudget
