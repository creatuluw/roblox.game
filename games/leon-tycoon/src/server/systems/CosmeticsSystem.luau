--!strict
-- src/server/systems/CosmeticsSystem.luau
-- LTY-29 (GAME_SPEC §4 CosmeticsSystem, §10 Monetization, ADR-013): server-validated cosmetic equip.
--
-- WHAT THIS SYSTEM OWNS
--   * `CosmeticEquipRequest(itemId)` — the client asks, the SERVER decides. The whole decision is
--     src/shared/CosmeticsLogic.equip (owned? in the catalog? which category?), so an unowned item is
--     refused with NO visual change: no attribute is written, no part is re-coloured, no payload is
--     sent that claims a look the player does not have (LTY-29-AC1).
--   * `CosmeticSync(ok, reason?, itemId?, action?, owned, equipped)` — the full state back to that
--     player, on join and after every attempt (a refusal is a payload too, so the panel can say why).
--   * The VISUAL application, as instance ATTRIBUTES on the player's own businesses (and on the
--     player for the follower), plus one live skin paint (below). Visuals only: ADR-013 forbids a paid
--     effect from touching the ledger, and this file never reads or writes `data.cash`, demand,
--     permits or speed. The spec asserts the arithmetic instead of trusting the comment.
--
-- THE ATTRIBUTE CONTRACT (read by a redraw consumer, never by parsing part names):
--   * business Model -> `skinFamily` / `rooftopPack` / `namePlateStyle` / `fenceStyle` /
--     `neonSignUnlocked` (and `skinAccent` = the §7 hex the skin paints with),
--   * player -> `followerBalloon` (the balloon's client renderer in src/client/ui/CosmeticsPanel.luau
--     watches this attribute, so the balloon works even if the panel is never opened).
--   Attributes are the cheapest durable visual state Roblox replicates: they survive a re-join (they
--   are re-applied from the profile), they are visible to QA in Studio without a script, and a wave
--   that later redraws a building can consume them without this system knowing it exists.
--
-- THE ONE LIVE EFFECT: a skin family RE-PAINTS the accent-tagged parts of that player's shops (fascia
-- band, marker frame, trim) in its §7 colour, so equipping a skin is visible immediately instead of
-- "next redraw". The original colour is parked in a `skinBaseColor` attribute per part, so unequipping
-- restores exactly what the kit drew — never a guessed palette colour. Glass parts (tag "Window") are
-- skipped: BuildingsSystem owns their day/night switch and a cosmetic must not fight it.
--
-- NOT IN THIS FILE (deliberate):
--   * marketplace purchase wiring. `Products.luau` holds the §10 ids as placeholders (0) because they
--     are created by the user later; `CosmeticsSystem.applyReceipt` is the receipt handler shape and
--     the global ProcessReceipt hook is only claimed once a real id exists (see init), so M4/LAUNCH
--     fills seven numbers instead of rewriting this system.
--   * a cosmetics QA command set. The remote + the panel are the QA path (a Studio playtest can fire
--     the remote by hand); QACommandSet.luau is another wave's file this round.

local CollectionService = game:GetService("CollectionService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Game = ReplicatedStorage:WaitForChild("Game")
local Net = require(Game:WaitForChild("Net"))
local Catalog = require(Game:WaitForChild("Catalog"))
local CosmeticsLogic = require(Game:WaitForChild("CosmeticsLogic"))
local Products = require(Game:WaitForChild("Products"))

local DataSystem = require(script.Parent.DataSystem)
local CityStore = require(script.Parent.CityStore)

type ProfileData = DataSystem.ProfileData

-- Remote names (GAME_SPEC §4 spells the request; the sync is the reply leg).
local EQUIP_REMOTE = "CosmeticEquipRequest"
local SYNC_REMOTE = "CosmeticSync"
-- R15: equips are cosmetic, but they are still player actions — a rolling minute per player.
local EQUIP_LIMIT_PER_MINUTE = 12
local PROFILE_WAIT_SECONDS = 10
-- Item ids are catalog slugs ("brick-timber"), never free text: 32 is generous.
local MAX_ITEM_ID_LENGTH = 32

-- The model contract BuildingsSystem publishes (its header): Model "Biz_<slabId>" tagged "BizModel"
-- under Workspace.City.Businesses, with `slabId` / `archetype` attributes.
local BIZ_MODEL_TAG = "BizModel"
local MODEL_PREFIX = "Biz_"
local CITY_FOLDER = "City"
local BUSINESSES_FOLDER = "Businesses"
local BIZ_SLAB_ATTRIBUTE = "slabId"
local BIZ_ARCHETYPE_ATTRIBUTE = "archetype"
-- Part tags the kit publishes: the accent band/trim a skin paints, and the glass a skin must skip.
local ACCENT_TAG = "Accent"
local WINDOW_TAG = "Window"

export type CosmeticSync = {
	ok: boolean,
	-- "unknown-item" | "not-owned" | "rate" | "no-profile"
	reason: string?,
	itemId: string?,
	-- "equip" | "unequip"
	action: string?,
	category: string?,
	replaced: string?,
	owned: { [string]: true },
	equipped: { [string]: string },
	-- How many stale saved entries the heal pass dropped (0 on a healthy profile).
	repairs: number?,
}

type CosmeticsSystemModule = {
	init: () -> (),
	-- The stub's public surface, kept: server-validated equip for one user id.
	equip: (userId: number, itemId: string) -> (boolean, string?),
	-- Re-stamp a player's cosmetics onto their models (QA / a later redraw hook).
	paint: (userId: number) -> number,
	-- Grant one cosmetic to an online player (QA / Studio Command Bar; never a remote).
	grant: (userId: number, itemId: string) -> (boolean, string?),
	-- "2/7 owned | skin brick-timber, follower balloon" for QA.
	describe: (userId: number) -> string,
	-- The receipt handler shape M4 wires to MarketplaceService.ProcessReceipt.
	applyReceipt: (receiptInfo: { [string]: unknown }) -> Enum.ProductPurchaseDecision,
}

local inited = false
local limiter = Net.limiter(EQUIP_LIMIT_PER_MINUTE)
local equipRemote: RemoteEvent? = nil
local syncRemote: RemoteEvent? = nil
local receiptWired = false

-- ── Small helpers ───────────────────────────────────────────────────────────────────────────

--- Write (or clear) a string attribute only when it actually changes, so a repaint is quiet.
local function setAttribute(instance: Instance, name: string, value: string?): ()
	local current = instance:GetAttribute(name)
	if value == nil then
		if current ~= nil then
			instance:SetAttribute(name, nil)
		end
		return
	end
	if current ~= value then
		instance:SetAttribute(name, value)
	end
end

--- The profile's owned/equipped sets, shallow-cloned: the client never gets a reference into
--- server state (and the payload is a plain table of primitives, so a clone is a full copy).
local function copyOwned(owned: CosmeticsLogic.Owned): { [string]: true }
	return table.clone(owned)
end

local function copyEquipped(equipped: CosmeticsLogic.Equipped): { [string]: string }
	return table.clone(equipped)
end

--- One CosmeticSync payload: the full state plus what the last attempt did.
local function sendState(
	player: Player,
	data: ProfileData,
	result: CosmeticsLogic.EquipResult?,
	repairs: number
): ()
	local event = syncRemote
	if event == nil then
		return
	end
	local payload: CosmeticSync = {
		ok = if result ~= nil then result.ok else true,
		owned = copyOwned(data.ownedCosmetics),
		equipped = copyEquipped(data.equipped),
		repairs = repairs,
	}
	if result ~= nil then
		payload.reason = result.reason
		payload.itemId = result.itemId
		payload.action = result.action
		payload.category = result.category
		payload.replaced = result.replaced
	end
	event:FireClient(player, payload)
end

--- The archetype's trading window, or "all" when the id is unknown (a cosmetic then dresses
--- whatever the model is, which is the safe default for a look).
local function windowOf(archetypeId: unknown): string
	if type(archetypeId) ~= "string" then
		return "all"
	end
	local archetype = Catalog.get(archetypeId :: string)
	if archetype == nil then
		return "all"
	end
	return archetype.window
end

--- Workspace.City.Businesses.Biz_<slabId>, the model contract BuildingsSystem publishes.
local function modelFor(slabId: string): Model?
	local city = Workspace:FindFirstChild(CITY_FOLDER)
	if city == nil then
		return nil
	end
	local folder = city:FindFirstChild(BUSINESSES_FOLDER)
	if folder == nil then
		return nil
	end
	local child = folder:FindFirstChild(MODEL_PREFIX .. slabId)
	if child == nil or not child:IsA("Model") then
		return nil
	end
	return child
end

--- The accent parts of ONE model (scoped scan: a city-wide GetTagged pass would walk thousands of
--- ambience parts for seven cosmetics). Glass is skipped: BuildingsSystem owns the night switch.
local function accentParts(model: Model): { BasePart }
	local out: { BasePart } = {}
	for _, child in model:GetDescendants() do
		if child:IsA("BasePart") and CollectionService:HasTag(child, ACCENT_TAG) then
			if not CollectionService:HasTag(child, WINDOW_TAG) then
				table.insert(out, child)
			end
		end
	end
	return out
end

--- Paint (color ~= nil) or restore (color == nil) a model's accent parts.
local function paintAccent(model: Model, color: Color3?): ()
	for _, part in accentParts(model) do
		if color == nil then
			local base = part:GetAttribute(CosmeticsLogic.SKIN_BASE_ATTRIBUTE)
			if typeof(base) == "Color3" then
				part.Color = base :: Color3
				part:SetAttribute(CosmeticsLogic.SKIN_BASE_ATTRIBUTE, nil)
			end
		else
			if part:GetAttribute(CosmeticsLogic.SKIN_BASE_ATTRIBUTE) == nil then
				part:SetAttribute(CosmeticsLogic.SKIN_BASE_ATTRIBUTE, part.Color)
			end
			if part.Color ~= color then
				part.Color = color
			end
		end
	end
end

--- Apply the equipped set to one business model. The tags come from the pure rule WITH the model's
--- trading window, so `skinFamily` is only stamped on the shops the family actually dresses (a Bakery
--- never claims the art-deco family), and a stamp therefore always means "this shop wears this".
local function paintModel(model: Model, equipped: CosmeticsLogic.Equipped): ()
	local window = windowOf(model:GetAttribute(BIZ_ARCHETYPE_ATTRIBUTE))
	local tags = CosmeticsLogic.modelTags(equipped, window)
	for _, item in CosmeticsLogic.items() do
		if item.target == "model" then
			setAttribute(model, item.attribute, tags[item.attribute])
		end
	end

	local hex = CosmeticsLogic.accentHex(tags.skinFamily)
	if hex ~= nil then
		paintAccent(model, Color3.fromHex(hex))
		setAttribute(model, CosmeticsLogic.SKIN_ACCENT_ATTRIBUTE, hex)
	else
		paintAccent(model, nil)
		setAttribute(model, CosmeticsLogic.SKIN_ACCENT_ATTRIBUTE, nil)
	end
end

--- Player-level tags (the follower today): set the equipped ones, clear the rest.
local function paintPlayerTags(player: Player, equipped: CosmeticsLogic.Equipped): ()
	local tags = CosmeticsLogic.playerTags(equipped)
	for _, item in CosmeticsLogic.items() do
		if item.target == "player" then
			setAttribute(player, item.attribute, tags[item.attribute])
		end
	end
end

--- Stamp the equipped set onto every business this user owns. Returns how many models it touched
--- (0 is a normal answer: a player with no businesses yet, or models still streamed out).
local function paintBusinesses(userId: number, equipped: CosmeticsLogic.Equipped): number
	local painted = 0
	for _, entry in CityStore.allBusinesses() do
		if entry.ownerUserId == userId then
			local model = modelFor(entry.slabId)
			if model ~= nil then
				paintModel(model, equipped)
				painted += 1
			end
		end
	end
	return painted
end

--- Full visual application for one player.
local function paint(player: Player, data: ProfileData): number
	paintPlayerTags(player, data.equipped)
	return paintBusinesses(player.UserId, data.equipped)
end

-- ── Equip (the whole server-authority story) ────────────────────────────────────────────────

--- Apply one equip request against a loaded profile. The ONLY path that changes `data.equipped`:
--- sanitise first (content drift), then the pure rule, then the visual + the reply.
local function commit(player: Player, data: ProfileData, itemId: string): CosmeticsLogic.EquipResult
	local repairs = CosmeticsLogic.sanitise(data.ownedCosmetics, data.equipped)
	local result = CosmeticsLogic.equip(data.ownedCosmetics, data.equipped, itemId)
	if result.ok then
		local painted = paint(player, data)
		-- One line per successful change: the authoritative record of what a look does, printed on
		-- the server (a client cannot fake it).
		print(`[CosmeticsSystem] {player.Name} {result.action} {result.itemId} ({painted} shops)`)
	end
	sendState(player, data, result, repairs)
	return result
end

local function onEquipRequest(player: Player, itemId: unknown): ()
	if not Net.check.string(itemId, MAX_ITEM_ID_LENGTH) then
		local data = DataSystem.get(player)
		if data ~= nil then
			sendState(player, data, { ok = false, reason = "unknown-item" }, 0)
		end
		return
	end
	local id = itemId :: string
	if not limiter:allow(tostring(player.UserId)) then
		local data = DataSystem.get(player)
		if data ~= nil then
			sendState(player, data, { ok = false, reason = "rate", itemId = id }, 0)
		end
		return
	end
	-- A profile that never arrives (a session being handed over, a DataStore outage) leaves the
	-- request unanswered on purpose: there is no truthful state to sync, and inventing an empty
	-- `equipped` set would paint the player's looks off. The panel's notice stays "Asking the
	-- server..." and the next tap retries.
	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		return
	end
	commit(player, data, id)
end

--- The stub's public surface: server-validated equip for one user id (QA / a later system).
local function equipForUser(userId: number, itemId: string): (boolean, string?)
	local player = Players:GetPlayerByUserId(userId)
	if player == nil then
		return false, "offline"
	end
	local data = DataSystem.get(player)
	if data == nil then
		return false, "no-profile"
	end
	local result = commit(player, data, itemId)
	return result.ok, result.reason
end

--- Grant one cosmetic to an ONLINE player (idempotent, through the same CosmeticsLogic.grant the
--- receipt handler uses), repaint and sync. This is the QA / Studio path: it is NOT a remote, so no
--- client can reach it — a playtest grants by running, in the Studio Command Bar while Play is
--- running (server context):
---   require(game.ServerScriptService.Server.systems.CosmeticsSystem).grant(
---     game.Players:GetPlayers()[1].UserId, "brick-timber")
--- and then equips it from Settings -> Cosmetics, which is the path a payer takes later.
local function grantForUser(userId: number, itemId: string): (boolean, string?)
	local player = Players:GetPlayerByUserId(userId)
	if player == nil then
		return false, "offline"
	end
	local data = DataSystem.get(player)
	if data == nil then
		return false, "no-profile"
	end
	local result = CosmeticsLogic.grantReceipt(data.ownedCosmetics, itemId)
	if not result.ok then
		return false, result.reason
	end
	print(`[CosmeticsSystem] {player.Name} granted {itemId} (new={result.granted})`)
	sendState(player, data, nil, 0)
	return true, nil
end

-- ── Receipts (M4/LAUNCH fills Products' ids) ────────────────────────────────────────────────

--- The receipt handler shape §10 asks for ("receipts idempotent via shared handler"): resolve the
--- product id in Products.luau, then grant through CosmeticsLogic.grantReceipt, whose owned-set is
--- the idempotency key. Unknown/placeholder ids are NOT processed (never granted to a guess).
local function applyReceipt(receiptInfo: { [string]: unknown }): Enum.ProductPurchaseDecision
	local playerId = receiptInfo.PlayerId
	local productId = receiptInfo.ProductId
	if type(playerId) ~= "number" or type(productId) ~= "number" then
		warn("[CosmeticsSystem] receipt with no player/product id - not processed")
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local itemId = Products.itemForProductId(productId)
	if itemId == nil then
		-- A placeholder (0) or an id that was never wired: refuse rather than grant a random look.
		warn(`[CosmeticsSystem] unregistered product id {productId} - not processed`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local player = Players:GetPlayerByUserId(playerId :: number)
	if player == nil then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local result = CosmeticsLogic.grantReceipt(data.ownedCosmetics, itemId)
	if not result.ok then
		warn(`[CosmeticsSystem] receipt for {tostring(itemId)} refused: {tostring(result.reason)}`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local granted = result.granted
	print(`[CosmeticsSystem] receipt {productId} -> {itemId} granted={granted}`)
	sendState(player, data, nil, 0)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

-- ── Lifecycle ──────────────────────────────────────────────────────────────────────────────

--- Paint a model that appeared AFTER the player equipped (place a shop with a skin on it).
local function onModelAdded(instance: Instance): ()
	if not instance:IsA("Model") then
		return
	end
	local slabId = instance:GetAttribute(BIZ_SLAB_ATTRIBUTE)
	if type(slabId) ~= "string" then
		return
	end
	local ownerId = CityStore.ownerOf(slabId :: string)
	if ownerId == nil then
		return
	end
	local player = Players:GetPlayerByUserId(ownerId :: number)
	if player == nil then
		return
	end
	local data = DataSystem.get(player)
	if data == nil then
		return
	end
	paintModel(instance, data.equipped)
end

--- Heal + paint + sync one player. Idempotent: join, a re-equip and QA all land here.
local function restore(player: Player): ()
	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		return
	end
	local repairs = CosmeticsLogic.sanitise(data.ownedCosmetics, data.equipped)
	paint(player, data)
	sendState(player, data, nil, repairs)
	if repairs > 0 then
		print(`[CosmeticsSystem] {player.Name}: healed {repairs} stale cosmetic entries`)
	end
end

local function onPlayerAdded(player: Player): ()
	task.spawn(restore, player)
end

local function init(): ()
	if inited then
		return
	end
	inited = true

	equipRemote = Net.remote(EQUIP_REMOTE)
	syncRemote = Net.remote(SYNC_REMOTE)
	local request = equipRemote
	if request ~= nil then
		request.OnServerEvent:Connect(Net.guard(EQUIP_REMOTE, onEquipRequest))
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(restore, player)
	end

	-- A shop placed after the equip wears the look too (BuildingsSystem tags the model on creation).
	CollectionService:GetInstanceAddedSignal(BIZ_MODEL_TAG):Connect(function(instance: Instance)
		task.defer(onModelAdded, instance)
	end)

	-- Receipt wiring is claimed ONLY once a real id exists: with the §10 placeholders (0) no receipt
	-- can match, and claiming the global handler would fight whatever M4 registers. Filling one id in
	-- Products.luau therefore switches the purchase path on with no edit here.
	if not receiptWired and Products.hasLiveIds() then
		receiptWired = true
		MarketplaceService.ProcessReceipt = applyReceipt
	end

	print(`[CosmeticsSystem] ready - {#CosmeticsLogic.items()} items`)
end

local CosmeticsSystem = {
	init = init,
	equip = equipForUser,
	grant = grantForUser,
	paint = function(userId: number): number
		local player = Players:GetPlayerByUserId(userId)
		if player == nil then
			return 0
		end
		local data = DataSystem.get(player)
		if data == nil then
			return 0
		end
		return paint(player, data)
	end,
	describe = function(userId: number): string
		local player = Players:GetPlayerByUserId(userId)
		if player == nil then
			return "offline"
		end
		local data = DataSystem.get(player)
		if data == nil then
			return "no-profile"
		end
		local owned = CosmeticsLogic.countOwned(data.ownedCosmetics)
		return `{owned}/{#CosmeticsLogic.items()} owned | {CosmeticsLogic.describe(data.equipped)}`
	end,
	applyReceipt = applyReceipt,
} :: CosmeticsSystemModule

return CosmeticsSystem
