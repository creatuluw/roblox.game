--!strict
-- src/server/systems/CityStore.luau
-- Server singleton for LeonTycoon's shared-city registry (GAME_SPEC §5 "City world-state", R3):
-- who owns which slab, and which business record sits on it.
--
-- Persistence — v1 scope, single-server authority
-- ----------------------------------------------
-- The city document lives in DataStore "LeonTycoonCity_v1" under the key "city":
--   { version = 1, owners = "<encoded ownership map>", leases = "<encoded block leases>",
--     treasury = <number>, held = "<encoded userId:amount map>", updatedAt = <os.time> }
-- Ownership and the block leases are the durable city state (GAME_SPEC §5). Per §5 the business
-- records belong to each player's ProfileStore profile (`businesses: {BusinessRecord}`), so
-- `businessAt` here is an in-memory INDEX rebuilt whenever a player's profile loads
-- (BusinessSystem.restore) — never a second source of truth. `treasury` is the city ledger's
-- running balance (the R8 sink) and `held` is cash owed to an offline player (landlord rent, an
-- outbid escrow refund) — it is paid out when that player joins (CitySystem/AuctionSystem call
-- claimHeldCash). Auction escrow IN FLIGHT is session-only on purpose (GAME_SPEC §5): the money
-- was already charged, so a restart only loses the auction, never the cash.
--
-- Writes are coalesced: a mutation calls markDirty(), which schedules one flush 5 s later;
-- the flush replaces the encoded ownership map inside the existing document through
-- UpdateAsync, so a concurrent server's unknown fields survive. UpdateAsync also serializes
-- concurrent mutations of the same key, which is the write half of R1's single-authority rule.
--
-- CROSS-SERVER INVALIDATION IS M2 SCOPE: MemoryStore hot coordination, MessagingService
-- invalidation and lease/auction conflict resolution (R9) are not implemented here. v1 assumes
-- one authoritative server per universe; a second live server would each hold its own cache and
-- last write wins on flush.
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

-- M2 (R9): block leases held by landlords. Written by AuctionSystem when an auction settles,
-- persisted in the city document as the §5 shape (`blockId:userId`), read by the R8 rent routing.
export type Lease = CityStoreLogic.Lease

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
	-- R9 block leases (landlord layer): one landlord per block, won at auction.
	leaseOf: (blockId: string) -> Lease?,
	allLeases: () -> CityStoreLogic.Leases,
	setLease: (blockId: string, landlordUserId: number, now: number, price: number) -> Lease?,
	clearLease: (blockId: string, landlordUserId: number?) -> boolean,
	-- R8 city treasury ledger (the unleased-rent sink).
	treasury: () -> CityStoreLogic.Treasury,
	creditTreasury: (day: number, blockId: string, amount: number, source: string) -> number,
	-- Cash owed to a player who was offline when it was earned/refunded (paid out on join).
	holdCash: (userId: number, amount: number) -> number,
	claimHeldCash: (userId: number) -> number,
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
-- blockId -> landlord (R9). Persisted; replaced wholesale on load, mutated by setLease/clearLease.
local leases: CityStoreLogic.Leases = {}
-- The R8 city treasury: balance + a bounded in-memory ring of entries (the balance is persisted).
local treasury: CityStoreLogic.Treasury = CityStoreLogic.newTreasury()
-- userId -> cash owed to a player who was not in this session (landlord rent, escrow refund).
local held: { [number]: number } = {}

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
	local encodedLeases = CityStoreLogic.encodeLeases(leases)
	local encodedHeld = CityStoreLogic.encodeAmounts(held)
	local balance = treasury.balance
	local ok, err = pcall(function()
		return active:UpdateAsync(DOCUMENT_KEY, function(old: unknown): { [string]: unknown }
			local document: { [string]: unknown } = {}
			if type(old) == "table" then
				document = table.clone(old :: { [string]: unknown })
			end
			document.version = DOCUMENT_VERSION
			document.owners = encoded
			document.leases = encodedLeases
			document.treasury = balance
			document.held = encodedHeld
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

--- Read the saved city document, or nil when it is missing/unreadable. Returns the three encoded
--- halves separately so a single unreadable field cannot lose the rest (the city must still load).
type SavedCity = {
	owners: string?,
	leases: string?,
	treasury: number?,
	held: string?,
}

local function readSavedCity(active: DataStore): SavedCity?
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
	local raw = document :: { [string]: unknown }
	local saved: SavedCity = {}
	local owners = raw.owners
	if type(owners) == "string" then
		saved.owners = owners
	end
	local savedLeases = raw.leases
	if type(savedLeases) == "string" then
		saved.leases = savedLeases
	end
	local balance = raw.treasury
	if type(balance) == "number" and balance == balance and balance > 0 then
		saved.treasury = balance
	end
	local savedHeld = raw.held
	if type(savedHeld) == "string" then
		saved.held = savedHeld
	end
	return saved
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
		local saved = readSavedCity(handle)
		if saved ~= nil then
			if saved.owners ~= nil then
				state = CityStoreLogic.decodeCity(saved.owners)
			end
			if saved.leases ~= nil then
				leases = CityStoreLogic.decodeLeases(saved.leases)
			end
			if saved.treasury ~= nil then
				treasury.balance = saved.treasury
			end
			if saved.held ~= nil then
				held = CityStoreLogic.decodeAmounts(saved.held)
			end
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
--
-- BLOCK LEASES ARE DELIBERATELY UNTOUCHED: the R9 lease is a separate contract (a landlord right,
-- not a building), lease terms are permanent in v1 (design/DECISIONS.md) and the same player may
-- hold it across a surrender; taking it away here would silently delete the asset that keeps the
-- landlord layer fair. A lease is only ever replaced by winning a new auction on that block.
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

--- R9 lease read (rent routing, the auction board and diagnostics).
local function leaseOf(blockId: string): Lease?
	return CityStoreLogic.leaseOf(leases, blockId)
end

--- Every lease, as a shallow copy (callers never get the live map to mutate).
local function allLeases(): CityStoreLogic.Leases
	return CityStoreLogic.copyLeases(leases)
end

--- Record the winner of an auction as the block's landlord. Returns nil on nonsense arguments (a
--- forged block id can never create a lease).
local function setLease(blockId: string, landlordUserId: number, now: number, price: number): Lease?
	local lease = CityStoreLogic.setLease(leases, blockId, landlordUserId, now, price)
	if lease ~= nil then
		markDirty()
	end
	return lease
end

--- Drop a block's lease (with `landlordUserId`, only for that landlord).
local function clearLease(blockId: string, landlordUserId: number?): boolean
	local cleared = CityStoreLogic.clearLease(leases, blockId, landlordUserId)
	if cleared then
		markDirty()
	end
	return cleared
end

--- The city treasury ledger (balance + the recent entry ring), for reports and the QA/board sync.
local function treasuryState(): CityStoreLogic.Treasury
	local entries: { CityStoreLogic.TreasuryEntry } = {}
	for _, entry in treasury.entries do
		table.insert(entries, entry)
	end
	return { balance = treasury.balance, entries = entries }
end

--- Credit the R8 treasury sink and return the new balance.
local function creditTreasury(day: number, blockId: string, amount: number, source: string): number
	local balance = CityStoreLogic.treasuryCredit(treasury, {
		day = day,
		blockId = blockId,
		amount = amount,
		source = source,
	})
	if amount > 0 then
		markDirty()
	end
	return balance
end

--- Hold cash for a player who is not in this session (landlord rent, an outbid escrow refund),
--- returning the new held total for that player. Persisted in the city document, paid out on join.
local function holdCash(userId: number, amount: number): number
	if userId < 1 or amount <= 0 then
		return held[userId] or 0
	end
	local total = (held[userId] or 0) + amount
	held[userId] = total
	markDirty()
	return total
end

--- Take (and clear) the cash held for a player. Returns 0 when nothing was owed. The caller credits
--- the profile, so a player joining twice can never be paid twice (the entry is gone after this).
local function claimHeldCash(userId: number): number
	local amount = held[userId]
	if amount == nil or amount <= 0 then
		held[userId] = nil
		return 0
	end
	held[userId] = nil
	markDirty()
	return amount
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
	allLeases = allLeases,
	setLease = setLease,
	clearLease = clearLease,
	treasury = treasuryState,
	creditTreasury = creditTreasury,
	holdCash = holdCash,
	claimHeldCash = claimHeldCash,
}

return CityStore
