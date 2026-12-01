--!strict
-- src/server/systems/CitySystem.luau
-- Slab purchase + ownership for the shared city (GAME_SPEC §4 CitySystem, R1/R3/R15).
--
-- Owns: the CityBuySlabRequest remote, slab pricing (via the pure CityLogic) and the
-- per-player CitySync snapshot of owned slabs. Ownership itself lives in CityStore; the
-- player's own list lives in his profile (`slabs: {[slabId]: true}`, §5) — both must agree,
-- so a purchase writes both and a join heals the registry from the profile.
--
-- Trust boundary (R15 / AGENTS.md): the client sends exactly one slab id. Everything else —
-- price, ownership, cash — is server state. Order of checks is cheapest first, so a forged id
-- costs no profile read and a flooded client costs no work past the limiter.
--
-- Remotes:
--   CityBuySlabRequest(slabId)        server validates, then replies
--   CityBuySlabReply({ok, reason?})   { ok = false, reason = <code> } on refusal
--   CitySync({slabs = {[slabId]: true}}) owned-slab snapshot for ONE player (sent on join and
--   after each claim); the full-city sync is M2 scope (one authoritative server per city in v1).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local Net = require(Game:WaitForChild("Net"))
local CityLogic = require(Game:WaitForChild("CityLogic"))

local DataSystem = require(script.Parent.DataSystem)
local CityStore = require(script.Parent.CityStore)

type ProfileData = DataSystem.ProfileData

-- R15: 10 purchase attempts per player per rolling minute (a human buys at most a few).
local BUY_LIMIT_PER_MINUTE = 10
-- How long a remote handler waits for the profile before refusing ("no-profile").
local PROFILE_WAIT_SECONDS = 10

export type BuyReply = {
	ok: boolean,
	-- Refusal code: "bad-slab" | "rate" | "no-profile" | "taken" | "owned" | "cash".
	reason: string?,
	slabId: string?,
	price: number?,
	cash: number?,
}

export type SyncPayload = {
	-- Owned slab ids of the receiving player.
	slabs: { [string]: true },
	cash: number,
}

type CitySystemModule = {
	init: () -> (),
	syncPlayer: (player: Player) -> (),
}

local inited = false
local limiter = Net.limiter(BUY_LIMIT_PER_MINUTE)

local buyRequest: RemoteEvent? = nil
local buyReply: RemoteEvent? = nil
local citySync: RemoteEvent? = nil

--- A copy of the profile's owned-slab set, so a client table is never a reference into
--- server state.
local function ownedSnapshot(data: ProfileData): { [string]: true }
	local slabs: { [string]: true } = {}
	for slabId in data.slabs do
		slabs[slabId] = true
	end
	return slabs
end

local function reply(player: Player, payload: BuyReply): ()
	local event = buyReply
	if event == nil then
		return
	end
	event:FireClient(player, payload)
end

local function deny(player: Player, reason: string, slabId: string?): ()
	reply(player, { ok = false, reason = reason, slabId = slabId })
end

--- Push the player's owned-slab snapshot. Called on join and after a successful claim.
local function syncPlayer(player: Player): ()
	local event = citySync
	if event == nil then
		return
	end
	local data = DataSystem.get(player)
	if data == nil then
		return
	end
	local payload: SyncPayload = { slabs = ownedSnapshot(data), cash = data.cash }
	event:FireClient(player, payload)
end

--- Heal the city registry from the profile: a slab the profile says is owned but the registry
--- lost (fresh DataStore document, wiped city, M2 multi-server handover) is re-claimed here.
--- The profile is the per-player truth for his OWN slabs; the registry is the city-wide one.
local function restoreOwnership(player: Player, data: ProfileData): ()
	local healed = 0
	for slabId in data.slabs do
		if CityStore.ownerOf(slabId) == nil then
			if CityStore.claimSlab(slabId, player.UserId) then
				healed += 1
			end
		end
	end
	if healed > 0 then
		print(`[CitySystem] restored {healed} slab claims for {player.Name}`)
	end
end

local function onBuySlabRequest(player: Player, slabId: unknown): ()
	-- 1. shape only (no profile read, no state touched)
	if not Net.check.slabId(slabId) then
		deny(player, "bad-slab")
		return
	end
	local id = slabId :: string

	-- 2. rate limit before anything expensive (R15)
	if not limiter:allow(tostring(player.UserId)) then
		deny(player, "rate", id)
		return
	end

	-- 3. the id must exist on the city map, not just look plausible
	if not CityLogic.isValidSlabId(id) then
		deny(player, "bad-slab", id)
		return
	end

	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		deny(player, "no-profile", id)
		return
	end

	-- 4. ownership checks, then price
	if CityStore.ownerOf(id) ~= nil then
		deny(player, "taken", id)
		return
	end
	if data.slabs[id] == true then
		deny(player, "owned", id)
		return
	end

	local price = CityLogic.slabPrice(id)
	if data.cash < price then
		reply(player, { ok = false, reason = "cash", slabId = id, price = price, cash = data.cash })
		return
	end

	-- 5. the claim is the single-authority mutation (R1): it only succeeds on a free slab, so a
	-- lost race against another buyer becomes "taken" instead of a double sale.
	if not CityStore.claimSlab(id, player.UserId) then
		deny(player, "taken", id)
		return
	end

	data.cash -= price
	data.slabs[id] = true

	reply(player, { ok = true, slabId = id, price = price, cash = data.cash })
	syncPlayer(player)
end

--- Wire the remotes and the join heal. Idempotent.
local function init(): ()
	if inited then
		return
	end
	inited = true

	-- The city registry is this system's storage: load the saved ownership map before any remote
	-- handler can read or claim a slab (CityStore.init is idempotent).
	CityStore.init()

	buyRequest = Net.remote("CityBuySlabRequest")
	buyReply = Net.remote("CityBuySlabReply")
	citySync = Net.remote("CitySync")

	local request = buyRequest
	if request ~= nil then
		request.OnServerEvent:Connect(onBuySlabRequest)
	end

	local function onPlayerAdded(player: Player)
		task.spawn(function()
			local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
			if data == nil then
				return
			end
			restoreOwnership(player, data)
			syncPlayer(player)
		end)
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	print("[CitySystem] ready (CityBuySlabRequest / CityBuySlabReply / CitySync)")
end

local CitySystem: CitySystemModule = {
	init = init,
	syncPlayer = syncPlayer,
}

return CitySystem
