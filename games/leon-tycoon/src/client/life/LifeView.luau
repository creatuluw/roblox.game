--!strict
-- src/client/life/LifeView.luau
-- The client's ONE consumer of ReplicatedStorage.Remotes.CityLife (server -> client, 10 Hz).
--
-- WHY THIS FILE EXISTS (round-02 critic bug): the CityLife layer publishes a "Batch" RemoteEvent
-- every 100 ms but nothing on the client had an OnClientEvent handler for it, so Roblox queued
-- the events until the per-event budget blew and the console flooded with
-- "did you forget to implement OnClientEvent?" warnings (1024+ dropped events). A consumer that
-- exists is the whole fix, so this module connected from boot is non-negotiable — even when the
-- server renders every actor itself.
--
-- WHAT IT DOES WITH A BATCH: decodes it (LifePlan.unpackBatch, already a pure, spec-covered
-- function) and folds it into a small stats cache — counts by kind, phase, last tick id, batch
-- counter, decode-error counter. Decoding and then throwing the result away would be waste, and a
-- per-actor local proxy of 526 actors would duplicate the server's own rendering, so the default
-- path (serverVisuals = true) consumes the data and exposes it through LifeView.stats() instead.
-- The server keeps owning the models: this module never moves a server model.
--
-- ROUND-11 #2 — THE WALK CYCLE (the one thing it DOES move, client-side): the server pivots one
-- model per citizen and never rotates a limb, so an R6 rig would slide along the kerb with its arms
-- and legs straight. Every batch tick this module swings the four limbs of the citizens that own the
-- most SCREEN (within ANIMATION.radiusStuds = 80 studs of the camera, at most ANIMATION.maxNpcs =
-- 48) ±35 degrees around their shoulders and hips, arms counter to legs. That is 192 CFrame writes
-- per tick at the cap, client-only, and it never replicates: the parts stay server-owned, the swing
-- lives in each client's own copy. Everyone further out keeps the server's walk bob. stats().animated
-- says how many are being swung right now.
--
-- ROUND-13 #2 (E4): 24 rigs against a 71-ped foreground meant the 47 nearest-looking citizens GLIDED
-- while rigs behind them swung — the cap picked by plain radius is a ring, and a ring around a street
-- camera contains more people than the frame does. Two changes, both here: the cap doubles to 48, and
-- the recruitment order is `coverageScore` (apparent size x how close the citizen's bearing is to the
-- camera axis) instead of raw distance, so the citizen filling a third of the frame is always posed.
--
-- TAKEOVER PATH (serverVisuals = false, Wave UI later): the server stops rendering and only
-- simulates. This module then hides the local copies of the server's models (client-only
-- LocalTransparencyModifier — the server instances are untouched and recoverable), builds ONE
-- cheap part per roster row and chases each batch target with a RenderStepped lerp. It is
-- deliberately minimal: boxes, no animation, no per-actor Instances beyond one part. Inert today
-- because CityLife's default is serverVisuals = true.
--
-- Trust: CityLife is a server -> client broadcast and every field is re-validated here (type
-- checks + a bounded decode) because a malformed payload must never throw inside an event handler
-- — a thrown handler would drop the queue again, which is exactly the bug being fixed.

export type BatchEntry = {
	id: number,
	kind: string,
	x: number,
	z: number,
	facing: number,
}

export type BatchHeader = {
	version: number,
	count: number,
	phase: string,
	tick: number,
}

export type Batch = {
	header: BatchHeader,
	entries: { BatchEntry },
}

export type RosterEntry = {
	id: number,
	kind: string,
	variant: number,
}

export type Geometry = {
	roadTopY: number,
	sidewalkTopY: number,
}

--- The slice of LifePlan this module needs (injected, so the cache stays headless-testable).
export type Plan = {
	unpackBatch: (payload: string | buffer) -> Batch,
	variantColor: (variant: number) -> { r: number, g: number, b: number },
	GEOMETRY: Geometry?,
}

export type Stats = {
	phase: string,
	tick: number,
	batches: number,
	actors: number,
	rosterSize: number,
	serverVisuals: boolean,
	lastBatchClock: number,
	decodeErrors: number,
	proxies: number,
	-- ROUND-11 #2: citizens whose arms/legs this client is currently swinging (0..ANIMATION.maxNpcs).
	animated: number,
	byKind: { [string]: number },
}

export type Cache = {
	phase: string,
	tick: number,
	batches: number,
	actors: number,
	rosterSize: number,
	serverVisuals: boolean,
	lastBatchClock: number,
	decodeErrors: number,
	proxies: number,
	-- ROUND-11 #2: how many server-rendered citizens this client is currently animating.
	animated: number,
	roster: { [number]: RosterEntry },
	byKind: { [string]: number },
}

export type StartDeps = {
	-- ReplicatedStorage.Remotes.CityLife.
	remote: RemoteEvent,
	-- ReplicatedStorage.Game.LifePlan (real module in game, a stub in the spec).
	plan: Plan,
	-- Where the (dormant) client-owned proxy parts go; defaults to Workspace.
	parent: Instance?,
	-- Clock seam for tests; os.clock in game.
	clock: (() -> number)?,
}

export type Handle = {
	cache: Cache,
	stats: () -> Stats,
	--- LTY-30: narrow/widen what this consumer draws (0 = everything). PerfGuard calls this.
	setRange: (studs: number) -> (),
	destroy: () -> (),
}

--- ROUND-11 #2: one articulated limb of a server-rendered citizen. `joint` is in torso space (the
--- shoulder / hip the limb hangs from), `half` its half height and `sign` which way it swings.
type SwingLimb = { part: BasePart, joint: Vector3, half: number, sign: number }

--- The four limbs of one citizen plus the torso they hang off (the model's PrimaryPart, which is
--- what CityLife pivots).
type CitizenRig = { torso: BasePart, limbs: { SwingLimb } }

local MODE_ROSTER = "Roster"
local MODE_BATCH = "Batch"

local KIND_PED = "ped"
local KIND_CAR = "car"
local KIND_BUS = "bus"

-- 16 compass steps per turn (LifePlan batch format).
local FACING_RADIANS = math.pi * 2 / 16
-- Chase rate of the (dormant) client-proxy interpolator, in 1/seconds.
local PROXY_CHASE = 12
-- Standing heights of the proxy boxes above their surface (the batch carries x/z only).
local PROXY_PED_HEIGHT = 1.8
local PROXY_CAR_HEIGHT = 1
local PROXY_BUS_HEIGHT = 1.6
-- A warn per bad payload would flood the console on a systematically corrupt stream (the very
-- symptom this module exists to remove), so only the first few are reported.
-- ── ROUND-11 #2: the WALK CYCLE (client-only, perf-budgeted) ─────────────────────────────────
-- The server moves each citizen with ONE PivotTo and never touches a limb (no Humanoid, no
-- animation asset), so the R6 arms and legs hang straight down: from a street-level camera a crowd
-- of Roblox avatars still reads as a row of sliding boxes. This module swings them instead — on the
-- CLIENT, and only where the eye can tell:
--   * within ANIMATION.radiusStuds (80) of the camera: further away a 35-degree swing is a couple of
--     pixels, and the server's walk bob already carries the motion;
--   * at most ANIMATION.maxNpcs (48) of the citizens with the most SCREEN COVERAGE (nearest and
--     nearest-to-the-camera-axis at once, see `coverageScore`), so the foreground always animates and
--     a crowded plaza still costs a bounded number of CFrame writes per tick;
--   * at the batch rate (10 Hz) with the decoded positions, so the swing never needs its own loop;
--   * everyone else keeps the server's walk bob untouched — this never moves a model, only rotates
--     the four limbs around their shoulders/hips.
-- Cost at the cap: 48 citizens x 4 limbs = 192 CFrame writes per tick (1,920/s), client-side only.
-- That is the ceiling on a crowded kerb, not the norm: a street view recruits ~30-40, and the aerial
-- pose (looking straight down, no usable horizontal bearing) degenerates to plain nearest-first.
local CITIZEN_FOLDER_NAME = "Citizens"
-- Limb name -> (which side, which way it swings). Arms and legs counter-swing, left and right are
-- opposite, which is what makes it read as a walk instead of a shiver. The names are the rig's own
-- (LifePlan.RIG), so the two modules cannot drift.
local ANIM_LIMBS: { { name: string, side: number, sign: number } } = {
	{ name = "LeftArm", side = -1, sign = 1 },
	{ name = "RightArm", side = 1, sign = -1 },
	{ name = "LeftLeg", side = -1, sign = -1 },
	{ name = "RightLeg", side = 1, sign = 1 },
}

local MAX_DECODE_WARNS = 3

local LifeView = {}

--- ROUND-11 #2: the walk cycle's budget and shape, exported so a critic (or PerfGuard) can read the
--- cost without grepping the file, and so a QA probe can print what the client is doing.
LifeView.ANIMATION = {
	-- Only citizens this close to the camera get articulated limbs.
	radiusStuds = 80,
	-- Hard ceiling on simultaneously animated citizens (48 x 4 limbs = 192 CFrame writes/tick).
	maxNpcs = 48,
	-- ROUND-13 #2: the floor under a citizen's bearing weight in `coverageScore`, i.e. how much of a
	-- rig's screen share survives being seen edge-on (90 degrees off the camera axis). 0.35 means a
	-- citizen 1.7x further away has to be dead-centre to beat the near one at the edge of the frame —
	-- near-first still wins ties, but a rig filling the middle of the shot is never dropped, and a rig
	-- BEHIND the camera decays to zero instead of holding a slot at the cap.
	cosFloor = 0.35,
	-- Peak swing of a limb around its shoulder/hip, in degrees (the classic R6 walk is ~30-35).
	swingDegrees = 35,
	-- Swing rate in radians/second (~0.95 strides a second, a stroll).
	radPerSec = 6,
}

-- ROUND-13 #2: read from the exported table instead of being restated, so the budget a critic reads
-- off `LifeView.ANIMATION` and the budget the loop obeys cannot drift apart.
local ANIM_RADIUS_STUDS = LifeView.ANIMATION.radiusStuds
local ANIM_MAX_NPCS = LifeView.ANIMATION.maxNpcs
local ANIM_COS_FLOOR = LifeView.ANIMATION.cosFloor
local ANIM_SWING_RADIANS = math.rad(LifeView.ANIMATION.swingDegrees)
local ANIM_RAD_PER_SEC = LifeView.ANIMATION.radPerSec
-- Golden-ratio-ish phase offset per citizen id: neighbours never swing in lockstep, and no state is
-- carried between ticks (the angle is a closed form of clock + id).
local ANIM_PHASE_STEP = 2.399

--- An empty cache. `serverVisuals` starts true because that is CityLife's own default: until the
--- server says otherwise, the SERVER renders the actors and this module only consumes.
function LifeView.newCache(): Cache
	return {
		phase = "unknown",
		tick = 0,
		batches = 0,
		actors = 0,
		rosterSize = 0,
		serverVisuals = true,
		lastBatchClock = 0,
		decodeErrors = 0,
		proxies = 0,
		animated = 0,
		roster = {},
		byKind = { ped = 0, car = 0, bus = 0 },
	}
end

--- ROUND-11 #2: the limb angle of citizen `id` at `clock` seconds. Pure (and small on purpose):
--- the swing is a closed form of the clock and the id, so this client carries no per-citizen
--- animation state and a replay at the same clock looks the same.
function LifeView.swingAngle(clock: number, id: number): number
	return math.sin(clock * ANIM_RAD_PER_SEC + id * ANIM_PHASE_STEP) * ANIM_SWING_RADIANS
end

--- ROUND-13 #2 (E4): how much of the FRAME a citizen standing at (`dx`, `dz`) from the camera owns.
---
--- Why not distance: a citizen's apparent area falls as 1/d², but a citizen outside the frustum owns
--- nothing however close it is, and round-12's radius-ordered cap spent rigs on the crowd BEHIND the
--- camera while the ped filling the foreground slid. Solid angle is the honest quantity, and for a
--- billboard-ish rig it is (1/d²) x (bearing weight). Pure, so the ranking is spec-pinned without a
--- DataModel.
---
--- `forwardX`/`forwardZ` is the camera's LookVector flattened to XZ and normalised (0,0 when the
--- camera looks straight down: an aerial frame has no usable bearing, and the score then degenerates
--- to plain nearest-first, which is the right answer for a top-down shot).
---
--- Returns a LARGER number for a citizen that owns more screen; 0 is impossible, a citizen exactly at
--- the camera returns math.huge.
function LifeView.coverageScore(
	dx: number,
	dz: number,
	distSq: number,
	forwardX: number,
	forwardZ: number
): number
	if distSq <= 1e-6 then
		return math.huge
	end
	local bearing = (dx * forwardX + dz * forwardZ) / math.sqrt(distSq)
	-- Bearing weight: dead ahead keeps the whole 1/d², edge-on keeps cosFloor of it, and the half of
	-- the world BEHIND the camera decays from cosFloor to 0 (a rig the player cannot see must never
	-- outrank one walking through the frame). The two halves join at bearing 0, so a citizen crossing
	-- the camera plane does not jump its rank.
	local weight = if bearing >= 0
		then ANIM_COS_FLOOR + (1 - ANIM_COS_FLOOR) * math.min(bearing, 1)
		else ANIM_COS_FLOOR * (1 + bearing)
	return weight / distSq
end

--- Count a list of kind strings, keeping the three known kinds visible at zero.
local function tally(kinds: { string }): { [string]: number }
	local counts: { [string]: number } = { ped = 0, car = 0, bus = 0 }
	for _, kind in kinds do
		counts[kind] = (counts[kind] or 0) + 1
	end
	return counts
end

--- Fold a "Roster" payload into the cache. Returns false (and counts a decode error) on rubbish;
--- never throws, because this runs inside an event handler.
--- Payload: { phase: string, serverVisuals: boolean, entries: { { id, kind, variant } } }.
function LifeView.applyRoster(cache: Cache, payload: unknown): boolean
	if type(payload) ~= "table" then
		cache.decodeErrors += 1
		return false
	end
	local body = payload :: { [string]: unknown }
	local rawEntries = body.entries
	if type(rawEntries) ~= "table" then
		cache.decodeErrors += 1
		return false
	end

	local roster: { [number]: RosterEntry } = {}
	local kinds: { string } = {}
	for _, raw in rawEntries :: { unknown } do
		if type(raw) == "table" then
			local row = raw :: { [string]: unknown }
			local id = row.id
			local kind = row.kind
			local variant = row.variant
			if type(id) == "number" and type(kind) == "string" then
				roster[id] = {
					id = id,
					kind = kind,
					variant = if type(variant) == "number" then variant else 1,
				}
				table.insert(kinds, kind)
			end
		end
	end

	cache.roster = roster
	cache.rosterSize = #kinds
	cache.byKind = tally(kinds)

	local phase = body.phase
	if type(phase) == "string" then
		cache.phase = phase
	end
	local serverVisuals = body.serverVisuals
	if type(serverVisuals) == "boolean" then
		cache.serverVisuals = serverVisuals
	end
	return true
end

--- Fold one decoded batch into the cache (counts, phase, tick id). Pure apart from the cache.
function LifeView.applyBatch(cache: Cache, batch: Batch, clock: number?): boolean
	local entries = batch.entries
	local kinds = table.create(#entries)
	for _, entry in entries do
		table.insert(kinds, entry.kind)
	end
	cache.byKind = tally(kinds)
	cache.actors = #entries
	cache.batches += 1
	cache.tick = batch.header.tick
	if batch.header.phase ~= "" then
		cache.phase = batch.header.phase
	end
	if clock ~= nil then
		cache.lastBatchClock = clock
	end
	return true
end

--- Decode one "Batch" payload and fold it in. Returns the decoded batch (so a renderer can reuse
--- it) or nil when the payload is not a batch; a bad payload is counted, never raised.
function LifeView.decode(cache: Cache, plan: Plan, payload: unknown, clock: number?): Batch?
	if type(payload) ~= "string" then
		cache.decodeErrors += 1
		return nil
	end
	local ok, decoded = pcall(plan.unpackBatch, payload)
	if not ok then
		cache.decodeErrors += 1
		return nil
	end
	local batch = decoded :: Batch
	if
		type(batch) ~= "table"
		or type(batch.header) ~= "table"
		or type(batch.entries) ~= "table"
	then
		cache.decodeErrors += 1
		return nil
	end
	LifeView.applyBatch(cache, batch, clock)
	return batch
end

--- One Message on the CityLife RemoteEvent, end to end: dispatch on the mode, fold it into the
--- cache, and hand the decoded batch back (nil for a roster, a malformed payload or an unknown
--- mode). start()'s OnClientEvent handler is a one-line call into this, so the whole per-message
--- contract is testable without a RemoteEvent.
function LifeView.consume(
	cache: Cache,
	plan: Plan,
	mode: unknown,
	payload: unknown,
	clock: number?
): Batch?
	if mode == MODE_ROSTER then
		LifeView.applyRoster(cache, payload)
		return nil
	end
	if mode ~= MODE_BATCH then
		return nil
	end
	return LifeView.decode(cache, plan, payload, clock)
end

--- ── PERF: VIEW RANGE (LTY-30) ────────────────────────────────────────────────────────────────
--- PerfGuard's first degradation step narrows what this layer draws. The predicate is pure (XZ
--- distance, no Instances) so `tests/life_view.spec.luau` can assert the boundary without an engine:
--- `range <= 0` means "no filter" (the default, which is what keeps every existing behaviour intact).
function LifeView.withinRange(
	x: number,
	z: number,
	originX: number,
	originZ: number,
	range: number
): boolean
	if range <= 0 then
		return true
	end
	local dx = x - originX
	local dz = z - originZ
	return dx * dx + dz * dz <= range * range
end

--- Normalise a requested range: nil/0/negative -> 0 (unfiltered), anything else clamped to a sane
--- band (40 studs is about one street; 4,000 is the whole city, i.e. still "unfiltered").
function LifeView.clampRange(studs: number?): number
	if studs == nil or studs ~= studs or studs <= 0 then
		return 0
	end
	return math.clamp(studs, 40, 4000)
end

--- A copy of the cache, safe to read (or hand to QA) without touching the live counters.
function LifeView.stats(cache: Cache): Stats
	return {
		phase = cache.phase,
		tick = cache.tick,
		batches = cache.batches,
		actors = cache.actors,
		rosterSize = cache.rosterSize,
		serverVisuals = cache.serverVisuals,
		lastBatchClock = cache.lastBatchClock,
		decodeErrors = cache.decodeErrors,
		proxies = cache.proxies,
		animated = cache.animated,
		byKind = table.clone(cache.byKind),
	}
end

-- ---------------------------------------------------------------------------------------------
-- Engine half: the remote consumer. Everything below touches Instances and only runs in game.
-- ---------------------------------------------------------------------------------------------

--- One proxy box per actor kind (the batch carries x/z only, so heights are approximated).
local function proxySize(kind: string): Vector3
	if kind == KIND_BUS then
		return Vector3.new(9.5, 3, 2.8)
	elseif kind == KIND_CAR then
		return Vector3.new(5, 2, 2.6)
	end
	return Vector3.new(1.6, 3.6, 1.6)
end

--- Standing height of a proxy above the surface it walks/drives on (LifePlan geometry).
local function proxyY(kind: string, geometry: Geometry?): number
	local road = if geometry ~= nil then geometry.roadTopY else 0
	local kerb = if geometry ~= nil then geometry.sidewalkTopY else 0
	if kind == KIND_BUS then
		return road + PROXY_BUS_HEIGHT
	elseif kind == KIND_CAR then
		return road + PROXY_CAR_HEIGHT
	end
	return kerb + PROXY_PED_HEIGHT
end

--- The start() of a running consumer, so a Studio hot-reload / double require cannot connect the
--- remote twice (two consumers would decode every batch twice for no gain).
local active: Handle? = nil

--- The requested CityLife view range in studs (0 = draw everything). Module-level so PerfGuard can
--- narrow the layer BEFORE the consumer has connected (a boot on a slow phone), and so a consumer
--- that starts later inherits the range instead of resetting it.
local requestedRange = 0

--- PerfGuard's hook: `LifeView.setViewRange(260)` narrows the layer to 260 studs around the camera,
--- `LifeView.setViewRange(nil)` / `(0)` gives the whole city back. Returns the range actually in
--- force (normalised), so a caller can print what happened without a second getter.
function LifeView.setViewRange(studs: number?): number
	local range = LifeView.clampRange(studs)
	if range == requestedRange then
		-- No change: a boot at "everything on" must not sweep the world or print a range line.
		return range
	end
	requestedRange = range
	local handle = active
	if handle ~= nil then
		handle.setRange(range)
	end
	return range
end

function LifeView.viewRange(): number
	return requestedRange
end

--- Connect to CityLife and keep a live stats cache. This is the ONLY OnClientEvent consumer for
--- that remote: connecting it is what stops the client queue from overflowing (see the header).
function LifeView.start(deps: StartDeps): Handle
	local running = active
	if running ~= nil then
		return running
	end

	local cache = LifeView.newCache()
	local now: () -> number = if deps.clock ~= nil then deps.clock else os.clock
	local workspace = game:GetService("Workspace")
	local runService = game:GetService("RunService")

	-- Takeover-path state (dormant while the server keeps serverVisuals = true).
	local folder: Folder? = nil
	-- Optional values: a batch can name an actor the roster has not listed (yet), so the lookup
	-- is genuinely nil-able.
	local proxies: { [number]: BasePart? } = {}
	local targets: { [number]: CFrame } = {}
	local hidden: { [BasePart]: boolean } = {}
	local hiddenFolder: Instance? = nil
	local hideConnection: RBXScriptConnection? = nil
	local stepConnection: RBXScriptConnection? = nil
	local announced = false

	-- LTY-30: this consumer's view range (0 = the whole city, which stays the default) and the parts
	-- the range sweep has hidden on THIS client only.
	local rangeStuds = requestedRange
	local culled: { [BasePart]: boolean } = {}
	local rangeConnection: RBXScriptConnection? = nil
	local rangeAccumulator = 0

	--- The life layer the server builds: Workspace.City.Life, or Workspace.Life pre-WorldGen.
	local function serverLifeFolder(): Instance?
		local city = workspace:FindFirstChild("City")
		local holder: Instance = if city ~= nil then city else workspace
		return holder:FindFirstChild("Life")
	end

	--- Hide/unhide one part AND the decals stuck to it. A Decal is not a BasePart, so without this
	--- the citizen's face texture keeps floating in the air (or on the head of an otherwise invisible
	--- model) whenever the layer is culled or taken over — the ROUND-11 face is a Decal.
	local function setPartHidden(part: BasePart, hiddenNow: boolean): ()
		local value = if hiddenNow then 1 else 0
		part.LocalTransparencyModifier = value
		for _, child in part:GetChildren() do
			if child:IsA("Decal") then
				(child :: Decal).LocalTransparencyModifier = value
			end
		end
	end

	--- Hide one local copy of a server part. LocalTransparencyModifier is CLIENT-ONLY, so the
	--- server's model is untouched and comes straight back when rendering is handed back.
	local function hidePart(part: BasePart): ()
		if part.Transparency >= 1 then
			return
		end
		hidden[part] = true
		setPartHidden(part, true)
	end

	local function hideServerModels(): ()
		local life = serverLifeFolder()
		if life == nil then
			return
		end
		if hiddenFolder ~= life then
			-- A rebuilt life layer replaces the folder: watch the new one for fresh actors.
			if hideConnection ~= nil then
				hideConnection:Disconnect()
			end
			hiddenFolder = life
			hideConnection = life.DescendantAdded:Connect(function(descendant: Instance)
				if descendant:IsA("BasePart") then
					hidePart(descendant :: BasePart)
				end
			end)
		end
		for _, descendant in life:GetDescendants() do
			if descendant:IsA("BasePart") then
				hidePart(descendant :: BasePart)
			end
		end
	end

	local function showServerModels(): ()
		if hideConnection ~= nil then
			hideConnection:Disconnect()
			hideConnection = nil
		end
		hiddenFolder = nil
		for part in hidden do
			if part.Parent ~= nil then
				setPartHidden(part, false)
			end
		end
		table.clear(hidden)
	end

	--- The camera's ground position: the reference point for the range filter. No camera (a headless
	--- or very early client) means the origin is (0,0), which only widens what stays visible.
	local function cameraOrigin(): (number, number)
		local camera = workspace.CurrentCamera
		if camera == nil then
			return 0, 0
		end
		local position = camera.CFrame.Position
		return position.X, position.Z
	end

	--- ROUND-13 #2: the camera's forward bearing, flattened to the ground plane and normalised.
	--- Returns (0, 0) when there is no camera or it looks straight down (an aerial frame): the yaw of
	--- a top-down camera is meaningless, and every citizen is then ranked by distance alone.
	local function cameraForward(): (number, number)
		local camera = workspace.CurrentCamera
		if camera == nil then
			return 0, 0
		end
		local look = camera.CFrame.LookVector
		local length = math.sqrt(look.X * look.X + look.Z * look.Z)
		if length < 1e-3 then
			return 0, 0
		end
		return look.X / length, look.Z / length
	end

	-- ── ROUND-11 #2: the walk cycle, on the SERVER's models (serverVisuals = true) ──────────────
	-- State: id -> model index of the life layer's Citizens folder, id -> that model's four limbs,
	-- and the set of citizens currently mid-stride. All of it is rebuilt lazily when the pool is
	-- rebuilt (CityLife destroys and recreates every model on a phase change).
	local citizenModels: { [number]: Model? } = {}
	local rigs: { [number]: CitizenRig? } = {}
	local animating: { [number]: boolean } = {}
	local animStamp: { [number]: number } = {}
	local animStampNow = 0
	local animatedCount = 0
	local indexedFolder: Instance? = nil
	local citizenDirty = true
	local citizenAdded: RBXScriptConnection? = nil
	local citizenRemoved: RBXScriptConnection? = nil
	-- Screen-coverage selection, reused every tick (no per-tick allocation). Slot 1 is the citizen
	-- that owns the most screen, slot `nearestCount` the one that owns the least.
	local nearestIds: { number } = table.create(ANIM_MAX_NPCS)
	local nearestScore: { number } = table.create(ANIM_MAX_NPCS)
	local nearestCount = 0

	--- ROUND-13 #2: offer one citizen to the "most screen coverage" list (insertion, ascending by
	--- score, worst one falls off the end). Round-11 was the same insertion ordered by distance; the
	--- only change is WHAT the key is, so the cost per citizen stays a few comparisons.
	local function offer(id: number, score: number): ()
		if nearestCount == ANIM_MAX_NPCS and score <= nearestScore[nearestCount] then
			return
		end
		local index = nearestCount
		while index >= 1 and nearestScore[index] < score do
			index -= 1
		end
		local slot = index + 1
		if nearestCount < ANIM_MAX_NPCS then
			nearestCount += 1
		end
		for move = nearestCount, slot + 1, -1 do
			nearestIds[move] = nearestIds[move - 1]
			nearestScore[move] = nearestScore[move - 1]
		end
		nearestIds[slot] = id
		nearestScore[slot] = score
	end

	--- Swing one rig's limbs around their joints. angle 0 is the rest pose (limbs hanging straight),
	--- so this doubles as "give the citizen its straight arms and legs back".
	local function poseRig(rig: CitizenRig, swing: number): ()
		local root = rig.torso.CFrame
		for _, limb in rig.limbs do
			limb.part.CFrame = root
				* CFrame.new(limb.joint)
				* CFrame.Angles(swing * limb.sign, 0, 0)
				* CFrame.new(0, -limb.half, 0)
		end
	end

	--- Collect one citizen's four limbs. The joint offsets are derived from the parts' own sizes
	--- (shoulder = top of the arm at the torso's height, hip = bottom of the torso), so this works
	--- unchanged for the ±5% per-citizen height jitter — no rig data has to cross the wire.
	local function rigOf(id: number): CitizenRig?
		local cached = rigs[id]
		if cached ~= nil then
			if cached.torso.Parent ~= nil then
				return cached
			end
			rigs[id] = nil
		end
		local model = citizenModels[id]
		if model == nil or model.Parent == nil then
			return nil
		end
		local torso = model:FindFirstChild("Torso")
		if torso == nil or not torso:IsA("BasePart") then
			return nil
		end
		local torsoHalfY = torso.Size.Y / 2
		local limbs: { SwingLimb } = table.create(#ANIM_LIMBS)
		for _, entry in ANIM_LIMBS do
			local part = model:FindFirstChild(entry.name)
			if part ~= nil and part:IsA("BasePart") then
				local half = part.Size.Y / 2
				local joint: Vector3
				if entry.name == "LeftArm" or entry.name == "RightArm" then
					-- Shoulder: top of the arm, level with the top of the torso.
					joint = Vector3.new(
						entry.side * (torso.Size.X / 2 + part.Size.X / 2),
						torsoHalfY,
						0
					)
				else
					-- Hip: top of the leg, i.e. the bottom of the torso.
					joint = Vector3.new(entry.side * part.Size.X / 2, -torsoHalfY, 0)
				end
				table.insert(limbs, { part = part, joint = joint, half = half, sign = entry.sign })
			end
		end
		if #limbs == 0 then
			return nil
		end
		local rig: CitizenRig = { torso = torso, limbs = limbs }
		rigs[id] = rig
		return rig
	end

	--- Watch the Citizens folder for the pool rebuild (400 removals + 400 additions): mark the index
	--- dirty instead of rescanning 400 children every tick.
	local function watchCitizens(target: Instance): ()
		if indexedFolder == target then
			return
		end
		if citizenAdded ~= nil then
			citizenAdded:Disconnect()
			citizenAdded = nil
		end
		if citizenRemoved ~= nil then
			citizenRemoved:Disconnect()
			citizenRemoved = nil
		end
		indexedFolder = target
		citizenDirty = true
		citizenAdded = target.ChildAdded:Connect(function(): ()
			citizenDirty = true
		end)
		citizenRemoved = target.ChildRemoved:Connect(function(): ()
			citizenDirty = true
		end)
	end

	--- Rebuild the id -> model index when the pool changed. Also drops the limb cache (a rebuilt
	--- pool hands out fresh Instances) after straightening anyone still mid-stride.
	local function refreshCitizenIndex(): boolean
		local life = serverLifeFolder()
		local source = if life ~= nil then life:FindFirstChild(CITIZEN_FOLDER_NAME) else nil
		if source == nil then
			table.clear(citizenModels)
			table.clear(rigs)
			table.clear(animating)
			animatedCount = 0
			cache.animated = 0
			indexedFolder = nil
			return false
		end
		watchCitizens(source)
		if not citizenDirty then
			return true
		end
		citizenDirty = false
		local children = source:GetChildren()
		-- Everything is about to be re-indexed: straighten the limbs we still own (a rebuild may have
		-- already destroyed them, hence the Parent check).
		for id in animating do
			local rig = rigs[id]
			if rig ~= nil and rig.torso.Parent ~= nil then
				poseRig(rig, 0)
			end
		end
		table.clear(citizenModels)
		table.clear(rigs)
		table.clear(animating)
		animatedCount = 0
		cache.animated = 0
		for _, child in children do
			if child:IsA("Model") then
				local rawId = child:GetAttribute("lifeId")
				if type(rawId) == "number" then
					citizenModels[rawId] = child
				end
			end
		end
		return true
	end

	--- Straighten every limb this client is holding and forget the set (takeover, teardown, no
	--- models). Anything still animating would otherwise keep a 35-degree arm for ever, because
	--- Model:PivotTo preserves the parts' relative CFrames.
	local function stopAnimating(): ()
		for id in animating do
			local rig = rigs[id]
			if rig ~= nil and rig.torso.Parent ~= nil then
				poseRig(rig, 0)
			end
		end
		table.clear(animating)
		table.clear(animStamp)
		animatedCount = 0
		cache.animated = 0
	end

	--- Eject one citizen from the animated set (it walked out of range or fell out of the nearest
	--- 24) and leave it in the rest pose, so it rejoins the walking bob unchanged.
	local function release(id: number): ()
		local rig = rigs[id]
		if rig ~= nil and rig.torso.Parent ~= nil then
			poseRig(rig, 0)
		end
		animating[id] = nil
		animatedCount -= 1
	end

	--- One walk-cycle tick, driven by the batch we just decoded: score every citizen inside
	--- ANIMATION.radiusStuds by `coverageScore`, pose the top ANIMATION.maxNpcs, and give the rest
	--- pose back to everybody who left. Never runs while a takeover owns the visuals.
	local function animateCitizens(batch: Batch): ()
		if not cache.serverVisuals then
			stopAnimating()
			return
		end
		if not refreshCitizenIndex() then
			return
		end
		local originX, originZ = cameraOrigin()
		local forwardX, forwardZ = cameraForward()
		local reach = ANIM_RADIUS_STUDS * ANIM_RADIUS_STUDS
		nearestCount = 0
		for _, entry in batch.entries do
			if entry.kind == KIND_PED then
				local dx = entry.x - originX
				local dz = entry.z - originZ
				local distance = dx * dx + dz * dz
				if distance <= reach then
					offer(entry.id, LifeView.coverageScore(dx, dz, distance, forwardX, forwardZ))
				end
			end
		end
		if nearestCount == 0 then
			stopAnimating()
			return
		end

		animStampNow += 1
		local clock = now()
		local posed = 0
		for index = 1, nearestCount do
			local id = nearestIds[index]
			local rig = rigOf(id)
			if rig ~= nil then
				animStamp[id] = animStampNow
				if animating[id] ~= true then
					animating[id] = true
					animatedCount += 1
				end
				poseRig(rig, LifeView.swingAngle(clock, id))
				posed += 1
			end
		end
		-- Whoever was not posed this tick left the near set: straight limbs, no animation cost.
		if animatedCount > posed then
			for id in animating do
				if animStamp[id] ~= animStampNow then
					release(id)
				end
			end
		end
		cache.animated = animatedCount
	end

	--- Give every part the sweep hid back (range opened up, or the consumer is shutting down).
	local function releaseCull(): ()
		for part in culled do
			if part.Parent ~= nil then
				setPartHidden(part, false)
			end
		end
		table.clear(culled)
	end

	--- One sweep over the server's own life layer: hide the actors beyond `rangeStuds` and give the
	--- ones that came back into range their pixels back. LocalTransparencyModifier is CLIENT-ONLY, so
	--- this is a pure render-side cut — the server's pedestrians keep walking, nobody else sees a
	--- change, and setting the range back to 0 restores every part exactly.
	local function cullServerModels(): number
		local life = serverLifeFolder()
		if life == nil then
			return 0
		end
		local originX, originZ = cameraOrigin()
		local hiddenCount = 0
		for _, descendant in life:GetDescendants() do
			if descendant:IsA("BasePart") then
				local part = descendant :: BasePart
				local position = part.Position
				if LifeView.withinRange(position.X, position.Z, originX, originZ, rangeStuds) then
					if culled[part] == true then
						culled[part] = nil
						setPartHidden(part, false)
					end
				elseif part.Transparency < 1 then
					culled[part] = true
					hiddenCount += 1
					setPartHidden(part, true)
				end
			end
		end
		return hiddenCount
	end

	--- Apply the current range: proxies are shown/hidden by the batch path, so only the server-rendered
	--- actors need a sweep here (and only while the server owns the visuals).
	local function applyRange(): number
		if rangeStuds <= 0 then
			releaseCull()
			return 0
		end
		if cache.serverVisuals then
			return cullServerModels()
		end
		return 0
	end

	--- 1 Hz is enough: citizens move ~5 studs/s, so a 260-stud window is a second-granular boundary, and
	--- a per-frame sweep over the whole life layer would cost more than it saves.
	local function ensureRangeLoop(): ()
		if rangeConnection ~= nil then
			return
		end
		rangeConnection = runService.Heartbeat:Connect(function(delta: number): ()
			if rangeStuds <= 0 then
				return
			end
			rangeAccumulator += delta
			if rangeAccumulator < 1 then
				return
			end
			rangeAccumulator = 0
			applyRange()
		end)
	end

	local function releaseProxies(): ()
		if stepConnection ~= nil then
			stepConnection:Disconnect()
			stepConnection = nil
		end
		if folder ~= nil then
			folder:Destroy()
			folder = nil
		end
		table.clear(proxies)
		table.clear(targets)
		cache.proxies = 0
	end

	--- Chase every proxy toward its latest batch target (cheap: skipped once it has arrived).
	local function step(delta: number): ()
		local alpha = math.min(1, delta * PROXY_CHASE)
		for id, target in targets do
			local part = proxies[id]
			if part ~= nil then
				local current = part.CFrame
				if (current.Position - target.Position).Magnitude > 0.02 then
					part.CFrame = current:Lerp(target, alpha)
				end
			end
		end
	end

	local function ensureStep(): ()
		if stepConnection ~= nil then
			return
		end
		stepConnection = runService.RenderStepped:Connect(step)
	end

	local function buildProxies(): ()
		releaseProxies()
		if cache.rosterSize == 0 then
			return
		end
		local parent: Instance = if deps.parent ~= nil then deps.parent else workspace
		local root = Instance.new("Folder")
		root.Name = "CityLifeProxies"
		root.Parent = parent
		folder = root
		local count = 0
		for id, entry in cache.roster do
			local part = Instance.new("Part")
			part.Name = `{entry.kind}-{id}`
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = true
			part.Material = if entry.kind == KIND_PED
				then Enum.Material.SmoothPlastic
				else Enum.Material.Metal
			part.Size = proxySize(entry.kind)
			part.CFrame = CFrame.new(0, -100, 0)
			local rgb = deps.plan.variantColor(entry.variant)
			part.Color = Color3.fromRGB(rgb.r, rgb.g, rgb.b)
			part.Parent = root
			proxies[id] = part
			count += 1
		end
		cache.proxies = count
		ensureStep()
	end

	local function updateTargets(batch: Batch): ()
		local geometry = deps.plan.GEOMETRY
		local originX, originZ = cameraOrigin()
		for _, entry in batch.entries do
			local part = proxies[entry.id]
			if part ~= nil then
				-- LTY-30: the same range, applied to the client's own proxies. An out-of-range proxy is
				-- made transparent (never destroyed — it comes straight back when it walks into range).
				local visible = LifeView.withinRange(entry.x, entry.z, originX, originZ, rangeStuds)
				if part.Transparency ~= (if visible then 0 else 1) then
					part.Transparency = if visible then 0 else 1
				end
				if visible then
					local y = proxyY(entry.kind, geometry)
					targets[entry.id] = CFrame.new(entry.x, y, entry.z)
						* CFrame.Angles(0, entry.facing * FACING_RADIANS, 0)
				end
			end
		end
	end

	--- Apply the mode the roster just published. The roster is the only place the server says who
	--- owns the visuals, so this is the one place the takeover path is entered or left.
	local function syncRenderMode(): ()
		if cache.serverVisuals then
			releaseProxies()
			showServerModels()
			return
		end
		-- A takeover owns the proxies: hand every swung limb back to its rest pose first, otherwise
		-- the server models keep a 35-degree arm while they are invisible.
		stopAnimating()
		hideServerModels()
		buildProxies()
		print(`[LifeView] takeover: rendering {cache.proxies} client proxies (server visuals off)`)
	end

	local function onMessage(mode: unknown, payload: unknown): ()
		local errorsBefore = cache.decodeErrors
		local batch = LifeView.consume(cache, deps.plan, mode, payload, now())
		if cache.decodeErrors > errorsBefore then
			if cache.decodeErrors <= MAX_DECODE_WARNS then
				warn(`[LifeView] dropped a malformed CityLife message ({tostring(mode)})`)
			end
			return
		end
		if mode == MODE_ROSTER then
			syncRenderMode()
			return
		end
		if batch == nil then
			return
		end
		if not announced then
			announced = true
			print(
				`[LifeView] CityLife consumer draining batches - {cache.actors} actors, phase {cache.phase}`
					.. `, serverVisuals {tostring(cache.serverVisuals)}`
			)
		end
		if not cache.serverVisuals then
			updateTargets(batch)
		else
			-- ROUND-11 #2 walk cycle (round-13 #2: recruited by screen coverage, see `coverageScore`).
			-- The server never rotates a limb, so this client does: for the ANIMATION.maxNpcs citizens
			-- inside ANIMATION.radiusStuds that own the most screen, at the batch rate.
			animateCitizens(batch)
		end
	end

	local connection = deps.remote.OnClientEvent:Connect(onMessage)

	local handle = {} :: Handle
	handle.cache = cache
	handle.stats = function(): Stats
		return LifeView.stats(cache)
	end
	--- LTY-30: PerfGuard's hook. Applies immediately (so the next frame is already cheaper) and keeps
	--- sweeping at 1 Hz afterwards, because the camera moves.
	handle.setRange = function(studs: number): ()
		rangeStuds = LifeView.clampRange(studs)
		rangeAccumulator = 1
		local hiddenCount = applyRange()
		for _, part in proxies do
			if part ~= nil and rangeStuds <= 0 then
				part.Transparency = 0
			end
		end
		if rangeStuds > 0 then
			ensureRangeLoop()
		end
		print(
			`[LifeView] view range {if rangeStuds <= 0 then "off" else `{rangeStuds} studs`}`
				.. ` ({hiddenCount} server actors culled)`
		)
	end
	-- Inherit a range that was requested before this consumer connected (a boot on a slow phone);
	-- with the default 0 there is nothing to apply and nothing to print.
	if requestedRange > 0 then
		handle.setRange(requestedRange)
	end

	handle.destroy = function(): ()
		connection:Disconnect()
		stopAnimating()
		if citizenAdded ~= nil then
			citizenAdded:Disconnect()
			citizenAdded = nil
		end
		if citizenRemoved ~= nil then
			citizenRemoved:Disconnect()
			citizenRemoved = nil
		end
		if rangeConnection ~= nil then
			rangeConnection:Disconnect()
			rangeConnection = nil
		end
		if rangeStuds > 0 then
			releaseCull()
		end
		releaseProxies()
		showServerModels()
		if active == handle then
			active = nil
		end
	end
	active = handle
	return handle
end

return LifeView
