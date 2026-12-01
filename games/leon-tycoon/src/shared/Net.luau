--!strict
-- src/shared/Net.luau
-- Shared networking spine: remote lookup, per-key rate limiting and argument validation.
--
-- Trust rule (AGENTS.md / GAME_SPEC §13): every server remote handler validates its arguments
-- with Net.check and rate-limits the caller with a Net.limiter BEFORE touching any state.
--
-- Engine-free at load time: no game:GetService() runs until a function is called, so Lune can
-- require this module and unit-test the pure parts (tests/net.spec.luau). The RemoteEvent /
-- RemoteFunction helpers need the engine and are covered by Studio playtests instead.

export type Limiter = {
	allow: (self: Limiter, key: string) -> boolean,
}

type Checks = {
	number: (value: unknown, min: number, max: number) -> boolean,
	int: (value: unknown, min: number, max: number) -> boolean,
	string: (value: unknown, maxLen: number) -> boolean,
	boolean: (value: unknown) -> boolean,
	slabId: (value: unknown) -> boolean,
	archetypeId: (value: unknown) -> boolean,
}

type NetModule = {
	REMOTES_FOLDER: string,
	remote: (name: string) -> RemoteEvent,
	remoteFunction: (name: string) -> RemoteFunction,
	limiter: (capacityPerMinute: number) -> Limiter,
	check: Checks,
}

local REMOTES_FOLDER = "Remotes"
-- How long a client waits for the server to replicate a remote before erroring loudly.
local REMOTE_WAIT_SECONDS = 10
-- Sliding window for the limiter: a rolling minute, not a reset-on-the-minute bucket.
local WINDOW_SECONDS = 60
-- Slab ids are "<block>:<slab>" grid coordinates, e.g. "B12:S34" or "B2:S3".
local SLAB_ID_PATTERN = "^B%d%d?:S%d%d?$"
-- Archetype ids are Catalog keys: alphanumeric, short, e.g. "Bakery".
local ARCHETYPE_ID_PATTERN = "^[%w]+$"
local ARCHETYPE_ID_MAX = 24

local function replicatedStorage(): ReplicatedStorage
	return game:GetService("ReplicatedStorage")
end

local function runService(): RunService
	return game:GetService("RunService")
end

local function assertRemoteName(name: string)
	assert(type(name) == "string" and #name > 0, "[Net] remote name must be a non-empty string")
end

--- The Remotes folder on the server: reused when present, created when missing.
local function ensureRemotesFolder(): Instance
	local root = replicatedStorage()
	local existing = root:FindFirstChild(REMOTES_FOLDER)
	if existing ~= nil then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = REMOTES_FOLDER
	folder.Parent = root
	return folder
end

--- The Remotes folder on a client: it belongs to the server, so wait for it to replicate.
local function awaitRemotesFolder(): Instance
	local root = replicatedStorage()
	local existing = root:FindFirstChild(REMOTES_FOLDER)
	if existing ~= nil then
		return existing
	end
	local folder = root:WaitForChild(REMOTES_FOLDER, REMOTE_WAIT_SECONDS)
	if folder == nil then
		error(
			`[Net] ReplicatedStorage.{REMOTES_FOLDER} did not replicate within {REMOTE_WAIT_SECONDS}s`
		)
	end
	return folder
end

local function assertClassName(instance: Instance, name: string, className: string)
	if instance.ClassName ~= className then
		error(`[Net] {REMOTES_FOLDER}.{name} is a {instance.ClassName}, expected a {className}`)
	end
end

--- Server side: reuse an existing remote or create it under the Remotes folder.
local function getOrCreate(folder: Instance, name: string, className: string): Instance
	local existing = folder:FindFirstChild(name)
	if existing ~= nil then
		assertClassName(existing, name, className)
		return existing
	end
	local created = Instance.new(className)
	created.Name = name
	created.Parent = folder
	return created
end

--- Client side: wait for the server's remote, then verify it is the expected class.
local function awaitRemote(folder: Instance, name: string, className: string): Instance
	local existing = folder:FindFirstChild(name)
	if existing ~= nil then
		assertClassName(existing, name, className)
		return existing
	end
	local found = folder:WaitForChild(name, REMOTE_WAIT_SECONDS)
	if found == nil then
		error(
			`[Net] ReplicatedStorage.{REMOTES_FOLDER}.{name} did not replicate within {REMOTE_WAIT_SECONDS}s`
		)
	end
	assertClassName(found, name, className)
	return found
end

local function resolve(name: string, className: string): Instance
	assertRemoteName(name)
	if runService():IsServer() then
		return getOrCreate(ensureRemotesFolder(), name, className)
	end
	return awaitRemote(awaitRemotesFolder(), name, className)
end

--- Get (server creates) the RemoteEvent `ReplicatedStorage.Remotes.<name>`.
local function remote(name: string): RemoteEvent
	return resolve(name, "RemoteEvent") :: RemoteEvent
end

--- Get (server creates) the RemoteFunction `ReplicatedStorage.Remotes.<name>`.
local function remoteFunction(name: string): RemoteFunction
	return resolve(name, "RemoteFunction") :: RemoteFunction
end

--- A sliding-window limiter keyed by caller (UserId, IP-ish key, ...).
--- `capacityPerMinute` calls are allowed inside any rolling 60 s window per key.
local function limiter(capacityPerMinute: number): Limiter
	local capacity = math.max(1, math.floor(capacityPerMinute))
	-- key -> ascending timestamps (os.clock) of the calls still inside the window
	local hits: { [string]: { number } } = {}

	local self = {} :: Limiter

	function self.allow(_, key: string): boolean
		local now = os.clock()
		local stamps = hits[key]
		if stamps == nil then
			stamps = {}
			hits[key] = stamps
		end
		-- Prune the expired head of the list; timestamps are appended in ascending order.
		while #stamps > 0 and now - stamps[1] >= WINDOW_SECONDS do
			table.remove(stamps, 1)
		end
		if #stamps >= capacity then
			return false
		end
		table.insert(stamps, now)
		return true
	end

	return self
end

--- Finite number inside [min, max] (rejects NaN and infinities by construction).
local function numberInRange(value: unknown, min: number, max: number): boolean
	if type(value) ~= "number" then
		return false
	end
	if value ~= value then
		return false
	end
	return value >= min and value <= max
end

--- Whole number inside [min, max]; 1.5 is rejected even when the range allows it.
local function intInRange(value: unknown, min: number, max: number): boolean
	if type(value) ~= "number" then
		return false
	end
	if value ~= value or value % 1 ~= 0 then
		return false
	end
	return value >= math.ceil(min) and value <= math.floor(max)
end

--- Non-empty string of at most `maxLen` characters (remote strings are never empty).
local function stringWithin(value: unknown, maxLen: number): boolean
	if type(value) ~= "string" then
		return false
	end
	local length = #value
	return length > 0 and length <= maxLen
end

local function isBoolean(value: unknown): boolean
	return type(value) == "boolean"
end

--- Shape check only: slab ids look like "B12:S34" (row/column range is a city-layout concern).
local function isSlabId(value: unknown): boolean
	if type(value) ~= "string" then
		return false
	end
	return string.match(value, SLAB_ID_PATTERN) ~= nil
end

--- Catalog archetype key: non-empty, at most 24 alphanumeric characters.
local function isArchetypeId(value: unknown): boolean
	if type(value) ~= "string" then
		return false
	end
	local length = #value
	if length == 0 or length > ARCHETYPE_ID_MAX then
		return false
	end
	return string.match(value, ARCHETYPE_ID_PATTERN) ~= nil
end

local Check: Checks = {
	number = numberInRange,
	int = intInRange,
	string = stringWithin,
	boolean = isBoolean,
	slabId = isSlabId,
	archetypeId = isArchetypeId,
}

local Net: NetModule = {
	REMOTES_FOLDER = REMOTES_FOLDER,
	remote = remote,
	remoteFunction = remoteFunction,
	limiter = limiter,
	check = Check,
}

return Net
