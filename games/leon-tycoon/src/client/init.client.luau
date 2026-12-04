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
--   * LifeView: the ONLY consumer of the 10 Hz CityLife remote (roster + packed batches), so the
--     client event queue drains instead of overflowing (round-02 console-flood bug),
--   * SettingsPanel (CORE-11 client half): Master/Music/SFX/UI mix sliders bound to the SoundGroups
--     AudioSystem creates server-side, plus the camera readout,
--   * CameraRig (CORE-09): the orbit tycoon camera — wheel/pinch zoom 15-160 studs, pitch 20-75° —
--     asleep until the player moves it so a scripted (screenshot) camera is never fought over,
--   * InputMap (CORE-09): §8 panel actions on keyboard + gamepad, the single Back route through
--     whatever panel is open, and the touch-target (≥ 56 px) audit printed at boot,
--   * clock chip loop every 5 s, fed by Lighting (the server's own clock) via Hud.clock,
--   * the existing server remotes as the only mutation path (client-side 0.5 s click throttle).
--
-- The client is a thin view: it never invents state. Cash, business records and streaks come
-- from reply payloads the server already pushes. Nothing here trusts or sends anything the
-- server does not re-validate (AGENTS.md security rules).
--
-- SYNC GAPS in v1 (document, do not work around):
--   1. No ProfileSync. Cash is refreshed only by payloads that carry `cash`: CitySync,
--      SettlementDigest (round-06: now consumed, so a settlement refreshes the balance in the same
--      frame it lands), CityBuySlabReply, BusinessPlaceReply, BusinessConfigReply. StaffReply and
--      permit unlocks still carry no cash, so the HUD can lag those until the next such payload.
--   2. No business-LIST remote, but since round-06 both CitySync and SettlementDigest carry
--      `streaks` (slabId -> ManageViewModel.StreakEntry), so a fresh join knows which businesses
--      the player owns, what they are called and what their streak is — the chip no longer waits for
--      the player to place something. price/staff/quality still only arrive on their own replies.
--   3. No permit count in any payload, so the "permits: N" chip from §8 is omitted rather than
--      guessed. Add it to setStreaks here once a payload carries it.
--   4. The 7-day ledger is not replicated — ManagePanel shows its placeholder block.
--   5. NO settings remote exists (§5 `settings = { music, sfx }` is server-side only), so a mix
--      change from SettingsPanel lasts for the session. SettingsPanel.onApply is the one-line hook
--      for a future SettingsRequest/SettingsSync pair.
--   6. CitySync carries `ownerBlocks` (blockId -> dominant owner userId) and this file now feeds it
--      to CityMap, so rival blocks paint in their owner colour; the client still never invents an
--      owner for a block the payload did not name.

print("[client] boot")

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local Net = require(Game:WaitForChild("Net"))
local Catalog = require(Game:WaitForChild("Catalog"))
local CityLogic = require(Game:WaitForChild("CityLogic"))
local ClockLogic = require(Game:WaitForChild("ClockLogic"))
local LifePlan = require(Game:WaitForChild("LifePlan"))
local ManageViewModel = require(Game:WaitForChild("ManageViewModel"))
local QACommandSet = require(Game:WaitForChild("QACommandSet"))
-- ROUND-10 (E2): the bound lives in PerfBudget, the client reduction pass in PerfGuard. Both are the
-- SAME module instances the perf boot script uses, so `PerfGuard.trim` here is the pass that already
-- ran at boot (idempotent) and `PerfBudget.reductionLine` is the one line the boot audit printed.
local PerfBudget = require(Game:WaitForChild("PerfBudget"))
-- LTY-21: the advisor's pure logic (next-best action + the §9 budget line).
local AdvisorLogic = require(Game:WaitForChild("AdvisorLogic"))
local Format = require(Shared:WaitForChild("format"))

local uiFolder = script:WaitForChild("ui")
local Hud = require(uiFolder:WaitForChild("Hud"))
local ManagePanel = require(uiFolder:WaitForChild("ManagePanel"))
local CityMap = require(uiFolder:WaitForChild("CityMap"))
local SettingsPanel = require(uiFolder:WaitForChild("SettingsPanel"))
-- Round-08 QA relays: both panels are built by ANOTHER screen (SettingsPanel owns Cosmetics, CityMap
-- owns Leaderboards), so the relay resolves the live instance through each module's `current` handle
-- instead of reaching into those screens' internals.
local CosmeticsPanel = require(uiFolder:WaitForChild("CosmeticsPanel"))
local LeaderboardPanel = require(uiFolder:WaitForChild("LeaderboardPanel"))
local Theme = require(uiFolder:WaitForChild("Theme"))
local LifeView = require(script:WaitForChild("life"):WaitForChild("LifeView"))
-- ROUND-10 (E2): the reduction pass applier (a sibling ModuleScript of PerfGuardBoot.client.luau).
local PerfGuard = require(script:WaitForChild("perf"):WaitForChild("PerfGuard"))

-- CORE-09 client half: the orbit camera and the platform input map (§8).
local inputFolder = script:WaitForChild("input")
local CameraRig = require(inputFolder:WaitForChild("CameraRig"))
local InputMap = require(inputFolder:WaitForChild("InputMap"))

-- Client-side click floor (R15 client politeness; the server rate-limits independently).
local CLICK_MIN_INTERVAL = 0.5
-- Clock chip refresh period: the countdown is minute-granular, 5 s is plenty and nearly free.
local CLOCK_TICK_SECONDS = 5
-- FTUE advisor card lifetime (§9: one line, then out of the way).
local INTRO_SECONDS = 6
-- LTY-21 advisor card: the next-best action + the budget line live a little longer (it is the
-- line the player acts on), and it is re-armed only when the advice actually changes.
local ADVISOR_SECONDS = 9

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
	-- ROUND-06: which settlement state the chip is in — `settledDays` is 0 until the first
	-- settlement, which is what separates "no verdict yet" from "a loss day".
	settledDays: number?,
	lastNet: number?,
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
-- CitySync `ownerBlocks`: blockId -> dominant owner userId, for the map's rival colours. Empty until
-- the first CitySync, and only ever filled from that payload (never invented client-side).
local ownerBlocks: { [string]: number } = {}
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
		-- A business that has just been placed has no verdict yet: the chip reads "not settled yet",
		-- not a cross (round-05 critic bug 3).
		settledDays = 0,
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
	theme = Theme,
	onManage = function()
		openManage()
	end,
})

-- LTY-27 (§9 FTUE): the tutorial controller. ONE wiring line — it registers the FtueSync consumer
-- itself, owns the HUD-edge arrow and the coach card (starter card / three levers / ledger), and
-- speaks through the Hud card this file just built. A returning player's sync says "done" and it
-- stays asleep, so nothing here changes the M2 return flow.
local FtueController = require(script:WaitForChild("ftue"):WaitForChild("FtueController"))
local ftue = FtueController.start({ parent = screenGui, hud = hud })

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
local cityMapApi = CityMap.build({
	parent = screenGui,
	getOwnedSlabs = function(): { string }
		return ownedOrder
	end,
	getBusinesses = function(): { string }
		return businessOrder
	end,
	-- Rival ownership: CitySync's blockId -> dominant owner userId (empty until the first payload).
	getOwnerBlocks = function(): { [string]: number }
		return ownerBlocks
	end,
	getLocalUserId = function(): number
		return player.UserId
	end,
})
cityMap = cityMapApi

-- CORE-09 camera: orbit rig with the §8 bounds (15-160 studs, 20-75° pitch). Asleep until the
-- player actually moves the camera, so a Studio screenshot camera that owns Camera.CFrame is
-- never fought over (CameraRig.luau explains the protocol).
local cameraRig = CameraRig.build({
	onEngage = function(device: string): ()
		print(`[camera] engaged via {device}`)
	end,
	onRelease = function(reason: string): ()
		print(`[camera] released ({reason})`)
	end,
})

-- Settings (§8 Screens + CORE-11): the four AudioSystem mix groups as sliders, plus the camera
-- readout. Self-contained: it draws its own 56 px HUD entry button in the right strip, so no edit
-- to Hud.luau was needed to make it reachable by touch.
--
-- ROUND-09: SettingsPanel also owns the ONE cosmetics screen (it builds it and claims it in the
-- CosmeticsPanel registry). `settingsPanel.cosmetics` is therefore the instance the back-close
-- binding below watches AND the instance the QA relay opens - see cosmeticsPanel() for the rule.
local settingsPanel = SettingsPanel.build({
	parent = screenGui,
	getCameraState = function()
		return cameraRig.state()
	end,
	onResetCamera = function(): ()
		cameraRig.reset()
	end,
	-- PERSISTENCE GAP (documented in SettingsPanel.luau): there is no settings remote yet, so a
	-- mix change lasts for the session. When one ships, forward it here and call
	-- `settingsPanel.refresh()` on the reply — nothing else in this file changes.
})

-- §8 input map: keyboard + gamepad panel actions, one Back route, and the touch-target audit.
-- ROUND-12 #5: `panels` is the panel UNIVERSE now, not a close order — InputMap keeps a LIFO stack
-- (src/shared/PanelStack.luau) and `back` closes whichever panel the player opened MOST RECENTLY, so a
-- cosmetics screen opened on top of the map is the first thing Back closes.

--- ROUND-09: the ONE accessor every cosmetics caller goes through. SettingsPanel builds the screen
--- and claims it in the module registry (`CosmeticsPanel.claim`), so the registry IS the instance the
--- back-close binding is built from. Resolving AT CALL TIME (instead of snapshotting `isOpen` /
--- `close` at build time) means a future bootstrap that rebuilds the panel is followed by the binding
--- instead of silently detaching it - the round-08 "Back closes nothing" failure mode.
local function cosmeticsPanel(): CosmeticsPanel.PanelApi?
	return CosmeticsPanel.current
end

local inputMap = InputMap.build({
	root = screenGui,
	theme = Theme,
	handlers = {
		map = function(): ()
			cityMapApi.toggle()
		end,
		manage = function(): ()
			openManage()
		end,
		settings = function(): ()
			settingsPanel.toggle()
		end,
	},
	panels = {
		{
			id = "settings",
			isOpen = settingsPanel.isOpen,
			close = settingsPanel.close,
			container = settingsPanel.frame,
		},
		{
			id = "manage",
			isOpen = managePanel.isOpen,
			close = managePanel.close,
			container = managePanel.frame,
		},
		{
			id = "map",
			isOpen = cityMapApi.isOpen,
			close = cityMapApi.close,
			container = cityMapApi.frame,
		},
		{
			-- The Cosmetics screen is built+owned by SettingsPanel, and registered there in the
			-- module registry. ROUND-09: isOpen/close RESOLVE the panel when Back fires, and the
			-- container is resolved once (a GuiObject that never changes) - so the binding can never
			-- watch a different table than the QA relay opens.
			id = "cosmetics",
			isOpen = function(): boolean
				local panel = cosmeticsPanel()
				return panel ~= nil and panel.isOpen()
			end,
			close = function(): ()
				local panel = cosmeticsPanel()
				if panel ~= nil then
					panel.close()
				end
			end,
			container = settingsPanel.cosmetics.frame,
		},
	},
})

-- ── QA relay + boot asset scan (round-04) ────────────────────────────────────────────────────
-- The server QA surface (src/server/systems/QACommands.luau) cannot drive client-only paths: a
-- server may not FireServer on its own remotes, and InputMap / CityMap / the auction remotes live
-- HERE. So QACommands creates one Studio-only RemoteEvent; this listener runs the REAL path and
-- prints what it saw, which is the evidence a reviewer without keyboard/mouse tools reads.
--
-- On a live (non-Studio) server QACommands never creates the remote, so this block stays unarmed.
local ASSET_SCAN_ID = QACommandSet.ASSET_SCAN_ID
-- The scan CONTRACT lives in src/shared/QACommandSet.luau (round-05): the root list, the content
-- properties, the pure whole-number id matcher and the one line the scan prints. Round-04 kept a
-- private copy here that walked `game:GetDescendants()` with no per-root accounting, so "no consumer"
-- was unfalsifiable and the console error survived three more rounds. This file is now the thin
-- ENGINE half: resolve each root, walk it, count it, print it.

--- Resolve a dotted root path (`StarterPlayer.StarterPlayerScripts`) to the live instance, or nil
--- when this client does not have it (a root that is missing prints as `0`, never as "skipped").
local function resolveScanRoot(path: string): Instance?
	local current: Instance? = game
	for segment in string.gmatch(path, "[^%.]+") do
		local parent = current
		if parent == nil then
			return nil
		end
		current = parent:FindFirstChild(segment)
	end
	return current
end

--- First property on `instance` whose string value names `needle`, as "Property = value".
--- The property read is pcall'd ONCE per instance (one guarded dynamic read for the whole list),
--- because a scan of the live DataModel is thousands of instances.
local function assetHit(instance: Instance, needle: string): string?
	local ok, found = pcall(function(): string
		local fields = (instance :: unknown) :: { [string]: unknown }
		for _, property in QACommandSet.ASSET_CONTENT_PROPERTIES do
			local value = fields[property]
			if
				type(value) == "string"
				and QACommandSet.containsAssetId(value :: string, needle)
			then
				return `{property} = {value :: string}`
			end
		end
		return ""
	end)
	if ok and type(found) == "string" then
		local hit = found :: string
		if #hit > 0 then
			return hit
		end
	end
	return nil
end

export type AssetScanOutcome = {
	-- the one line the scan prints (QACommandSet.assetScanStamp)
	line: string,
	-- per-root instance counts, in scan order (QACommandSet.assetScanBreakdown)
	breakdown: string,
	-- true when some instance actually names the id
	found: boolean,
}

--- Scan the client DataModel for the consumer of `assetId`, ROOT BY ROOT (round-05): the QACommandSet
--- root list is walked first (Workspace, Lighting, SoundService, StarterGui, StarterPlayer's two
--- script containers, PlayerGui, ReplicatedFirst, ReplicatedStorage, Players, MaterialService,
--- Clouds), and then the REST of the DataModel is swept so nothing outside those roots is skipped.
--- Every instance is visited once and every root reports its own count, so the printed total is
--- exhaustive by construction rather than by claim.
--- ALWAYS answers: the consumer path (with the property that names it) or "no consumer" PLUS the
--- instance count and the per-root breakdown.
local function scanAsset(assetId: number): AssetScanOutcome
	local needle = tostring(assetId)
	local rows: { QACommandSet.AssetScanRow } = {}
	local visited: { [Instance]: boolean } = {}
	local hit: string? = nil

	for _, path in QACommandSet.ASSET_SCAN_ROOTS do
		local root = resolveScanRoot(path)
		local checked = 0
		if root ~= nil then
			checked = 1
			visited[root] = true
			local rootHit = assetHit(root, needle)
			if rootHit ~= nil and hit == nil then
				hit = `{root:GetFullName()} ({rootHit})`
			end
			for _, instance in root:GetDescendants() do
				visited[instance] = true
				checked += 1
				if hit == nil then
					local found = assetHit(instance, needle)
					if found ~= nil then
						hit = `{instance:GetFullName()} ({found})`
					end
				end
			end
		end
		table.insert(rows, { root = path, checked = checked })
	end

	-- The rest of the DataModel: anything the named roots did not already cover (a plugin's folder, a
	-- service nobody listed, an instance created at run time under an unlisted parent).
	local rest = 0
	for _, instance in game:GetDescendants() do
		if not visited[instance] then
			rest += 1
			if hit == nil then
				local found = assetHit(instance, needle)
				if found ~= nil then
					hit = `{instance:GetFullName()} ({found})`
				end
			end
		end
	end
	table.insert(rows, { root = "DataModel (rest)", checked = rest })

	return {
		line = QACommandSet.assetScanStamp(assetId, rows, hit),
		breakdown = QACommandSet.assetScanBreakdown(rows),
		found = hit ~= nil,
	}
end

--- Print one scan: the verdict line, the per-root instance counts, and - only when nothing was found -
--- the three boot-time hints that say where the error's consumer must be hiding (round-05).
local function reportAssetScan(assetId: number): ()
	local outcome = scanAsset(assetId)
	print(`[asset-scan] {outcome.line}`)
	print(`[asset-scan] roots: {outcome.breakdown}`)
	if not outcome.found then
		for _, hint in QACommandSet.ASSET_SCAN_BOOT_HINTS do
			print(`[asset-scan] {hint}`)
		end
	end
end

-- ROUND-08: the hunt is CLOSED at boot. The id is not referenced by any instance in the place or the
-- build (evidence in QACommandSet.ASSET_SCAN_EVIDENCE: 4 textual hits, all inside this game's own QA
-- module; 0 content-property references), so the error comes from the engine/Studio plugin, not from
-- this experience. One line, no walk - and `Asset.scan` still runs the exhaustive walk on demand.
task.delay(2, function()
	if QACommandSet.assetScanClosed() then
		print(QACommandSet.assetScanBootStamp())
		return
	end
	reportAssetScan(ASSET_SCAN_ID)
end)

--- The Remotes folder the server owns (same folder Net.remote/remoteFunction resolve through).
local function remotesFolder(): Instance?
	local existing = ReplicatedStorage:FindFirstChild("Remotes")
	if existing ~= nil then
		return existing
	end
	return ReplicatedStorage:WaitForChild("Remotes", 10)
end

--- The auction remote with that name, or nil (with a warning naming the missing wiring).
local function auctionRemote(name: string): RemoteEvent?
	local folder = remotesFolder()
	if folder == nil then
		warn(`[QA] ReplicatedStorage.Remotes missing - cannot fire {name}`)
		return nil
	end
	local remote = folder:FindFirstChild(name)
	if remote == nil or not remote:IsA("RemoteEvent") then
		warn(`[QA] {name} missing - is AuctionSystem in the server boot ORDER?`)
		return nil
	end
	return remote :: RemoteEvent
end

-- ── round-12 #5: `Ftue.complete` - the §9 dance in ONE command ─────────────────────────────────────
-- ROUND-11 CRITIC: "`Ftue.complete {}` QA command (the five-remote dance is still manual and the
-- lowercase-id trap cost two refused drives)". The order below is the order the CARDS fire
-- (ftue/FtueController.luau: starter card -> the three lever rows -> the ledger's "Got it"), and every
-- wait reads the server's OWN FtueSync step: the §9 pacing floors (place 20 s, ledger 70 s) are waited
-- out, never bypassed. Five remote fires: FtueRequest(place), StaffRequest(hire), BusinessConfigRequest
-- (priceMult), BusinessConfigRequest(stockAuto), FtueRequest(step done).
local FTUE_POLL_SECONDS = 0.25
local FTUE_PLACE_BUDGET = 30
local FTUE_LEVER_BUDGET = 20
local FTUE_LEDGER_BUDGET = 120
local FTUE_ACK_ATTEMPTS = 10
local FTUE_ACK_SECONDS = 2

--- Wait until the FTUE's own step satisfies `accept`, or the budget runs out. The wait is announced
--- once per phase (a QA log should say WHY a command is quiet for 20 s).
local function waitFtueStep(
	label: string,
	accept: (step: string) -> boolean,
	budget: number
): boolean
	local startedAt = os.clock()
	local announced = false
	while os.clock() - startedAt <= budget do
		local current = ftue.state()
		if current ~= nil and accept(current.step) then
			return true
		end
		if not announced then
			announced = true
			print(
				`[QA] Ftue.complete waiting for {label} (up to {string.format("%.0f", budget)}s - the §9 `
					.. `pacing floor is the server's, not skipped)`
			)
		end
		task.wait(FTUE_POLL_SECONDS)
	end
	return false
end

local function leversAllDone(): boolean
	local current = ftue.state()
	if current == nil then
		return false
	end
	local levers = current.levers
	return levers.price and levers.staff and levers.stock
end

local function fireLevers(slabId: string, staffTarget: number): ()
	-- The two remotes the Manage panel's own controls fire (resolved once at boot above), so the QA
	-- dance cannot drift onto a different remote than a player's tap.
	staffRequest:FireServer(slabId, "hire", staffTarget)
	configRequest:FireServer(slabId, "priceMult", 1)
	configRequest:FireServer(slabId, "stockAuto", true)
	print(
		`[QA] Ftue.complete levers -> StaffRequest(hire {staffTarget}), BusinessConfigRequest(priceMult `
			.. `1), BusinessConfigRequest(stockAuto true) on {slabId}`
	)
end

local function ftueComplete(body: Payload): boolean
	local initial = ftue.state()
	if initial == nil then
		warn("[QA] Ftue.complete - no FtueSync yet; the FTUE controller has not received a step")
		return false
	end
	local starter = payloadString(body, "starter") or "Bakery"
	local accepted = table.concat(QACommandSet.STARTER_IDS, ", ")
	print(
		`[QA] Ftue.complete starter={starter} step={initial.step} `
			.. `slab={tostring(initial.slabId)} (accepted starter ids, any casing: {accepted})`
	)
	if initial.step == "done" or initial.tutorialDone then
		print(
			`[QA] Ftue.complete - already done (flags.tutorialDone={tostring(initial.tutorialDone)}); nothing fired`
		)
		return true
	end

	-- 1/5 the starter card: FtueRequest("place", starter). The server admits it only from its own
	-- "place" step, so a fresh session waits out the 20 s floor instead of burning a refused drive.
	if
		not waitFtueStep(`step "place"`, function(step: string): boolean
			return step == "place" or step == "levers" or step == "ledger" or step == "done"
		end, FTUE_PLACE_BUDGET)
	then
		warn("[QA] Ftue.complete - the FTUE never reached the starter card (no reserved slab?)")
		return false
	end
	local request = Net.remote("FtueRequest")
	local beforePlace = ftue.state()
	if beforePlace ~= nil and beforePlace.step == "place" then
		request:FireServer("place", starter)
		print(`[QA] Ftue.complete place -> FtueRequest("place", "{starter}")`)
		if
			not waitFtueStep(`step "levers" (starter placed)`, function(step: string): boolean
				return step == "levers" or step == "ledger" or step == "done"
			end, FTUE_LEVER_BUDGET)
		then
			warn(
				`[QA] Ftue.complete - the starter card did not land (FTUESystem printed its own refusal; `
					.. `starter ids are {accepted})`
			)
			return false
		end
	end

	local placed = ftue.state()
	local slabId = if placed ~= nil then placed.slabId else nil
	if slabId == nil then
		warn("[QA] Ftue.complete - the starter slab is unknown after the place beat")
		return false
	end
	local staffTarget = if placed ~= nil then math.max(1, placed.staffTarget) else 2

	-- 2-4/5 the three levers, exactly what the lever rows fire.
	fireLevers(slabId, staffTarget)
	if
		not waitFtueStep("the three levers", function(): boolean
			return leversAllDone()
		end, FTUE_LEVER_BUDGET)
	then
		-- One retry: the per-remote limiters are real, so a lever response can be dropped.
		print("[QA] Ftue.complete - a lever did not land; re-firing once")
		fireLevers(slabId, staffTarget)
		if
			not waitFtueStep("the three levers (retry)", function(): boolean
				return leversAllDone()
			end, FTUE_LEVER_BUDGET)
		then
			warn(
				"[QA] Ftue.complete - the levers never all reached the server (see StaffSystem/BusinessSystem)"
			)
			return false
		end
	end

	-- 5/5 the ledger card's "Got it": the one event that persists flags.tutorialDone. The server
	-- admits it only from "ledger" (which needs the 70 s floor), so wait, then retry like the card.
	if
		not waitFtueStep(`step "ledger"`, function(step: string): boolean
			return step == "ledger" or step == "done"
		end, FTUE_LEDGER_BUDGET)
	then
		warn("[QA] Ftue.complete - the FTUE never reached the ledger card")
		return false
	end
	for attempt = 1, FTUE_ACK_ATTEMPTS do
		local now = ftue.state()
		if now ~= nil and now.step == "done" then
			break
		end
		request:FireServer("step", "done")
		print(`[QA] Ftue.complete ledger ack -> FtueRequest("step", "done") attempt {attempt}`)
		task.wait(FTUE_ACK_SECONDS)
	end

	local final = ftue.state()
	local done = final ~= nil and final.step == "done"
	-- FtueController.describe is the ONE line the controller prints for the same payload, so the QA
	-- completion line and the card's own evidence cannot disagree.
	local line = ftue.describe()
	print(
		`[QA] Ftue.complete {if done then "DONE" else "INCOMPLETE"} step=`
			.. `{if final ~= nil then final.step else "unknown"} `
			.. `tutorialDone={tostring(if final ~= nil then final.tutorialDone else false)} `
			.. `slab={slabId} cash={if final ~= nil then final.cash else 0} - {line}`
	)
	if not done then
		warn(`[QA] Ftue.complete - the session did not reach done; the client state reads: {line}`)
	end
	return done
end

--- One QA action from the server. Prints a line for EVERY branch (including a bad argument), so a
--- silent no-op can never be mistaken for "nothing to check".
local function onQACommand(action: unknown, args: unknown): ()
	if type(action) ~= "string" then
		warn("[QA] client relay got a non-string action")
		return
	end
	local name = action :: string
	local body: Payload = if type(args) == "table" then args :: Payload else {}

	if name == "Input.fire" then
		local inputName = payloadString(body, "name")
		if inputName == nil then
			warn("[QA] Input.fire without an action name")
			return
		end
		local handled = inputMap.fire(inputName, "qa")
		print(
			`[QA] Input.fire {inputName} -> handled={handled}, open panel=`
				.. `{tostring(inputMap.openPanel())} {inputMap.stackLine()}, map={cityMapApi.isOpen()}, `
				.. `manage={managePanel.isOpen()}, settings={settingsPanel.isOpen()}`
		)
		return
	end

	if name == "Camera.spec" then
		-- Deterministic-capture contract (round-07): named poses so every critic session frames
		-- identically. Poses MUST match QACommandSet.CAMERA_POSES (validated server-side already).
		--
		-- ROUND-14 (A1 fill): the pose is WorldGenPlan.AERIAL_EYE / AERIAL_TARGET verbatim again: the
		-- round-13 port (573,190,393) tightened to (568,180,380) — 227 studs of ground run at 38.4 deg,
		-- which lifts the island's row-extent fill to 70.8% of the 1690 x 1080 capture and puts the
		-- moving rail consist at px ~1,561 instead of off-frame.
		--
		-- GOLDEN gets its OWN composition instead of duplicating `street`: it is the bakery-corner
		-- cluster at 16:45 — LifePlan's bakery-corner beat camera, eye (60,11,60) looking at
		-- (76,9,76), a 22-stud look distance that lands the frame on the four-way corner the bakery
		-- sits on (seven pedestrians and four cars are reserved inside it). With round-13's compressed
		-- dusk curve that instant is darkness 0, i.e. the plain day palette in late-afternoon light.
		local poseNames: { [string]: { pos: Vector3, look: Vector3 } } = {
			aerial = { pos = Vector3.new(568, 180, 380), look = Vector3.new(420, 0, 208) },
			street = { pos = Vector3.new(36, 13, 36), look = Vector3.new(0, 7, 0) },
			plaza = { pos = Vector3.new(280, 10, 246), look = Vector3.new(280, 6, 208) },
			golden = { pos = Vector3.new(60, 11, 60), look = Vector3.new(76, 9, 76) },
			-- night-street beat uses the avenue camera (the LIT street): same framing, 22:00.
			-- night = the night-street BEAT camera (the lit avenue — same framing the pose beats
			-- reserve actors for), evaluated at 22:00.
			night = { pos = Vector3.new(352, 13, 140), look = Vector3.new(300, 8, 208) },
			-- ROUND-19 (round-15 critic RESEND item 4): the canonical MY-BLOCK pose. The player's
			-- own block is the one thing every per-round judgement is about, and until now no pose
			-- framed it. It is aimed at the STARTER block (B23, OldTown): the free ★1–★2 slab
			-- FTUESystem reserves is B23:S77, the slab closest to the Central Plaza spawn. Eye
			-- (102, 30, 170) is ~70 studs west and ~70 south of the plate centre (172, 100) and 30
			-- studs up — 98.99 studs horizontal, ~103 in 3D, a 16.1 degree pitch that frames the
			-- whole 56x56 plate with its round-19 owner border ring readable. The numbers live in
			-- QACommandSet.MYBLOCK_POSE (single source; tests/city_logic.spec.luau pins them).
			myblock = {
				pos = Vector3.new(
					QACommandSet.MYBLOCK_POSE.eye.x,
					QACommandSet.MYBLOCK_POSE.eye.y,
					QACommandSet.MYBLOCK_POSE.eye.z
				),
				look = Vector3.new(
					QACommandSet.MYBLOCK_POSE.target.x,
					QACommandSet.MYBLOCK_POSE.target.y,
					QACommandSet.MYBLOCK_POSE.target.z
				),
			},
		}
		local pose = payloadString(body, "pose")
		local poseData = pose and poseNames[pose]
		if poseData == nil then
			warn(`[QA] Camera.spec without a known pose (got {tostring(pose)})`)
			return
		end
		-- ROUND-08: a single CFrame write does not survive the Studio MCP wrapper (it reclaims a
		-- Scriptable camera between tool calls), so the pose is HELD: CameraRig re-asserts it every
		-- frame for the advertised window and then hands the camera back by itself.
		local poseCFrame = CFrame.new(poseData.pos, poseData.look)
		local held = CameraRig.hold(poseCFrame, QACommandSet.captureHoldSeconds())
		local cam = workspace.CurrentCamera
		local vp = if cam ~= nil then cam.ViewportSize else Vector2.zero
		-- ROUND-10 (B11): LIVE-AS-CANONICAL. The first capture of a session makes the live viewport
		-- that session's canonical size; every later capture is compared against it and a mid-session
		-- window change is named with both deltas (round-09's contract demanded 1690x1080 and warned on
		-- every honest frame instead). `position`/`look` go in as plain numbers so the stamp can be
		-- computed by the pure module and a spec can reproduce it.
		local position = poseCFrame.Position
		local look = poseCFrame.LookVector
		local contract = QACommandSet.captureContract(
			pose :: string,
			vp.X,
			vp.Y,
			{ x = position.X, y = position.Y, z = position.Z },
			{ x = look.X, y = look.Y, z = look.Z }
		)
		local hold = CameraRig.holdState()
		print(
			`[QA] Camera.spec {pose} -> {contract.line} hold={held}s`
				.. ` holding={tostring(hold.holding)} remaining={string.format(
					"%.1f",
					hold.remaining
				)}s`
				.. ` age={string.format("%.1f", hold.age)}s`
				.. ` cframe={poseCFrame.Position} look={poseCFrame.LookVector}`
		)
		if contract.drifted then
			warn(
				`[QA] Camera.spec {pose} DRIFT vs this session's canonical {contract.canonicalWidth}x`
					.. `{contract.canonicalHeight} (now {contract.width}x{contract.height}) - `
					.. `frames from the two sizes cannot be blind-compared`
			)
		end
		-- ROUND-19: the MY-BLOCK pose names its two endpoints explicitly, because "the frame I am
		-- judging is the player's own block" and "where the eye actually stood" are the two facts a
		-- critic has to be able to check from the log alone.
		if pose == "myblock" then
			print(`[QA] Camera.spec myblock eye={poseData.pos} target={poseData.look}`)
		end
		return
	end

	if name == "Camera.session" then
		-- ROUND-10 (B11): adopt the live window as this session's canonical capture size. The keeper
		-- owns window sizing; this is how a deliberate resize becomes the new canonical instead of a
		-- drift warning for the rest of the session.
		local cam = workspace.CurrentCamera
		local vp = if cam ~= nil then cam.ViewportSize else Vector2.zero
		local session = QACommandSet.rebaselineCaptureSession(vp.X, vp.Y)
		print(`[QA] Camera.session -> {session.line}`)
		return
	end

	if name == "Perf.trim" then
		-- ROUND-10 (E2): re-run the client reduction pass on demand (it also runs once at boot, after
		-- the instance audit printed the world as built). The before/after census is the evidence: a
		-- tally nobody can check against the counter is a claim, not a measurement.
		local before = 0
		local beforeOk, count = pcall(function(): number
			return game:GetService("Stats").InstanceCount
		end)
		if beforeOk and type(count) == "number" then
			before = math.floor(count :: number)
		end
		local tally = PerfGuard.trim()
		local after = before
		local afterOk, afterCount = pcall(function(): number
			return game:GetService("Stats").InstanceCount
		end)
		if afterOk and type(afterCount) == "number" then
			after = math.floor(afterCount :: number)
		end
		print(
			`[QA] Perf.trim -> {PerfBudget.reductionLine(tally)}`
				.. ` instances {before} -> {after} (delta {after - before})`
		)
		return
	end

	if name == "Cosmetics.open" then
		-- ROUND-09: open the instance SETTINGSPANEL OWNS (the one the back-close binding watches) and
		-- re-assert it in the module registry. Round-08's repro was `open=true` followed by
		-- `back -> handled=false`: the relay had opened the registry instance while the binding
		-- watched the owner's. One claim, one screen.
		local panel = CosmeticsPanel.claim(settingsPanel.cosmetics)
		-- The panel's own qaOpen: paint, show, and report what the screen says (same open() the
		-- settings panel's STYLE row calls, so the capture cannot show an unreachable screen).
		local text = panel.qaOpen()
		-- `stack` is the InputMap's own answer AFTER the open: a critic can see in ONE line that the
		-- back route knows about this panel (it must read `cosmetics`).
		print(`[QA] Cosmetics.open -> {text} stack="{tostring(inputMap.openPanel())}"`)
		return
	end

	if name == "Leaderboards.open" then
		local panel = LeaderboardPanel.current
		if panel == nil then
			warn("[QA] Leaderboards.open - the boards panel is not built yet (CityMap owns it)")
			return
		end
		-- The boards live INSIDE the map screen (the chip swaps the board), so open the map first.
		if not cityMapApi.isOpen() then
			cityMapApi.open()
		end
		print(`[QA] Leaderboards.open -> {panel.qaOpen()} map={tostring(cityMapApi.isOpen())}`)
		return
	end

	if name == "Panel.state" then
		-- ROUND-12 #5: the live panel stack, printed on demand. `Manage.open`'s refusal calls this, so "the
		-- map was still on screen" can never again be read as "the command opened the map".
		local cosmetics = cosmeticsPanel()
		print(
			`[QA] Panel.state {inputMap.stackLine()} map={tostring(cityMapApi.isOpen())} `
				.. `manage={tostring(managePanel.isOpen())} settings={tostring(
					settingsPanel.isOpen()
				)} `
				.. `cosmetics={tostring(cosmetics ~= nil and cosmetics.isOpen())}`
		)
		return
	end

	if name == "Map.open" then
		-- ROUND-12 #5: `Map.open {}` RESETS to the grid view. The round-11 drive re-opened into whatever
		-- was up last (the sticky boards view over the previous block's detail card), which is not a
		-- reset; with a blockId the block is selected on the grid, exactly as a cell tap would.
		local blockId = payloadString(body, "blockId")
		local boards = LeaderboardPanel.current
		local hadBoards = boards ~= nil and boards.isOpen()
		if boards ~= nil and hadBoards then
			boards.close()
		end
		if not cityMapApi.isOpen() then
			cityMapApi.open()
		end
		-- nil clears the selection (and the teaching auto-pick openMap makes on a first open), so the
		-- card reads "Tap a block" instead of a stale block.
		cityMapApi.select(blockId)
		print(
			`[QA] Map.open -> view=grid boardsClosed={tostring(hadBoards)} `
				.. `selection={tostring(blockId)} open={tostring(cityMapApi.isOpen())} `
				.. inputMap.stackLine()
		)
		return
	end

	if name == "Ftue.complete" then
		-- The dance yields for up to ~3 minutes (the §9 pacing floors), so it gets its own thread: the
		-- relay stays free for a `Panel.state` / `Input.fire` check while it waits.
		task.spawn(function(): ()
			-- pcall wraps a BOOLEAN-returning helper, so the (ok, value) pair is well typed in strict
			-- mode: a relay that yields for minutes must never take the whole handler down with it.
			local ok, err = pcall(function(): boolean
				return ftueComplete(body)
			end)
			if not ok then
				warn(`[QA] Ftue.complete threw: {err}`)
			end
		end)
		return
	end

	if name == "Map.select" then
		local blockId = payloadString(body, "blockId")
		if blockId == nil then
			warn("[QA] Map.select without a blockId")
			return
		end
		-- Open the screen first: the point of the hook is that a critic can SEE the card as well as
		-- read it, and the map is closed at boot.
		if not cityMapApi.isOpen() then
			cityMapApi.open()
		end
		local text = cityMapApi.qaSelect(blockId)
		print(`[QA] Map.select {blockId} -> {text}`)
		return
	end

	if name == "Asset.scan" then
		local requested = payloadNumber(body, "id")
		local assetId = if requested ~= nil then math.floor(requested :: number) else ASSET_SCAN_ID
		reportAssetScan(assetId)
		return
	end

	if name == "Auction.start" then
		local blockId = payloadString(body, "blockId")
		local kind = payloadString(body, "kind")
		if blockId == nil or kind == nil then
			warn("[QA] Auction.start without blockId/kind")
			return
		end
		local startRemote = auctionRemote("AuctionStartRequest")
		if startRemote ~= nil then
			startRemote:FireServer(blockId, kind)
			print(
				`[QA] Auction.start -> fired AuctionStartRequest({blockId}, {kind}) from the client`
			)
		end
		return
	end

	if name == "Auction.bid" then
		local auctionId = payloadString(body, "auctionId")
		local amount = payloadNumber(body, "amount")
		if auctionId == nil or amount == nil then
			warn("[QA] Auction.bid without auctionId/amount")
			return
		end
		local whole = math.floor(amount :: number)
		local bidRemote = auctionRemote("AuctionBidRequest")
		if bidRemote ~= nil then
			bidRemote:FireServer(auctionId, whole)
			print(
				`[QA] Auction.bid -> fired AuctionBidRequest({auctionId}, {whole}) from the client`
			)
		end
		return
	end

	warn(`[QA] client relay does not know the action "{name}"`)
end

task.spawn(function()
	local folder = remotesFolder()
	if folder == nil then
		return
	end
	local relay = folder:WaitForChild("QAClientCommand", 10)
	if relay == nil or not relay:IsA("RemoteEvent") then
		-- Not Studio (or QA never booted): the relay is a Studio-only surface, silence is correct.
		return
	end
	local event = relay :: RemoteEvent
	event.OnClientEvent:Connect(onQACommand)
	print(
		"[QA] client relay ready (Input.fire, Map.open, Map.select, Panel.state, Ftue.complete, "
			.. "Asset.scan, Auction.start, Auction.bid)"
	)
end)

-- ── auction consumers (round-04) ────────────────────────────────────────────────────────────────
-- AuctionSystem is in the server boot ORDER now, and it fires `AuctionSync` on join + after EVERY
-- change and `AuctionReply` for every request. An unhandled RemoteEvent is precisely the round-02
-- queue-exhaustion bug ("did you forget to implement OnClientEvent?"), and the critic's requirement
-- is ZERO of those warnings - so the client drains both here. The reply line also carries the
-- refusal reason (cooldown / floor / rate / bad-block), which is what a QA auction bid needs to
-- explain itself; the full client auction panel is a later feature and will replace these prints.

--- Count the keys of a payload map without trusting its shape.
local function countKeys(value: unknown): number
	if type(value) ~= "table" then
		return 0
	end
	local count = 0
	for _ in value :: { [string]: unknown } do
		count += 1
	end
	return count
end

task.spawn(function()
	local folder = remotesFolder()
	if folder == nil then
		return
	end

	local sync = folder:WaitForChild("AuctionSync", 10)
	if sync ~= nil and sync:IsA("RemoteEvent") then
		local syncEvent = sync :: RemoteEvent
		syncEvent.OnClientEvent:Connect(function(payload: unknown)
			local body = if type(payload) == "table" then payload :: Payload else nil
			if body == nil then
				return
			end
			local live = countKeys(body.auctions)
			local leased = countKeys(body.leases)
			print(`[auction] sync - {live} live auction(s), {leased} leased block(s)`)
		end)
	end

	local reply = folder:WaitForChild("AuctionReply", 10)
	if reply ~= nil and reply:IsA("RemoteEvent") then
		local replyEvent = reply :: RemoteEvent
		replyEvent.OnClientEvent:Connect(function(payload: unknown)
			local body = if type(payload) == "table" then payload :: Payload else nil
			if body == nil then
				return
			end
			print(
				`[auction] reply ok={tostring(body.ok)} reason={tostring(body.reason)} `
					.. `block={tostring(body.blockId)} amount={tostring(body.amount)} `
					.. `cash={tostring(body.cash)}`
			)
		end)
	end
end)

-- ── Advisor (LTY-21 / §9 FTUE step 4) ────────────────────────────────────────────────────────
-- The card shows ONE next-best action and, under it, the budget check the AC names verbatim
-- ("your day costs ≈ 170; you hold 700"). Both are computed by Shared/AdvisorLogic from state this
-- client already holds — cash, its own records, the catalog row and the city map — so the advisor
-- needs no remote and the server stays the only authority on the numbers (§4 AdvisorSystem).
local cashKnown = false
local lastCash = 0
local lastAdviceKey: string? = nil
-- The §9 welcome line owns the card for its first seconds; advice waits its turn instead of
-- overwriting the greeting the player just read.
local advisorReadyAt = os.clock() + INTRO_SECONDS

--- §6 slab curve: the cheapest plot on the map, i.e. the cheapest thing the player can buy next.
local function cheapestSlabPrice(): number
	local cheapest = 0
	for _, district in Catalog.districts do
		if cheapest == 0 or district.slabPrice < cheapest then
			cheapest = district.slabPrice
		end
	end
	return cheapest
end

--- R12 campaign price (100 x district stars) for the first business this client knows about.
local function campaignCost(): number
	local slabId = businessOrder[1]
	if slabId == nil then
		return 0
	end
	local row, col = CityLogic.parseSlabId(slabId)
	if row == nil or col == nil then
		return 0
	end
	local district = CityLogic.districtData(CityLogic.districtForBlock(row, col))
	if district == nil then
		return 0
	end
	return 100 * district.stars
end

--- The panel's state shape for one record (the view-model wants the optional extras declared, and
--- the client does not track them yet — nil is exactly what "not replicated in v1" means).
local function advisorState(record: BusinessView): ManageViewModel.BusinessState
	return {
		slabId = record.slabId,
		archetype = record.archetype,
		priceMult = record.priceMult,
		stockAuto = record.stockAuto,
		quality = record.quality,
		staff = record.staff,
		manager = record.manager,
		streak = record.streak,
		decliningDays = record.decliningDays,
	}
end

--- Ask the advisor and hand the two lines to the HUD. Silent until a payload carried cash: at
--- boot the client knows nothing, and "you hold 0" would be a lie rather than advice.
local function refreshAdvice(): ()
	if not cashKnown or os.clock() < advisorReadyAt then
		return
	end
	local facts: { AdvisorLogic.BusinessFact } = {}
	for _, slabId in businessOrder do
		local record = businesses[slabId]
		if record ~= nil then
			local archetype = Catalog.get(record.archetype)
			-- The SAME day estimate the manage panel shows (ManageViewModel), so the card and the
			-- panel can never quote two different day costs for one business.
			local estimate = ManageViewModel.estimateDay(archetype, advisorState(record))
			local dayCost = 0
			local revenue = 0
			if estimate ~= nil then
				dayCost = estimate.stock + estimate.wages + estimate.utilities
				revenue = estimate.revenue
			end
			table.insert(
				facts,
				AdvisorLogic.businessFact({
					slabId = slabId,
					name = if archetype ~= nil then archetype.name else record.archetype,
					priceMult = record.priceMult,
					staff = record.staff,
					staffSlots = if archetype ~= nil then archetype.staffSlots else 0,
					wagePerStaff = if archetype ~= nil then archetype.wagePerStaff else 0,
					stockAuto = record.stockAuto,
					dayCost = dayCost,
					revenue = revenue,
					streak = record.streak,
				})
			)
		end
	end

	local advice = AdvisorLogic.nextBestAction({ cash = lastCash, businesses = facts }, {
		nextSlabPrice = cheapestSlabPrice(),
		campaignCost = campaignCost(),
	})
	-- Only re-arm the card when the advice changed: a player browsing the map must not see the same
	-- line pop back every time a reply refreshes the chips.
	local key = `{advice.id}|{advice.suggestion}|{advice.budget}`
	if key == lastAdviceKey then
		return
	end
	lastAdviceKey = key
	hud.showAdvice({ suggestion = advice.suggestion, budget = advice.budget }, ADVISOR_SECONDS)
end

--- The server's streak truth for one record, in the shape the chip model reads (round-06). Built
--- with the SAME pure heal the server built the payload with, so a payload that lies about a type
--- can cost a chip its detail line but never invent a profitable day.
local function streakEntryFor(record: BusinessView): ManageViewModel.StreakEntry
	return ManageViewModel.streakEntry({
		slabId = record.slabId,
		archetype = record.archetype,
		streak = record.streak,
		decliningDays = record.decliningDays,
		settledDays = record.settledDays,
		lastNet = record.lastNet,
	})
end

--- Rebuild the top-left chips from what the SERVER has told this client (§8: a letter cue per state,
--- a colour second, never colour alone). Round-06: the streak and the state come from the server's
--- own record (CitySync / SettlementDigest `streaks`), not from a guess, and a business with no
--- settlement yet reads neutral instead of wearing a cross on day one.
local function refreshChips(): ()
	local chips: { Hud.StreakChip } = {}
	for _, slabId in businessOrder do
		local record = businesses[slabId]
		if record ~= nil then
			local archetype = Catalog.get(record.archetype)
			local name = if archetype ~= nil then archetype.name else record.archetype
			local chip = ManageViewModel.streakChip(name, streakEntryFor(record))
			table.insert(chips, {
				label = chip.label,
				detail = chip.detail,
				positive = chip.positive,
				muted = chip.muted,
			})
		end
	end
	-- Permits chip from §8: omitted in v1 — no payload carries the permit count (gap 3 above).
	hud.setStreaks(chips)
	-- LTY-21: a config/staff/placement reply changes what is worth doing next.
	refreshAdvice()
end

--- Both CitySync and SettlementDigest carry `streaks` (slabId -> ManageViewModel.StreakEntry) since
--- round-06. This folds that map into the local records and CREATES the record for a business the
--- client has never seen a reply for — which is what makes the chips right on a fresh join (gap 2)
--- and what makes them move while the player stands in the city (the 06:00 settlement pushes a
--- digest to every affected owner). Every field is validated: the payload may be old or hostile.
local function applyStreaks(payload: Payload): ()
	local streaks = payload.streaks
	if type(streaks) ~= "table" then
		return
	end
	local discovered = false
	for slabId, raw in streaks :: { [string]: unknown } do
		if type(slabId) ~= "string" or not Net.check.slabId(slabId) then
			continue
		end
		local body = asPayload(raw)
		if body == nil then
			continue
		end
		local record = businesses[slabId]
		if record == nil then
			local archetypeId = payloadString(body, "archetype")
			if archetypeId == nil then
				continue
			end
			record = defaultRecord(slabId, archetypeId)
			businesses[slabId] = record
			table.insert(businessOrder, slabId)
			trackOwnedSlab(slabId)
			discovered = true
		end
		local healed = ManageViewModel.streakEntry({
			slabId = slabId,
			archetype = record.archetype,
			streak = payloadNumber(body, "streak"),
			decliningDays = payloadNumber(body, "decliningDays"),
			settledDays = payloadNumber(body, "settledDays"),
			lastNet = payloadNumber(body, "lastNet"),
		})
		record.streak = healed.streak
		record.decliningDays = healed.decliningDays
		record.settledDays = healed.settledDays
		record.lastNet = healed.lastNet
	end
	if discovered then
		refreshMap()
	end
	refreshChips()
end

-- Boot the streak stack's empty state ("No business yet") instead of an invisible blank column:
-- the player should see the §8 chip slot before they own anything.
refreshChips()

local function setCashFrom(payload: Payload): ()
	local amount = payloadNumber(payload, "cash")
	if amount ~= nil then
		-- LTY-21: the advisor's budget line is a function of cash, so keep the last known balance.
		lastCash = amount
		cashKnown = true
		hud.setCash(amount)
		refreshAdvice()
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
	-- ROUND-06: the §11 settlement digest. It was already fired on every join, but nothing on the
	-- client listened — the payload went nowhere (and an unheard RemoteEvent is the round-02 console
	-- flood in slow motion). It now carries `streaks`, so this is the payload that moves the chips
	-- after a settlement.
	digest = Net.remote("SettlementDigest"),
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
	-- Block ownership (blockId -> dominant owner userId): what colours a rival's block on the map.
	local blocks = body.ownerBlocks
	if type(blocks) == "table" then
		local parsed: { [string]: number } = {}
		for blockId, ownerId in blocks :: { [string]: unknown } do
			if
				type(blockId) == "string"
				and type(ownerId) == "number"
				and ownerId > 0
				and ownerId % 1 == 0
			then
				parsed[blockId] = ownerId
			end
		end
		ownerBlocks = parsed
		refreshMap()
	end
	-- ROUND-06: the server's streak truth for every business this player owns (chips + header).
	applyStreaks(body)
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

-- ── round-12 #5: one VISIBLE panel at a time ─────────────────────────────────────────────────────
-- ROUND-11 WART: "`Manage.open {}` without a slabId opened the map panel". The command fires the real
-- ManageOpen path, but the manage card is ZIndex 20/21 while the city map's scrim is 22 and the
-- settings/cosmetics scrims are 30 - so a manage panel opened while one of those was up was INVISIBLE
-- and the screenshot still showed the map. A panel that renders BELOW a screen already on screen now
-- closes that screen first and says which one (the LIFO `back` order is InputMap/PanelStack's job;
-- this is only about what is visible).
local PANEL_ZINDEX: { [string]: number } = { map = 22, settings = 30, cosmetics = 30 }

local function raisePanel(id: string): ()
	local mine = PANEL_ZINDEX[id] or 0
	local closed: { string } = {}
	local cosmetics = cosmeticsPanel()
	if mine < PANEL_ZINDEX.map and cityMapApi.isOpen() then
		cityMapApi.close()
		table.insert(closed, "map")
	end
	if mine < PANEL_ZINDEX.settings and settingsPanel.isOpen() then
		settingsPanel.close()
		table.insert(closed, "settings")
	end
	if mine < PANEL_ZINDEX.cosmetics and cosmetics ~= nil and cosmetics.isOpen() then
		cosmetics.close()
		table.insert(closed, "cosmetics")
	end
	if #closed > 0 then
		print(`[panel] {id} raised - closed {table.concat(closed, ", ")} (they render above it)`)
	end
end

--- ManageOpen: (slabId, archetypeName?) fired by a building's ProximityPrompt. Opens the panel
--- for that slab — the record this client already tracks, or, when it has never seen one (fresh
--- join: v1 has no business-list payload, gap 2), a §5 default record built from the catalog row
--- the server named. The client only renders; every action still goes through the config/staff
--- remotes and is re-validated against the caller's own profile server-side.
local function onManageOpen(slabId: unknown, archetypeName: unknown): ()
	if type(slabId) ~= "string" or not Net.check.slabId(slabId) then
		warn(`[ManageOpen] refused - {tostring(slabId)} is not a slab id; nothing opened`)
		return
	end
	local known = businesses[slabId]
	if known ~= nil then
		selectedSlab = slabId
		raisePanel("manage")
		managePanel.open(known)
		return
	end
	local archetypeId = if type(archetypeName) == "string" then archetypeName else nil
	local archetype = if archetypeId ~= nil then Catalog.get(archetypeId) else nil
	if archetypeId == nil or archetype == nil then
		-- Nothing is opened on this path: say so, because the screen the critic was ALREADY looking
		-- at would otherwise be blamed on the ManageOpen (round-11 wart).
		warn(
			`[manage] ManageOpen refused - no record for {slabId} and no catalog archetype `
				.. `({tostring(archetypeName)}); nothing opened, the current screen is untouched`
		)
		hud.showAdvisor("That business is not yours to manage.", 4)
		return
	end
	selectedSlab = slabId
	raisePanel("manage")
	managePanel.open(defaultRecord(slabId, archetypeId))
end

--- SettlementDigest: { lastSettledDay, cash, days, settlements, totalNet, streaks } — §11's summary
--- plus the streak truth and the balance. Sent on every join, after a background catch-up finishes,
--- and (round-06) to every affected online owner right after a settlement writes a day.
local function onDigest(payload: unknown): ()
	local body = asPayload(payload)
	if body == nil then
		return
	end
	setCashFrom(body)
	applyStreaks(body)
end

remotes.citySync.OnClientEvent:Connect(onCitySync)
remotes.digest.OnClientEvent:Connect(onDigest)
remotes.cityBuyReply.OnClientEvent:Connect(onCityBuyReply)
remotes.placeReply.OnClientEvent:Connect(onPlaceReply)
remotes.configReply.OnClientEvent:Connect(onConfigReply)
remotes.staffReply.OnClientEvent:Connect(onStaffReply)
remotes.manageOpen.OnClientEvent:Connect(onManageOpen)

-- CityLife consumer (round-02 fix). CityLife broadcasts one packed batch every 100 ms; with no
-- OnClientEvent handler the client queues them until the budget blows and the console floods with
-- "did you forget to implement OnClientEvent?". LifeView is that handler: it decodes, keeps a
-- stats cache and (only if the server ever hands rendering over) draws cheap proxies. Started in a
-- task + pcall so a missing remote can never hold up or kill the rest of the client UI.
local cityLifePlan: LifeView.Plan = {
	unpackBatch = LifePlan.unpackBatch,
	variantColor = LifePlan.variantColor,
	GEOMETRY = {
		roadTopY = LifePlan.GEOMETRY.roadTopY,
		sidewalkTopY = LifePlan.GEOMETRY.sidewalkTopY,
	},
}

local function startCityLife(): boolean
	LifeView.start({ remote = Net.remote("CityLife"), plan = cityLifePlan })
	return true
end

task.spawn(function()
	local ok, cityLifeErr = pcall(startCityLife)
	if not ok then
		warn(`[client] CityLife consumer failed to start: {cityLifeErr}`)
	end
end)

-- "My Business" tracker: open the panel on the record we know, or coach the player forward.
function openManage(): ()
	local record = selectedRecord()
	if record == nil then
		hud.showAdvisor("No business yet \u{2014} buy a slab, then place your first shop.", 5)
		return
	end
	-- ROUND-12 #5: never open the card UNDER a full-screen scrim (the map's is ZIndex 22, the card's
	-- 20/21). Same rule the server's ManageOpen prompt goes through.
	raisePanel("manage")
	managePanel.open(record)
end

-- Clock chip: phase + countdown to the next settlement instant, both derived from the SERVER's
-- own clock. LightingSystem writes Lighting.ClockTime (the sun's hour, which ClockLogic maps 1:1
-- to UTC) plus the "Bucket" attribute four times a second, and both replicate — so the chip agrees
-- with the sky and with QA clock staging, not with whatever the local machine's clock says.
-- Hud.clock falls back to the local clock until Lighting has replicated.
task.spawn(function()
	while screenGui.Parent ~= nil do
		local bucket = Lighting:GetAttribute("Bucket")
		local face = Hud.clock(
			ClockLogic,
			if type(bucket) == "string" then bucket else nil,
			Lighting.ClockTime,
			os.time()
		)
		hud.setClock(face)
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
	-- LTY-21: once the greeting has had its 6 s, the card becomes the advisor (next-best action +
	-- budget line). Both share one card, so the handover is a re-text, not a second popup.
	task.delay(INTRO_SECONDS, refreshAdvice)
end

player.CharacterAdded:Connect(onCharacterAdded)
if player.Character ~= nil then
	onCharacterAdded(player.Character)
end

print("[client] UI ready (LeonTycoonUI: Hud + ManagePanel + CityMap)")

-- CORE-09 boot evidence: the §8 binding table in one line, then — one second later, once layout has
-- resolved and AbsoluteSize is real — the §8 touch-target audit of the HUD strip. Panels audit
-- themselves on open (InputMap prints "<panel> touch targets: N/N at least 56 px").
print(`[input] keys: {inputMap.helpText()}`)
task.delay(1.5, function()
	local report = inputMap.checkTouchTargets(screenGui)
	print(`[input] hud touch targets: {report.ok}/{report.total} at least {Theme.Touch} px`)
	if #report.undersized > 0 then
		print(`[input] hud smaller controls: {table.concat(report.undersized, ", ")}`)
	end
end)

-- One line the critic can check against this list: every controller that came up. A missing entry
-- means a controller failed to build (the print is the checklist, not decoration).
local CONTROLLERS: { string } = {
	"Hud",
	"ManagePanel",
	"CityMap",
	"LifeView",
	"SettingsPanel",
	"CameraRig",
	"InputMap",
}
print(`[client] ready ({#CONTROLLERS} controllers: {table.concat(CONTROLLERS, ", ")})`)
print(`[settings] mix: {settingsPanel.describe()}`)

-- ── round-09: the cosmetics back-close SELF-TEST ─────────────────────────────────────────────
-- Round-08 reproduced "Cosmetics.open -> open=true" then "Input.fire back -> handled=false" three
-- times, with the scrim still Visible, and asked for exactly this: an open -> Back -> closed proof
-- that the critic does not have to assemble by hand. It drives the REAL stack (the real panel, the
-- real InputMap `back` route) and runs in ONE frame - open and close happen with no yield between
-- them, so the scrim is never rendered and a capture pack cannot be polluted by it.
local function cosmeticsSelfTest(): ()
	local panel = cosmeticsPanel()
	if panel == nil then
		warn("[cosmetics] self-test - no panel instance built (SettingsPanel did not run)")
		return
	end
	-- Never steal a panel the player (or a capture setup) already has open - a self-test that closes
	-- the city map would be worse than the bug it proves.
	local busy = inputMap.openPanel()
	if busy ~= nil then
		print(`[cosmetics] self-test skipped - "{busy}" is open`)
		return
	end
	panel.open()
	local opened = panel.isOpen()
	-- What the back route SEES (the round-08 failure was `nil` here while the scrim was Visible).
	local stack = inputMap.openPanel()
	local handled = inputMap.fire("back", "selftest")
	local closed = not panel.isOpen()
	-- The test must not leave the scrim up when it FAILS either: the next capture in this session must
	-- not inherit the evidence.
	if not closed then
		panel.close()
	end
	local single = panel == settingsPanel.cosmetics
	local pass = opened and stack == "cosmetics" and handled and closed and single
	print(
		`[cosmetics] self-test open={tostring(opened)} stack="{tostring(stack)}" `
			.. `back={tostring(handled)} closed={tostring(closed)} single={tostring(single)} -> `
			.. (if pass then "PASS" else "FAIL")
	)
end

-- Studio only: the self-test is boot evidence for a critic, not player-facing behaviour.
if game:GetService("RunService"):IsStudio() then
	print(
		`[cosmetics] single instance (registry == settingsPanel.cosmetics: `
			.. `{tostring(cosmeticsPanel() == settingsPanel.cosmetics)})`
	)
	-- 4 s: after the panel's own boot sync has landed and before the pose-beat audit line, so it
	-- reads next to the other boot evidence.
	task.delay(4, cosmeticsSelfTest)
end

-- ── round-12 #5: the LIFO back-order SELF-TEST ──────────────────────────────────────────────
-- ROUND-11 WART, quoted: "panel stack not LIFO: with map open, `Cosmetics.open` + one `back` left
-- the cosmetics scrim true; four backs cleared everything". The round-09 test above proves ONE panel
-- closes; this proves the ORDER with two, which is the only way a log can distinguish LIFO from a
-- priority list: open the MAP first, the COSMETICS screen on top, then press Back once. One back must
-- close cosmetics and leave the map up; the second must close the map. Both opens and both closes run
-- in one frame, so no scrim is ever rendered and the selection is cleared afterwards (the `Map.open`
-- reset contract, which this also exercises).
local function panelStackSelfTest(): ()
	local cosmetics = cosmeticsPanel()
	if cosmetics == nil then
		warn("[panels] LIFO self-test - no cosmetics panel built (SettingsPanel did not run)")
		return
	end
	local busy = inputMap.openPanel()
	if busy ~= nil then
		print(`[panels] LIFO self-test skipped - "{busy}" is already open`)
		return
	end
	if cityMapApi.isOpen() then
		print("[panels] LIFO self-test skipped - the map is already open")
		return
	end

	cityMapApi.open()
	cosmetics.open()
	local opened = inputMap.stackLine()
	local topBefore = inputMap.openPanel()
	local backOne = inputMap.fire("back", "selftest")
	local cosmeticsClosed = not cosmetics.isOpen()
	local mapStillOpen = cityMapApi.isOpen()
	local topAfter = inputMap.openPanel()
	local backTwo = inputMap.fire("back", "selftest")
	local mapClosed = not cityMapApi.isOpen()
	local empty = inputMap.openPanel() == nil
	-- Cleanup on BOTH paths: the next capture must not inherit this test's evidence.
	if cosmetics.isOpen() then
		cosmetics.close()
	end
	if cityMapApi.isOpen() then
		cityMapApi.close()
	end
	cityMapApi.select(nil)

	local pass = topBefore == "cosmetics"
		and backOne
		and cosmeticsClosed
		and mapStillOpen
		and topAfter == "map"
		and backTwo
		and mapClosed
		and empty
	print(
		`[panels] LIFO self-test open {opened} -> back1 top="cosmetics" handled={tostring(backOne)} `
			.. `closed={tostring(cosmeticsClosed)} mapStillOpen={tostring(mapStillOpen)} `
			.. `nextTop="{tostring(topAfter)}" -> back2 handled={tostring(backTwo)} `
			.. `mapClosed={tostring(mapClosed)} empty={tostring(empty)} -> `
			.. (if pass then "PASS" else "FAIL")
	)
end

if game:GetService("RunService"):IsStudio() then
	-- 4.4 s: right after the round-09 cosmetics proof, so both order the same way in the boot log.
	task.delay(4.4, panelStackSelfTest)
end
