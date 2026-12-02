--!strict
-- src/server/systems/DataSystem.luau
-- Per-player profile ownership for LeonTycoon (GAME_SPEC §5): one ProfileStore profile per
-- player, keyed by UserId, with session locking done by ProfileStore itself.
--
-- Verified against the vendored source (Packages/_Index/lm-loleris_profilestore@1.0.3):
--   ProfileStore.New(storeName, template)                  -> store
--   store:StartSessionAsync(key, { Cancel = fn })          -> Profile | nil
--   profile:IsActive() / profile:EndSession() / profile:Save() / profile:AddUserId(userId)
--   profile.Data                                           -> the saved table (writable)
-- NOTE: ProfileStore has no `Release()`; releasing a session is `profile:EndSession()`
-- (the Profile:EndSession() doc comment: "Call after the server has finished working with this
-- profile"). EndSession saves and drops the session lock.
--
-- Engine module: Lune cannot run it, so it has no headless spec — it is verified in Studio.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local STORE_NAME = "LeonTycoonProd_v1"
local TEMPLATE_VERSION = 1
local DEFAULT_WAIT_SECONDS = 10
local WAIT_POLL_SECONDS = 0.1

local PERSISTENCE_WARNING = string.format(
	"[DataSystem] PROFILE PERSISTENCE DISABLED - ProfileStore is not installed under "
		.. "%s.Packages or %s.Packages (wally.toml must list it under [server-dependencies], "
		.. "it installs into ServerPackages/, then run `wally install`). "
		.. "Profiles are kept in memory this session and are NOT saved.",
	"ServerStorage",
	"ReplicatedStorage"
)

export type LedgerLine = {
	day: number,
	revenue: number,
	stock: number,
	wages: number,
	rent: number,
	utilities: number,
	net: number,
}

export type BusinessRecord = {
	slabId: string,
	archetype: string,
	-- 0.5..1.5, multiplied into the archetype's suggested price
	priceMult: number,
	stockAuto: boolean,
	-- 1..3
	quality: number,
	-- Per-instance economics (ADR-002 uniqueness, BusinessLogic.economicsFor): the spot's charm on
	-- gross revenue (x0.950..x1.050) and the building's upkeep quirk on the cost block
	-- (x0.970..x1.030). Derived from (archetype, slabId) at placement, immutable afterwards, and
	-- OPTIONAL on purpose: a record saved before the feature simply has no keys, and every reader
	-- heals it (SettlementLogic.charmFactor / BusinessLogic.economicsOf), so no template version
	-- bump is needed — absence is legal state, not corruption.
	charm: number?,
	upkeepQuirk: number?,
	-- 0..3 per track
	upgrades: { supplier: number, utilities: number, training: number },
	-- 0..archetype.staffSlots
	staff: number,
	manager: boolean,
	-- os.time() the campaign ends
	campaignUntil: number,
	-- consecutive days with net > 0
	streak: number,
	-- consecutive days with net < 0; 3 => the business is "declining"
	decliningDays: number,
	-- last 7 settlements, oldest first
	ledger: { LedgerLine },
}

export type ProfileData = {
	version: number,
	-- at least -softGrace; clamped at settlement
	cash: number,
	-- owned slab ids, e.g. "B12:S34" => true
	slabs: { [string]: true },
	-- at most 10, one per owned slab
	businesses: { BusinessRecord },
	-- claimed permit chain slots
	permits: number,
	-- blockId => last forced-auction os.time()
	forceAuctions: { [string]: number },
	ownedCosmetics: { [string]: true },
	-- slot => itemId
	equipped: { [string]: string },
	flags: { tutorialDone: boolean, advisorDone: boolean },
	settings: { music: boolean, sfx: boolean },
	redeemedCodes: { [string]: true },
	-- city day index of the last settled settlement
	lastSettledDay: number,
}

-- Minimal, verified surface of a ProfileStore session.
type Profile = {
	Data: ProfileData,
	Key: string?,
	IsActive: (self: Profile) -> boolean,
	EndSession: (self: Profile) -> (),
	Save: ((self: Profile) -> ())?,
	AddUserId: (self: Profile, userId: number) -> (),
}

type SessionParams = {
	Cancel: (() -> boolean)?,
	Steal: boolean?,
}

type ProfileStoreHandle = {
	StartSessionAsync: (self: ProfileStoreHandle, key: string, params: SessionParams?) -> Profile?,
}

type ProfileStoreModule = {
	New: (storeName: string, template: { [string]: unknown }) -> ProfileStoreHandle,
}

type DataSystemModule = {
	template: () -> ProfileData,
	init: () -> (),
	get: (player: Player) -> ProfileData?,
	waitReady: (player: Player, timeoutSeconds: number?) -> ProfileData?,
	migrate: (data: ProfileData) -> ProfileData,
}

-- Live sessions, keyed by player. Cleared on PlayerRemoving.
local profiles: { [Player]: Profile } = {}
local store: ProfileStoreHandle? = nil
local inited = false

--- Deep copy of a profile-shaped value, so two players never share a table reference.
local function deepCopy(value: unknown): unknown
	if type(value) ~= "table" then
		return value
	end
	local source = value :: { [string]: unknown }
	local copy: { [string]: unknown } = {}
	for key, item in source do
		copy[key] = deepCopy(item)
	end
	return copy
end

--- A fresh profile for a player who has never saved (GAME_SPEC §5).
--- Cash starts at 500; the +200 signing bonus (§9) is granted at first placement, not here.
local function template(): ProfileData
	return {
		version = TEMPLATE_VERSION,
		cash = 500,
		slabs = {},
		businesses = {},
		permits = 1,
		forceAuctions = {},
		ownedCosmetics = {},
		equipped = {},
		flags = { tutorialDone = false, advisorDone = false },
		settings = { music = true, sfx = true },
		redeemedCodes = {},
		lastSettledDay = 0,
	}
end

--- Typed view of a table-shaped value; nil when it is not a table at all.
local function asTable(value: unknown): { [string]: unknown }?
	if type(value) ~= "table" then
		return nil
	end
	return value :: { [string]: unknown }
end

--- Same, for call sites that already know the value is a table.
local function record(value: unknown): { [string]: unknown }
	local tableValue = asTable(value)
	if tableValue == nil then
		return {}
	end
	return tableValue
end

--- Fill every key the defaults have and the target lacks; existing values always win.
local function fillMissing(target: { [string]: unknown }, defaults: { [string]: unknown })
	for key, defaultValue in defaults do
		local current = target[key]
		if current == nil then
			target[key] = deepCopy(defaultValue)
		else
			local currentTable = asTable(current)
			local defaultTable = asTable(defaultValue)
			if currentTable ~= nil and defaultTable ~= nil then
				fillMissing(currentTable, defaultTable)
			end
		end
	end
end

--- Pure schema migration: keep saved values, add whatever the current template gained.
local function migrate(data: ProfileData): ProfileData
	local mutable = asTable(data)
	if mutable == nil then
		-- A save that is not even a table cannot be migrated: start the player over.
		return template()
	end
	fillMissing(mutable, record(template()))
	mutable.version = TEMPLATE_VERSION
	return data
end

--- Locate the vendored ProfileStore. A wally [server-dependencies] package installs into
--- ServerPackages (normally mapped to ServerStorage.Packages), so both mounts are accepted.
--- Resolved at call time (not via a static require) so this module still loads when the package
--- is missing; see PERSISTENCE_WARNING.
local function findProfileStore(): ModuleScript?
	local containers: { Instance } = { ServerStorage, ReplicatedStorage }
	for _, container in containers do
		local packages = container:FindFirstChild("Packages")
		if packages ~= nil then
			local child = packages:FindFirstChild("ProfileStore")
			if child ~= nil and child:IsA("ModuleScript") then
				return child
			end
		end
	end
	return nil
end

local function resolveProfileStore(): ProfileStoreModule?
	local child = findProfileStore()
	if child == nil then
		return nil
	end
	local loadModule = require :: (ModuleScript) -> unknown
	local ok, module = pcall(loadModule, child)
	if not ok then
		warn(`[DataSystem] ProfileStore failed to load: {module}`)
		return nil
	end
	if type(module) ~= "table" then
		return nil
	end
	return module :: ProfileStoreModule
end

--- Session-only stand-in used when ProfileStore is unavailable (Studio without the package).
--- Same shape as the real session so no call site needs to know the difference.
local function memorySession(key: string): Profile
	local session = {
		Data = deepCopy(template()) :: ProfileData,
		Key = key,
		IsActive = function(_self: Profile): boolean
			return true
		end,
		EndSession = function(_self: Profile)
			-- nothing to release: there is no session lock without ProfileStore
		end,
		Save = function(_self: Profile)
			-- nothing to save: in-memory only
		end,
		AddUserId = function(_self: Profile, _userId: number) end,
	} :: Profile
	return session
end

local function memoryStore(): ProfileStoreHandle
	local sessions: { [string]: Profile } = {}
	return {
		StartSessionAsync = function(_self: ProfileStoreHandle, key: string): Profile?
			local existing = sessions[key]
			if existing ~= nil then
				return existing
			end
			local session = memorySession(key)
			sessions[key] = session
			return session
		end,
	}
end

--- Current profile data, or nil when the session is not loaded (or no longer active).
local function get(player: Player): ProfileData?
	local profile = profiles[player]
	if profile == nil or not profile:IsActive() then
		return nil
	end
	return profile.Data
end

--- Yield until the player's profile is loaded; nil when it never arrives in time.
local function waitReady(player: Player, timeoutSeconds: number?): ProfileData?
	local timeout = timeoutSeconds or DEFAULT_WAIT_SECONDS
	local deadline = os.clock() + math.max(timeout, 0)
	while true do
		local data = get(player)
		if data ~= nil then
			return data
		end
		if os.clock() >= deadline then
			return nil
		end
		task.wait(WAIT_POLL_SECONDS)
	end
end

local function startSession(player: Player)
	local activeStore = store
	if activeStore == nil then
		return
	end

	-- ProfileStore yields forever in Studio when DataStore APIs are disabled, so race
	-- the session against a Studio-only 5s cap; the loser keeps loading in background.
	-- Live servers (not Studio) wait indefinitely - real players must get real profiles.
	local studioCap = RunService:IsStudio()
	local deadline = if studioCap then os.clock() + 5 else nil
	local done = false
	local profile: Profile? = nil
	task.spawn(function()
		profile = activeStore:StartSessionAsync(tostring(player.UserId), {
			Cancel = function(): boolean
				return player.Parent == nil
			end,
		})
		done = true
	end)
	while not done do
		if deadline ~= nil and os.clock() >= deadline then
			break
		end
		if player.Parent == nil then
			return
		end
		task.wait(0.1)
	end

	if not done then
		-- Studio: API access disabled - fall back to an in-memory pseudo-profile so
		-- playtests exercise the full loop (data resets each session).
		if player.Parent then
			warn(`[DataSystem] API unavailable - in-memory profile for {player.Name}`)
			local pseudo = {
				Data = migrate(template()),
				IsActive = function(): boolean
					return player:IsDescendantOf(game)
				end,
				EndSession = function() end,
				AddUserId = function(_self: unknown, _userId: number) end,
			}
			profiles[player] = pseudo
		end
		return
	end

	if profile == nil then
		if player.Parent ~= nil then -- nil also means "the player left while loading"
			warn(
				`[DataSystem] could not start a profile session for {player.Name} ({player.UserId})`
			)
		end
		return
	end
	profile:AddUserId(player.UserId) -- GDPR: associate the DataStore key with the user
	profile.Data = migrate(profile.Data)
	profiles[player] = profile
end

local function onPlayerAdded(player: Player)
	startSession(player)
end

local function onPlayerRemoving(player: Player)
	local profile = profiles[player]
	profiles[player] = nil
	if profile == nil then
		return
	end
	if profile:IsActive() then
		profile:EndSession() -- final save + session lock release
	end
end

--- Wire the store and the player lifecycle. Idempotent: safe to call from several systems.
local function init()
	if inited then
		return
	end
	inited = true

	local module = resolveProfileStore()
	if module == nil then
		warn(PERSISTENCE_WARNING)
		store = memoryStore()
	else
		store = module.New(STORE_NAME, record(template()))
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	-- Systems may init after the first players joined (Studio Play, hot reload).
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
end

local DataSystem: DataSystemModule = {
	template = template,
	init = init,
	get = get,
	waitReady = waitReady,
	migrate = migrate,
}

return DataSystem
