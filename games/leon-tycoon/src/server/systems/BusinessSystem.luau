--!strict
-- src/server/systems/BusinessSystem.luau
-- Business placement and per-business configuration (GAME_SPEC §4 BusinessSystem, R3/R4/R13/R15).
--
-- Owns: BusinessPlaceRequest / BusinessConfigRequest and the BusinessRecord lifecycle on a slab.
-- The record shape is the locked §5 schema (exported by DataSystem as `BusinessRecord`), so the
-- profile, the city index and the settlement loop all agree on one table.
--
-- Every decision is delegated to the pure BusinessLogic module: this file only gathers the real
-- server-side values (ownership, slab emptiness, permit level, cash, catalog row) and refuses
-- with a reason code. Nothing client-supplied is ever trusted beyond the slab id, the field name
-- and the value being type-checked (R15).
--
-- Remotes:
--   BusinessPlaceRequest(slabId, archetypeId)   -> BusinessPlaceReply
--   BusinessConfigRequest(slabId, field, value) -> BusinessConfigReply
--     field "priceMult" (0.5..1.5), "quality" (1..3, upgrade only, costs Catalog tier price),
--     "stockAuto" (boolean). Anything else is refused.
--
-- Building visuals (models/props on placement) belong to BuildingsSystem (LTY-23): after a
-- record is registered this system asks it to draw the model, wrapped in pcall so a cosmetic
-- failure never blocks gameplay. The decorative filler building the slab shipped with
-- (WorldGenPlan "Filler_<slabId>") is then destroyed through FillerClear, so the real business
-- stands alone — also cosmetic, also pcall'd.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local Net = require(Game:WaitForChild("Net"))
local Catalog = require(Game:WaitForChild("Catalog"))
local CityLogic = require(Game:WaitForChild("CityLogic"))
local BusinessLogic = require(Game:WaitForChild("BusinessLogic"))

local DataSystem = require(script.Parent.DataSystem)
local CityStore = require(script.Parent.CityStore)
local BuildingsSystem = require(script.Parent.BuildingsSystem)

type ProfileData = DataSystem.ProfileData
type BusinessRecord = DataSystem.BusinessRecord

-- R15: 10 placement attempts and 6 management actions per player per rolling minute.
local PLACE_LIMIT_PER_MINUTE = 10
local CONFIG_LIMIT_PER_MINUTE = 6
local PROFILE_WAIT_SECONDS = 10
local MAX_QUALITY_TIER = 3

export type PlaceReply = {
	ok: boolean,
	-- "bad-slab" | "bad-archetype" | "rate" | "no-profile" | "unknown-archetype" | "not-owned"
	-- | "slab-occupied" | "locked" | "cash" | "cap"
	reason: string?,
	slabId: string?,
	archetype: string?,
	cash: number?,
}

export type ConfigReply = {
	ok: boolean,
	-- "bad-slab" | "rate" | "no-profile" | "not-owned" | "unknown-field" | "value" | "nan"
	-- | "range" | "tier" | "downgrade" | "same-tier" | "cash"
	reason: string?,
	slabId: string?,
	field: string?,
	priceMult: number?,
	quality: number?,
	stockAuto: boolean?,
	cash: number?,
}

type BusinessSystemModule = {
	init: () -> (),
	findBusiness: (data: ProfileData, slabId: string) -> BusinessRecord?,
}

local inited = false
local placeLimiter = Net.limiter(PLACE_LIMIT_PER_MINUTE)
local configLimiter = Net.limiter(CONFIG_LIMIT_PER_MINUTE)

local placeRequest: RemoteEvent? = nil
local placeReply: RemoteEvent? = nil
local configRequest: RemoteEvent? = nil
local configReply: RemoteEvent? = nil

--- The caller's own record for a slab, or nil. Ownership is decided by the profile, never by the
--- client: a forged slab id simply finds no record.
local function findBusiness(data: ProfileData, slabId: string): BusinessRecord?
	for _, record in data.businesses do
		if record.slabId == slabId then
			return record
		end
	end
	return nil
end

local function replyPlace(player: Player, payload: PlaceReply): ()
	local event = placeReply
	if event == nil then
		return
	end
	event:FireClient(player, payload)
end

local function denyPlace(player: Player, reason: string, slabId: string?): ()
	replyPlace(player, { ok = false, reason = reason, slabId = slabId })
end

local function replyConfig(player: Player, payload: ConfigReply): ()
	local event = configReply
	if event == nil then
		return
	end
	event:FireClient(player, payload)
end

local function denyConfig(player: Player, reason: string, slabId: string?, field: string?): ()
	replyConfig(player, { ok = false, reason = reason, slabId = slabId, field = field })
end

--- A fresh BusinessRecord exactly as design/GAME_SPEC.md §5 types it. Build-time defaults:
--- suggested price (mult 1), auto-stock on, quality tier 1, tier-0 upgrades, no manager.
local function newRecord(slabId: string, archetypeId: string, staffSlots: number): BusinessRecord
	return {
		slabId = slabId,
		archetype = archetypeId,
		priceMult = 1,
		stockAuto = true,
		quality = 1,
		upgrades = { supplier = 0, utilities = 0, training = 0 },
		staff = staffSlots,
		manager = false,
		campaignUntil = 0,
		streak = 0,
		decliningDays = 0,
		ledger = {},
	}
end

--- Drop the decorative filler building the purchased slab started with (WorldGenPlan "Filler_*",
--- FillerClear). Cosmetic only: a missing module or a destroyed city must never block a placement
--- that has already been charged, so the call is wrapped and only logged.
local function clearFiller(slabId: string): ()
	local cleared, err = pcall(function(): number
		local FillerClear = require(script.Parent.FillerClear)
		return FillerClear.clearSlab(slabId)
	end)
	if not cleared then
		warn(`[BusinessSystem] filler on {slabId} not cleared: {err}`)
	end
end

local function onPlaceRequest(player: Player, slabId: unknown, archetypeId: unknown): ()
	if not Net.check.slabId(slabId) then
		denyPlace(player, "bad-slab")
		return
	end
	if not Net.check.archetypeId(archetypeId) then
		denyPlace(player, "bad-archetype", slabId :: string)
		return
	end
	local id = slabId :: string
	local archetypeKey = archetypeId :: string

	if not placeLimiter:allow(tostring(player.UserId)) then
		denyPlace(player, "rate", id)
		return
	end
	if not CityLogic.isValidSlabId(id) then
		denyPlace(player, "bad-slab", id)
		return
	end

	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		denyPlace(player, "no-profile", id)
		return
	end

	local archetype = Catalog.get(archetypeKey)
	if archetype == nil then
		denyPlace(player, "unknown-archetype", id)
		return
	end

	-- Real server-side facts, not client claims: registry + profile both must say "mine", and
	-- the slab must be free in both places (one business per slab, R3).
	local slabOwned = CityStore.ownerOf(id) == player.UserId and data.slabs[id] == true
	local slabEmpty = CityStore.businessAt(id) == nil and findBusiness(data, id) == nil
	local archetypeUnlocked = archetype.unlockPermit <= data.permits

	local ok, reason = BusinessLogic.validatePlace({
		permit = data.permits,
		cash = data.cash,
		slabOwned = slabOwned,
		slabEmpty = slabEmpty,
		archetypeUnlocked = archetypeUnlocked,
		buildCost = archetype.buildCost,
		businessesCount = #data.businesses,
	})
	if not ok then
		denyPlace(player, reason or "invalid", id)
		return
	end

	local record = newRecord(id, archetypeKey, archetype.staffSlots)
	data.cash -= archetype.buildCost
	table.insert(data.businesses, record)
	CityStore.registerBusiness(id, record)

	-- LTY-23: draw the building the new record describes. Visuals are cosmetic, so a failure is
	-- logged and never blocks (or rolls back) a placement that has already charged the player.
	local drawn, drawErr = pcall(BuildingsSystem.placeBusiness, id, record)
	if not drawn then
		warn(`[BusinessSystem] building for {id} not drawn: {drawErr}`)
	end

	-- The real building replaces the filler that shipped with the slab, so the two never overlap.
	clearFiller(id)

	replyPlace(player, { ok = true, slabId = id, archetype = archetypeKey, cash = data.cash })
end

--- priceMult: the ±50% band around the archetype's suggested price (R4/§4).
--- quality: buy-one-way upgrade tiers (Q1 -> Q2 2,500, Q1/Q2 -> Q3 10,000). No downgrade and no
--- refund; the full target tier price is charged, and only the tier move is applied here.
local function applyConfig(
	player: Player,
	data: ProfileData,
	record: BusinessRecord,
	field: string,
	value: unknown
): ()
	if field == "priceMult" then
		if type(value) ~= "number" then
			denyConfig(player, "value", record.slabId, field)
			return
		end
		local ok, reason = BusinessLogic.validatePriceMult(value)
		if not ok then
			denyConfig(player, reason or "value", record.slabId, field)
			return
		end
		record.priceMult = BusinessLogic.clampPriceMult(value)
	elseif field == "quality" then
		if type(value) ~= "number" or not Net.check.int(value, 1, MAX_QUALITY_TIER) then
			denyConfig(player, "tier", record.slabId, field)
			return
		end
		local tier = value :: number
		local ok, reason = BusinessLogic.validateQuality(tier)
		if not ok then
			denyConfig(player, reason or "tier", record.slabId, field)
			return
		end
		if tier == record.quality then
			denyConfig(player, "same-tier", record.slabId, field)
			return
		end
		if tier < record.quality then
			denyConfig(player, "downgrade", record.slabId, field)
			return
		end
		local cost = BusinessLogic.qualityCost(tier)
		if data.cash < cost then
			denyConfig(player, "cash", record.slabId, field)
			return
		end
		data.cash -= cost
		record.quality = tier
	elseif field == "stockAuto" then
		if type(value) ~= "boolean" then
			denyConfig(player, "value", record.slabId, field)
			return
		end
		record.stockAuto = value
	else
		denyConfig(player, "unknown-field", record.slabId, field)
		return
	end

	replyConfig(player, {
		ok = true,
		slabId = record.slabId,
		field = field,
		priceMult = record.priceMult,
		quality = record.quality,
		stockAuto = record.stockAuto,
		cash = data.cash,
	})
end

local function onConfigRequest(
	player: Player,
	businessId: unknown,
	field: unknown,
	value: unknown
): ()
	if not Net.check.slabId(businessId) then
		denyConfig(player, "bad-slab", nil, nil)
		return
	end
	local id = businessId :: string
	if type(field) ~= "string" then
		denyConfig(player, "unknown-field", id, nil)
		return
	end

	if not configLimiter:allow(tostring(player.UserId)) then
		denyConfig(player, "rate", id, field)
		return
	end

	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		denyConfig(player, "no-profile", id, field)
		return
	end

	-- Ownership: the record must be in the CALLER's profile.
	local record = findBusiness(data, id)
	if record == nil then
		denyConfig(player, "not-owned", id, field)
		return
	end

	applyConfig(player, data, record, field, value)
end

--- Re-index the player's saved businesses into the city on join. The profile owns the records
--- (§5); the city index only mirrors them so settlement can see the whole city in one pass. The
--- slab's filler is cleared here too, so a rejoin does not draw a building inside its filler.
local function restoreBusinesses(player: Player, data: ProfileData): ()
	for _, record in data.businesses do
		if data.slabs[record.slabId] == true then
			if CityStore.ownerOf(record.slabId) == nil then
				CityStore.claimSlab(record.slabId, player.UserId)
			end
			if CityStore.ownerOf(record.slabId) == player.UserId then
				CityStore.registerBusiness(record.slabId, record)
				clearFiller(record.slabId)
			end
		end
	end
end

--- Wire the remotes and the join re-index. Idempotent.
local function init(): ()
	if inited then
		return
	end
	inited = true

	placeRequest = Net.remote("BusinessPlaceRequest")
	placeReply = Net.remote("BusinessPlaceReply")
	configRequest = Net.remote("BusinessConfigRequest")
	configReply = Net.remote("BusinessConfigReply")

	local place = placeRequest
	if place ~= nil then
		place.OnServerEvent:Connect(onPlaceRequest)
	end
	local config = configRequest
	if config ~= nil then
		config.OnServerEvent:Connect(onConfigRequest)
	end

	local function onPlayerAdded(player: Player)
		task.spawn(function()
			local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
			if data == nil then
				return
			end
			restoreBusinesses(player, data)
		end)
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	print("[BusinessSystem] ready (BusinessPlaceRequest / BusinessConfigRequest)")
end

local BusinessSystem: BusinessSystemModule = {
	init = init,
	findBusiness = findBusiness,
}

return BusinessSystem
