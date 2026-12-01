--!strict
-- src/server/systems/CityStore.luau
-- Server singleton for LeonTycoon's shared-city registry (GAME_SPEC §5 "City world-state", R3):
-- who owns which slab, and which business record sits on it.
--
-- Persistence — v1 scope, single-server authority
-- ----------------------------------------------
-- The city document lives in DataStore "LeonTycoonCity_v1" under the key "city":
--   { version = 1, owners = "<encoded ownership map>", updatedAt = <os.time> }
-- Ownership is the only thing the city document has to own. Per GAME_SPEC §5 the business
-- records belong to each player's ProfileStore profile (`businesses: {BusinessRecord}`), so
-- `businessAt` here is an in-memory INDEX rebuilt whenever a player's profile loads
-- (BusinessSystem.restore) — never a second source of truth.
--
-- Writes are coalesced: a mutation calls markDirty(), which schedules one flush 5 s later;
-- the flush replaces the encoded ownership map inside the existing document through
-- UpdateAsync, so a concurrent server's unknown fields survive. UpdateAsync also serializes
-- concurrent mutations of the same key, which is the write half of R1's single-authority rule.
--
-- CROSS-SERVER INVALIDATION IS M2 SCOPE: MemoryStore hot coordination, MessagingService
-- invalidation and lease/auction conflict resolution (R9) are not implemented here. v1 assumes
-- one authoritative server per universe; a second live server would each hold its own cache and
-- last write wins on flush. The `leases` field below is the reserved M2 shape, unused in v1.
--
-- The pure format + ownership rules live in src/shared/CityStoreLogic.luau so Lune can test
-- them (tests/city_store.spec.luau); this module is the engine shell around that logic.

local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local CityStoreLogic = require(Game:WaitForChild("CityStoreLogic"))

local DataSystem = require(script.Parent.DataSystem)

type BusinessRecord = DataSystem.BusinessRecord
type CityState = CityStoreLogic.CityState

-- M2 placeholder: block lease held by a landlord (R9). Nothing reads or writes it in v1.
export type Lease = {
	blockId: string,
	landlordUserId: number,
	-- os.time() the lease expires; auctions extend it.
	expiresAt: number,
}

export type BusinessEntry = {
	slabId: string,
	ownerUserId: number,
	record: BusinessRecord,
}

export type CityStoreModule = {
	init: () -> (),
	claimSlab: (slabId: string, userId: number) -> boolean,
	ownerOf: (slabId: string) -> number?,
	slabIds: () -> { string },
	registerBusiness: (slabId: string, record: BusinessRecord) -> (),
	businessAt: (slabId: string) -> BusinessRecord?,
	allBusinesses: () -> { BusinessEntry },
	clearPlayer: (userId: number, slabs: { string }) -> number,
	markDirty: () -> (),
	flush: () -> (),
	-- M2 stub (R9 leases): always nil in v1.
	leaseOf: (blockId: string) -> Lease?,
}

local STORE_NAME = "LeonTycoonCity_v1"
local DOCUMENT_KEY = "city"
local DOCUMENT_VERSION = 1
-- Coalescing window: many claims inside 5 s cost one DataStore write.
local FLUSH_DELAY_SECONDS = 5
-- DataStore write limits are per minute per key, so a failed flush retries after this.
local RETRY_DELAY_SECONDS = 10

-- The live registry. `state` is the authoritative ownership map; it is never replaced, only
-- mutated, so CityStoreLogic can keep operating on it.
local state: CityState = CityStoreLogic.newState()
-- slabId -> live business record. The record TABLE is the profile's own table (shared by
-- reference), so a settlement that mutates it is visible to the profile and vice versa.
local businesses: { [string]: BusinessRecord? } = {}
-- Reserved for M2 (R9 leases). Deliberately empty and persisted nowhere.
local leases: { [string]: Lease } = {}

local store: DataStore? = nil
local dirty = false
local flushScheduled = false
local inited = false

local flush: () -> ()

--- Write the city document if there is anything to write. UpdateAsync runs the callback against
--- the freshest saved value, so unknown/future fields (M2 leases, digests) are preserved.
function flush()
	if not dirty then
		return
	end
	dirty = false

	local active = store
	if active == nil then
		-- No DataStore in this session (Studio without API access): the registry still works
		-- in memory, it just does not survive a restart.
		return
	end

	local encoded = CityStoreLogic.encodeCity(state)
	local ok, err = pcall(function()
		return active:UpdateAsync(DOCUMENT_KEY, function(old: unknown): { [string]: unknown }
			local document: { [string]: unknown } = {}
			if type(old) == "table" then
				document = table.clone(old :: { [string]: unknown })
			end
			document.version = DOCUMENT_VERSION
			document.owners = encoded
			document.updatedAt = os.time()
			return document
		end)
	end)

	if not ok then
		warn(`[CityStore] flush failed, kept the city dirty: {err}`)
		dirty = true
		task.delay(RETRY_DELAY_SECONDS, flush)
	end
end

--- Schedule one coalesced flush. Repeated calls inside the window collapse into one write.
local function markDirty(): ()
	dirty = true
	if flushScheduled then
		return
	end
	flushScheduled = true
	task.delay(FLUSH_DELAY_SECONDS, function()
		flushScheduled = false
		flush()
	end)
end

--- Read the saved ownership map, or nil when the document is missing/unreadable.
local function readSavedOwners(active: DataStore): string?
	local ok, document = pcall(function()
		return active:GetAsync(DOCUMENT_KEY)
	end)
	if not ok then
		warn(`[CityStore] load failed, starting with an empty city: {document}`)
		return nil
	end
	if type(document) ~= "table" then
		return nil
	end
	local encoded = (document :: { [string]: unknown }).owners
	if type(encoded) ~= "string" then
		return nil
	end
	return encoded
end

--- Load the city once. Idempotent: bootstrap and any sibling that wants the city early may
--- both call it.
local function init(): ()
	if inited then
		return
	end
	inited = true

	local ok, active = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if not ok then
		warn(`[CityStore] no DataStore available this session: {active}`)
		store = nil
	else
		store = active
	end

	local handle = store
	if handle ~= nil then
		local encoded = readSavedOwners(handle)
		if encoded ~= nil then
			state = CityStoreLogic.decodeCity(encoded)
		end
	end

	local indexed = 0
	for _ in businesses do
		indexed += 1
	end
	print(`[CityStore] ready - {CityStoreLogic.ownerCount(state)} claimed slabs, {indexed} indexed`)
end

--- Claim a free slab for `userId`. Returns false when it is already owned (by anyone,
--- including the caller) or when the ids are nonsense.
local function claimSlab(slabId: string, userId: number): boolean
	if not CityStoreLogic.claimInState(state, slabId, userId) then
		return false
	end
	markDirty()
	return true
end

--- Owner of a slab, or nil while it is free.
local function ownerOf(slabId: string): number?
	return CityStoreLogic.ownerInState(state, slabId)
end

--- Claimed slab ids, ascending (deterministic iteration order for diagnostics/sync).
local function slabIds(): { string }
	return CityStoreLogic.slabIds(state)
end

--- Index a business record on its slab. The city document does not store businesses (profiles
--- do, §5), so this is an in-memory registration only — no dirty mark, no DataStore write.
local function registerBusiness(slabId: string, record: BusinessRecord): ()
	businesses[slabId] = record
end

--- The business indexed on a slab, or nil.
local function businessAt(slabId: string): BusinessRecord?
	return businesses[slabId]
end

--- Every indexed business, ascending by slab id. Entries whose slab has no known owner are
--- omitted: settlement needs an owner to credit, and a business on an ownerless slab is a
--- registry disagreement that clearPlayer() sweeps away.
local function allBusinesses(): { BusinessEntry }
	local entries: { BusinessEntry } = {}
	for _, slabId in CityStoreLogic.slabIds(state) do
		local record = businesses[slabId]
		local owner = state.slabOwner[slabId]
		if record ~= nil and owner ~= nil then
			table.insert(entries, { slabId = slabId, ownerUserId = owner, record = record })
		end
	end
	return entries
end

-- The city half of R7's forced-loss event: the surrendered slabs relist (become free), their
-- business indexes are dropped and orphaned indexes are swept. The profile half (cash reset,
-- businesses cleared) belongs to SettlementSystem.
local function clearPlayer(userId: number, slabs: { string }): number
	local released = 0
	for _, slabId in slabs do
		if CityStoreLogic.releaseInState(state, slabId, userId) then
			businesses[slabId] = nil
			released += 1
		end
	end

	local orphans: { string } = {}
	for slabId in businesses do
		if state.slabOwner[slabId] == nil then
			table.insert(orphans, slabId)
		end
	end
	for _, slabId in orphans do
		businesses[slabId] = nil
	end

	if released > 0 then
		markDirty()
	end
	return released
end

--- M2 stub (R9): the lease on a block, or nil. Nothing writes `leases` in v1 — the field exists
--- so the M2 auction system has a documented place to land.
local function leaseOf(blockId: string): Lease?
	return leases[blockId]
end

local CityStore: CityStoreModule = {
	init = init,
	claimSlab = claimSlab,
	ownerOf = ownerOf,
	slabIds = slabIds,
	registerBusiness = registerBusiness,
	businessAt = businessAt,
	allBusinesses = allBusinesses,
	clearPlayer = clearPlayer,
	markDirty = markDirty,
	flush = flush,
	leaseOf = leaseOf,
}

return CityStore
