--!strict
-- src/client/init.client.luau
-- Client bootstrap. With emitLegacyScripts=false this builds a Script with RunContext=Client
-- mapped to ReplicatedStorage.Client (per Roblox docs guidance: a RunContext=Client Script in
-- StarterPlayerScripts runs twice, so the client entry lives here).
--
-- Wires the v1 UI (GAME_SPEC §8 HUD + Manage panel, §9 FTUE):
--   * builds ScreenGui "LeonTycoonUI" in PlayerGui (instance code only, no prefabs),
--   * Hud: cash / clock chip / streak chips / "My Business" tracker / advisor card,
--   * ManagePanel: price, auto-stock, staff, manager and quality for one business,
--   * CityMap: HUD minimap + full-screen 2D map (colour-coded blocks, owned/business dots),
--   * ClockLogic tick loop every 5 s (pure local math — no server needed),
--   * the existing server remotes as the only mutation path (client-side 0.5 s click throttle).
--
-- The client is a thin view: it never invents state. Cash, business records and streaks come
-- from reply payloads the server already pushes. Nothing here trusts or sends anything the
-- server does not re-validate (AGENTS.md security rules).
--
-- SYNC GAPS in v1 (no server edits were allowed for this task; document, do not work around):
--   1. No ProfileSync / SettlementDigest remote. Cash is refreshed only by payloads that carry
--      `cash`: CitySync, CityBuySlabReply, BusinessPlaceReply, BusinessConfigReply. StaffReply,
--      permit unlocks and settlement digests carry no cash, so the HUD can lag a settlement
--      until the next reply that includes it.
--   2. No business-list sync. The client learns records only from BusinessPlaceReply (new
--      placement) and then keeps them up to date from BusinessConfigReply / StaffReply, so on a
--      fresh join (before placing anything) the manage panel has no record to open — the
--      building prompt's ManageOpen payload covers that case with a default record (see
--      onManageOpen).
--   3. No permit count in any payload, so the "permits: N" chip from §8 is omitted rather than
--      guessed. Add it to setStreaks here once a payload carries it.
--   4. The 7-day ledger is not replicated — ManagePanel shows its placeholder block.

print("[client] boot")

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local Net = require(Game:WaitForChild("Net"))
local Catalog = require(Game:WaitForChild("Catalog"))
local ClockLogic = require(Game:WaitForChild("ClockLogic"))
local Format = require(Shared:WaitForChild("format"))

local uiFolder = script:WaitForChild("ui")
local Hud = require(uiFolder:WaitForChild("Hud"))
local ManagePanel = require(uiFolder:WaitForChild("ManagePanel"))
local CityMap = require(uiFolder:WaitForChild("CityMap"))

-- Client-side click floor (R15 client politeness; the server rate-limits independently).
local CLICK_MIN_INTERVAL = 0.5
-- Clock chip refresh period: the countdown is minute-granular, 5 s is plenty and nearly free.
local CLOCK_TICK_SECONDS = 5
-- FTUE advisor card lifetime (§9: one line, then out of the way).
local INTRO_SECONDS = 6

-- Mirrors ManagePanel.BusinessView: the slice of the §5 record the client can actually know.
type BusinessView = {
	slabId: string,
	archetype: string,
	priceMult: number,
	stockAuto: boolean,
	quality: number,
	staff: number,
	manager: boolean,
	streak: number?,
	decliningDays: number?,
}

type Payload = { [string]: unknown }

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "LeonTycoonUI"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.DisplayOrder = 10
screenGui.Parent = playerGui

-- Local state: only ever filled from server payloads (see SYNC GAPS above).
local businesses: { [string]: BusinessView } = {}
local businessOrder: { string } = {}
local selectedSlab: string? = nil
local lastFireAt: { [string]: number } = {}
-- Slab ids this player owns, in discovery order (CitySync snapshot + CityBuySlabReply). The 2D
-- CityMap paints a white dot per owned slab and a gold dot per business slab.
local ownedSlabs: { [string]: boolean } = {}
local ownedOrder: { string } = {}
-- Built after the HUD; declared here so the reply handlers below can refresh it.
local cityMap: CityMap.MapApi? = nil

--- Remember an owned slab once (CitySync re-sends the whole set after every purchase).
local function trackOwnedSlab(slabId: string): ()
	if ownedSlabs[slabId] == nil then
		ownedSlabs[slabId] = true
		table.insert(ownedOrder, slabId)
	end
end

--- Redraw the map's owned/business dots from the state the client currently knows.
local function refreshMap(): ()
	local map = cityMap
	if map ~= nil then
		map.refresh()
	end
end

--- Narrow an arbitrary remote argument to a keyed table without trusting it.
local function asPayload(value: unknown): Payload?
	if type(value) == "table" then
		return value :: Payload
	end
	return nil
end

local function payloadNumber(payload: Payload, key: string): number?
	local value = payload[key]
	if type(value) == "number" then
		return value
	end
	return nil
end

local function payloadBoolean(payload: Payload, key: string): boolean?
	local value = payload[key]
	if type(value) == "boolean" then
		return value
	end
	return nil
end

local function payloadString(payload: Payload, key: string): string?
	local value = payload[key]
	if type(value) == "string" then
		return value
	end
	return nil
end

--- True when this action key fired less than CLICK_MIN_INTERVAL seconds ago (drop the click).
local function isThrottled(key: string): boolean
	local now = os.clock()
	local last = lastFireAt[key]
	if last ~= nil and now - last < CLICK_MIN_INTERVAL then
		return true
	end
	lastFireAt[key] = now
	return false
end

--- The same default record BusinessSystem.newRecord writes (priceMult 1, auto-stock, Q1).
local function defaultRecord(slabId: string, archetypeId: string): BusinessView
	local archetype = Catalog.get(archetypeId)
	local slots = if archetype ~= nil then archetype.staffSlots else 0
	return {
		slabId = slabId,
		archetype = archetypeId,
		priceMult = 1,
		stockAuto = true,
		quality = 1,
		staff = slots,
		manager = false,
		streak = 0,
		decliningDays = 0,
	}
end

-- Request remotes: resolved once at boot (Net.remote waits for the server's instance to replicate).
local configRequest = Net.remote("BusinessConfigRequest")
local staffRequest = Net.remote("StaffRequest")

--- Forward declaration: the HUD's tracker button calls into the panel, which is built below it.
local openManage: () -> () = function() end

local hud = Hud.build({
	parent = screenGui,
	format = Format,
	onManage = function()
		openManage()
	end,
})

-- Adapter: only the catalog surface the panel needs (its Deps type is deliberately narrow).
local catalogAdapter: ManagePanel.CatalogModule = {
	get = Catalog.get,
	qualityCost = Catalog.qualityCost,
}

local managePanel = ManagePanel.build({
	parent = screenGui,
	catalog = catalogAdapter,
	format = Format,
	onConfig = function(slabId: string, field: string, value: unknown): ()
		if isThrottled(`config:{slabId}:{field}`) then
			return
		end
		configRequest:FireServer(slabId, field, value)
	end,
	onStaff = function(slabId: string, action: string, count: number): ()
		if isThrottled(`staff:{slabId}:{action}`) then
			return
		end
		staffRequest:FireServer(slabId, action, count)
	end,
	onClose = function()
		hud.hideAdvisor()
	end,
})

-- 2D city map: a permanent HUD minimap plus the full-screen map (exact colour-coded blocks).
-- Both read the state tracked above, so a purchase or a placement shows up on the next refresh.
cityMap = CityMap.build({
	parent = screenGui,
	getOwnedSlabs = function(): { string }
		return ownedOrder
	end,
	getBusinesses = function(): { string }
		return businessOrder
	end,
})

--- Rebuild the top-left chips from the locally known businesses (§8: ✓/✗ glyphs, no colour-only).
local function refreshChips(): ()
	local chips: { { label: string, detail: string, positive: boolean } } = {}
	for _, slabId in businessOrder do
		local record = businesses[slabId]
		if record ~= nil then
			local archetype = Catalog.get(record.archetype)
			local name = if archetype ~= nil then archetype.name else record.archetype
			local streak = record.streak or 0
			table.insert(chips, { label = name, detail = `streak {streak}`, positive = streak > 0 })
		end
	end
	-- Permits chip from §8: omitted in v1 — no payload carries the permit count (gap 3 above).
	hud.setStreaks(chips)
end

local function setCashFrom(payload: Payload): ()
	local amount = payloadNumber(payload, "cash")
	if amount ~= nil then
		hud.setCash(amount)
	end
end

--- The record the "My Business" button opens: the last one touched, else the first placed.
local function selectedRecord(): BusinessView?
	local slabId = selectedSlab
	if slabId ~= nil then
		local record = businesses[slabId]
		if record ~= nil then
			return record
		end
	end
	local first = businessOrder[1]
	if first ~= nil then
		return businesses[first]
	end
	return nil
end

local remotes = {
	citySync = Net.remote("CitySync"),
	cityBuyReply = Net.remote("CityBuySlabReply"),
	placeReply = Net.remote("BusinessPlaceReply"),
	configReply = Net.remote("BusinessConfigReply"),
	staffReply = Net.remote("StaffReply"),
	-- Fired by a building's ProximityPrompt on the server (LTY-23): "open the manage panel".
	manageOpen = Net.remote("ManageOpen"),
}

--- CitySync: { slabs: { [slabId]: true }, cash } — ownership snapshot on join and after a purchase.
local function onCitySync(payload: unknown): ()
	local body = asPayload(payload)
	if body == nil then
		return
	end
	setCashFrom(body)
	-- Slabs: a whitelist of ids this player owns, which the map draws as white dots. Not which
	-- archetype sits on a slab: v1 has no business list payload, so records still come from
	-- BusinessPlaceReply only (gap 2 above).
	local slabs = body.slabs
	if type(slabs) == "table" then
		for slabId, owned in slabs :: { [string]: unknown } do
			if owned == true and type(slabId) == "string" then
				trackOwnedSlab(slabId)
			end
		end
		refreshMap()
	end
end

--- CityBuySlabReply: { ok, reason?, slabId?, price?, cash? }.
local function onCityBuyReply(payload: unknown): ()
	local body = asPayload(payload)
	if body == nil then
		return
	end
	if body.ok == true then
		setCashFrom(body)
		local slabId = payloadString(body, "slabId")
		if slabId ~= nil then
			trackOwnedSlab(slabId)
			refreshMap()
			selectedSlab = slabId
			hud.showAdvisor("Slab bought — place a business on it to start trading.", 4)
		end
	end
end

--- BusinessPlaceReply: { ok, reason?, slabId?, archetype?, cash? }.
local function onPlaceReply(payload: unknown): ()
	local body = asPayload(payload)
	if body == nil then
		return
	end
	if body.ok ~= true then
		return
	end
	setCashFrom(body)
	local slabId = payloadString(body, "slabId")
	local archetypeId = payloadString(body, "archetype")
	if slabId == nil or archetypeId == nil then
		return
	end
	if businesses[slabId] == nil then
		table.insert(businessOrder, slabId)
	end
	businesses[slabId] = defaultRecord(slabId, archetypeId)
	trackOwnedSlab(slabId)
	selectedSlab = slabId
	refreshChips()
	refreshMap()
end

--- BusinessConfigReply: { ok, reason?, slabId?, field?, priceMult?, quality?, stockAuto?, cash? }.
local function onConfigReply(payload: unknown): ()
	local body = asPayload(payload)
	if body == nil or body.ok ~= true then
		return
	end
	setCashFrom(body)
	local slabId = payloadString(body, "slabId")
	if slabId == nil then
		return
	end
	local record = businesses[slabId]
	if record == nil then
		return
	end
	local priceMult = payloadNumber(body, "priceMult")
	local quality = payloadNumber(body, "quality")
	local stockAuto = payloadBoolean(body, "stockAuto")
	if priceMult ~= nil then
		record.priceMult = priceMult
	end
	if quality ~= nil then
		record.quality = quality
	end
	if stockAuto ~= nil then
		record.stockAuto = stockAuto
	end
	selectedSlab = slabId
	managePanel.applyConfig(slabId, priceMult, quality, stockAuto)
	refreshChips()
end

--- StaffReply: { ok, reason?, slabId?, action?, staff?, manager? } — no cash in this payload.
local function onStaffReply(payload: unknown): ()
	local body = asPayload(payload)
	if body == nil or body.ok ~= true then
		return
	end
	local slabId = payloadString(body, "slabId")
	if slabId == nil then
		return
	end
	local record = businesses[slabId]
	if record == nil then
		return
	end
	local staff = payloadNumber(body, "staff")
	local manager = payloadBoolean(body, "manager")
	if staff ~= nil then
		record.staff = staff
	end
	if manager ~= nil then
		record.manager = manager
	end
	selectedSlab = slabId
	managePanel.applyStaff(slabId, staff, manager)
	refreshChips()
end

--- ManageOpen: (slabId, archetypeName?) fired by a building's ProximityPrompt. Opens the panel
--- for that slab — the record this client already tracks, or, when it has never seen one (fresh
--- join: v1 has no business-list payload, gap 2), a §5 default record built from the catalog row
--- the server named. The client only renders; every action still goes through the config/staff
--- remotes and is re-validated against the caller's own profile server-side.
local function onManageOpen(slabId: unknown, archetypeName: unknown): ()
	if type(slabId) ~= "string" or not Net.check.slabId(slabId) then
		return
	end
	local known = businesses[slabId]
	if known ~= nil then
		selectedSlab = slabId
		managePanel.open(known)
		return
	end
	local archetypeId = if type(archetypeName) == "string" then archetypeName else nil
	local archetype = if archetypeId ~= nil then Catalog.get(archetypeId) else nil
	if archetypeId == nil or archetype == nil then
		hud.showAdvisor("That business is not yours to manage.", 4)
		return
	end
	selectedSlab = slabId
	managePanel.open(defaultRecord(slabId, archetypeId))
end

remotes.citySync.OnClientEvent:Connect(onCitySync)
remotes.cityBuyReply.OnClientEvent:Connect(onCityBuyReply)
remotes.placeReply.OnClientEvent:Connect(onPlaceReply)
remotes.configReply.OnClientEvent:Connect(onConfigReply)
remotes.staffReply.OnClientEvent:Connect(onStaffReply)
remotes.manageOpen.OnClientEvent:Connect(onManageOpen)

-- "My Business" tracker: open the panel on the record we know, or coach the player forward.
function openManage(): ()
	local record = selectedRecord()
	if record == nil then
		hud.showAdvisor("No business yet \u{2014} buy a slab, then place your first shop.", 5)
		return
	end
	managePanel.open(record)
end

-- Clock chip: pure local math from the shared clock (phase + countdown to the next 06:00 grid
-- instant). No server round-trip, so it stays correct while offline in the menu.
task.spawn(function()
	while screenGui.Parent ~= nil do
		local now = os.time()
		local phase = ClockLogic.phaseAt(now)
		local countdown = ClockLogic.formatCountdown(ClockLogic.secondsUntilNextSettlement(now))
		hud.setClock(phase, countdown)
		task.wait(CLOCK_TICK_SECONDS)
	end
end)

-- FTUE (§9): one advisor line on the first spawn, 6 s, no popups.
local introShown = false
local function onCharacterAdded(_character: Model): ()
	if introShown then
		return
	end
	introShown = true
	hud.showAdvisor("Welcome to LeonTycoon \u{2014} your first shop is waiting", INTRO_SECONDS)
end

player.CharacterAdded:Connect(onCharacterAdded)
if player.Character ~= nil then
	onCharacterAdded(player.Character)
end

print("[client] UI ready (LeonTycoonUI: Hud + ManagePanel + CityMap)")
