--!strict
-- src/shared/CityStoreLogic.luau
-- Pure, engine-free state maths for LeonTycoon's shared-city registry (GAME_SPEC §5 "City
-- world-state"): which slab belongs to which player, plus the deterministic string the server
-- persists that ownership map as.
--
-- Why this module exists: `src/server/systems/CityStore.luau` is engine code (DataStoreService,
-- task.delay) so Lune cannot load it. Everything that can be decided from plain tables lives
-- here instead, which makes the persistence format and the ownership rules headlessly testable
-- (tests/city_store.spec.luau). No `game:GetService`, no `os`, no `require`.
--
-- Encoding: `slabId:userId` entries sorted by slab id, joined by `;`, e.g.
--   "B11:S11:1001;B12:S34:1002"
-- Sorting makes the string a pure function of the ownership SET, not of insertion order, so two
-- servers that reached the same state write byte-identical documents (and an unchanged city is
-- a no-op diff in the DataStore). `decodeCity` is deliberately forgiving: a single corrupt entry
-- is dropped rather than failing the whole document — the city must still load.

export type CityState = {
	-- slabId -> owning UserId; an absent key means the slab is free.
	slabOwner: { [string]: number },
}

local ENTRY_SEPARATOR = ";"
-- Greedy-free lazy prefix: slab ids contain a colon themselves ("B12:S34"), so the owner is
-- whatever follows the LAST colon, which is what an anchored trailing-digits match finds.
local ENTRY_PATTERN = "^(.-):(%d+)$"

local CityStoreLogic = {}

--- A fresh, empty city state (no slabs claimed).
function CityStoreLogic.newState(): CityState
	return { slabOwner = {} }
end

--- Claimed slab ids in ascending string order: the deterministic iteration order for encoding
--- and for every "list the city" view (a keyed table has no order of its own).
function CityStoreLogic.slabIds(state: CityState): { string }
	local ids: { string } = {}
	for slabId in state.slabOwner do
		table.insert(ids, slabId)
	end
	table.sort(ids)
	return ids
end

--- How many slabs are claimed. Cheap sanity check for load diagnostics.
function CityStoreLogic.ownerCount(state: CityState): number
	local count = 0
	for _ in state.slabOwner do
		count += 1
	end
	return count
end

--- Encode the ownership map as one deterministic string (see the header for the format).
--- An empty city encodes as "" so "nothing claimed" is a single well-defined value.
function CityStoreLogic.encodeCity(state: CityState): string
	local entries: { string } = {}
	for _, slabId in CityStoreLogic.slabIds(state) do
		local owner = state.slabOwner[slabId]
		table.insert(entries, `{slabId}:{owner}`)
	end
	return table.concat(entries, ENTRY_SEPARATOR)
end

--- Decode an encoded ownership map. Malformed entries (empty slab id, non-numeric or
--- non-positive owner) are skipped, never fatal: a half-corrupt document still yields the
--- slabs it can prove. A last-wins duplicate keeps decode/encode idempotent.
function CityStoreLogic.decodeCity(encoded: string): CityState
	local state = CityStoreLogic.newState()
	if encoded == "" then
		return state
	end
	for entry in string.gmatch(encoded, `[^{ENTRY_SEPARATOR}]+`) do
		local slabId, ownerText = string.match(entry, ENTRY_PATTERN)
		if slabId == nil or ownerText == nil or slabId == "" then
			continue
		end
		local owner = tonumber(ownerText)
		if owner == nil or owner < 1 or owner % 1 ~= 0 then
			continue
		end
		state.slabOwner[slabId] = owner
	end
	return state
end

--- Owner of a slab, or nil when it is free.
function CityStoreLogic.ownerInState(state: CityState, slabId: string): number?
	return state.slabOwner[slabId]
end

--- Claim a free slab for `userId`. Returns true when the claim happened, false when the slab is
--- already owned or the arguments are nonsense (empty id, non-positive or fractional user).
--- The single-authority rule from R1 lives here: a claim can only succeed against a free slab,
--- so two racing buyers cannot both write the same slab.
function CityStoreLogic.claimInState(state: CityState, slabId: string, userId: number): boolean
	if slabId == "" or userId < 1 or userId % 1 ~= 0 then
		return false
	end
	if state.slabOwner[slabId] ~= nil then
		return false
	end
	state.slabOwner[slabId] = userId
	return true
end

--- Release a slab, but only for its actual owner (R7 insolvency surrender). Returns true when
--- the slab was released, false when it was free or owned by someone else.
function CityStoreLogic.releaseInState(state: CityState, slabId: string, userId: number): boolean
	if state.slabOwner[slabId] ~= userId then
		return false
	end
	state.slabOwner[slabId] = nil
	return true
end

--- Every slab owned by `userId`, ascending — the input `clearPlayer` expects on surrender.
function CityStoreLogic.slabsOf(state: CityState, userId: number): { string }
	local ids: { string } = {}
	for _, slabId in CityStoreLogic.slabIds(state) do
		if state.slabOwner[slabId] == userId then
			table.insert(ids, slabId)
		end
	end
	return ids
end

return CityStoreLogic
