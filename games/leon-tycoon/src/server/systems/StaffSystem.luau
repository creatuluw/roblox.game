--!strict
-- src/server/systems/StaffSystem.luau
-- Staff count and manager delegation per business (GAME_SPEC §4 StaffSystem, R14/R15).
--
-- Owns: StaffRequest(businessId, action, count). Staff gates service capacity in MarketLogic
-- (`stockCap * (0.6 + 0.2 * staff)`), so hiring is a real revenue lever; wages are charged at the
-- 06:00 settlement, never up front, which is why hiring here only touches the record.
--
-- Never trusted from the client: the target business is looked up in the CALLER's profile by
-- slab id, and the resulting count is checked by the pure BusinessLogic.canHire — a hire past
-- the archetype's staff slots or a fire below zero is refused, not clamped, so the client learns
-- its request was bogus (R15).
--
-- Manager: a flat 60/day wage (SettlementLogic.MANAGER_WAGE) that automates price + stock at
-- 90% optimality and keeps the permit chain alive offline (R14, ADR-002). The count channel is
-- the desired state: 1 = on, 0 = off.
--
-- Remotes: StaffRequest(slabId, "hire" | "fire" | "manager", count) -> StaffReply{ok, reason?,
-- staff, manager}.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local Net = require(Game:WaitForChild("Net"))
local Catalog = require(Game:WaitForChild("Catalog"))
local BusinessLogic = require(Game:WaitForChild("BusinessLogic"))

local DataSystem = require(script.Parent.DataSystem)

type ProfileData = DataSystem.ProfileData
type BusinessRecord = DataSystem.BusinessRecord

-- R15: 6 management actions per business per minute; one limiter per player is the v1 bound.
local STAFF_LIMIT_PER_MINUTE = 6
local PROFILE_WAIT_SECONDS = 10
-- Upper bound on a single hire/fire step; the real bound is the archetype's staff slots.
local MAX_STAFF_STEP = 8

local VALID_ACTIONS: { [string]: boolean } = {
	hire = true,
	fire = true,
	manager = true,
}

export type StaffReply = {
	ok: boolean,
	-- "bad-slab" | "bad-action" | "bad-count" | "rate" | "no-profile" | "not-owned"
	-- | "unknown-archetype" | "slots"
	reason: string?,
	slabId: string?,
	action: string?,
	staff: number?,
	manager: boolean?,
}

type StaffSystemModule = {
	init: () -> (),
}

local inited = false
local limiter = Net.limiter(STAFF_LIMIT_PER_MINUTE)
local staffRequest: RemoteEvent? = nil
local staffReply: RemoteEvent? = nil

local function findBusiness(data: ProfileData, slabId: string): BusinessRecord?
	for _, record in data.businesses do
		if record.slabId == slabId then
			return record
		end
	end
	return nil
end

local function reply(player: Player, payload: StaffReply): ()
	local event = staffReply
	if event == nil then
		return
	end
	event:FireClient(player, payload)
end

local function deny(player: Player, reason: string, slabId: string?, action: string?): ()
	reply(player, { ok = false, reason = reason, slabId = slabId, action = action })
end

local function onStaffRequest(
	player: Player,
	businessId: unknown,
	action: unknown,
	count: unknown
): ()
	if not Net.check.slabId(businessId) then
		deny(player, "bad-slab", nil, nil)
		return
	end
	local id = businessId :: string
	if type(action) ~= "string" or VALID_ACTIONS[action] ~= true then
		deny(player, "bad-action", id, nil)
		return
	end
	local verb = action :: string

	-- `count` is the number of staff to hire/fire, or the desired manager state (0/1).
	local countOk = if verb == "manager"
		then Net.check.int(count, 0, 1)
		else Net.check.int(count, 1, MAX_STAFF_STEP)
	if not countOk then
		deny(player, "bad-count", id, verb)
		return
	end
	local step = count :: number

	if not limiter:allow(tostring(player.UserId)) then
		deny(player, "rate", id, verb)
		return
	end

	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		deny(player, "no-profile", id, verb)
		return
	end

	-- Ownership: the record must live in the caller's own profile.
	local record = findBusiness(data, id)
	if record == nil then
		deny(player, "not-owned", id, verb)
		return
	end

	local archetype = Catalog.get(record.archetype)
	if archetype == nil then
		deny(player, "unknown-archetype", id, verb)
		return
	end

	if verb == "hire" then
		if not BusinessLogic.canHire(record.staff, archetype.staffSlots, step) then
			deny(player, "slots", id, verb)
			return
		end
		record.staff += step
	elseif verb == "fire" then
		local removal = math.min(step, record.staff)
		if not BusinessLogic.canHire(record.staff, archetype.staffSlots, -removal) then
			deny(player, "slots", id, verb)
			return
		end
		record.staff -= removal
	else
		record.manager = step > 0
	end

	reply(player, {
		ok = true,
		slabId = id,
		action = verb,
		staff = record.staff,
		manager = record.manager,
	})
end

--- Wire the remote. Idempotent.
local function init(): ()
	if inited then
		return
	end
	inited = true

	staffRequest = Net.remote("StaffRequest")
	staffReply = Net.remote("StaffReply")

	local request = staffRequest
	if request ~= nil then
		request.OnServerEvent:Connect(onStaffRequest)
	end

	print("[StaffSystem] ready (StaffRequest / StaffReply)")
end

local StaffSystem: StaffSystemModule = {
	init = init,
}

return StaffSystem
