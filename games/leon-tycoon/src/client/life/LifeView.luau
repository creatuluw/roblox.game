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
	destroy: () -> (),
}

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
local MAX_DECODE_WARNS = 3

local LifeView = {}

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
		roster = {},
		byKind = { ped = 0, car = 0, bus = 0 },
	}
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

	--- The life layer the server builds: Workspace.City.Life, or Workspace.Life pre-WorldGen.
	local function serverLifeFolder(): Instance?
		local city = workspace:FindFirstChild("City")
		local holder: Instance = if city ~= nil then city else workspace
		return holder:FindFirstChild("Life")
	end

	--- Hide one local copy of a server part. LocalTransparencyModifier is CLIENT-ONLY, so the
	--- server's model is untouched and comes straight back when rendering is handed back.
	local function hidePart(part: BasePart): ()
		if part.Transparency >= 1 then
			return
		end
		hidden[part] = true
		part.LocalTransparencyModifier = 1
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
				part.LocalTransparencyModifier = 0
			end
		end
		table.clear(hidden)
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
		for _, entry in batch.entries do
			if proxies[entry.id] ~= nil then
				local y = proxyY(entry.kind, geometry)
				targets[entry.id] = CFrame.new(entry.x, y, entry.z)
					* CFrame.Angles(0, entry.facing * FACING_RADIANS, 0)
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
		end
	end

	local connection = deps.remote.OnClientEvent:Connect(onMessage)

	local handle = {} :: Handle
	handle.cache = cache
	handle.stats = function(): Stats
		return LifeView.stats(cache)
	end
	handle.destroy = function(): ()
		connection:Disconnect()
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
