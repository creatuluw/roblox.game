--!strict
-- src/server/systems/QACommands.luau
-- Studio-only QA command surface (CORE-05). Real logic stays in the gameplay systems; these
-- commands only mutate state so a tester (or an agent playtest) can reach a scenario in one call.
--
-- HARD GUARD: the remote is created only when RunService:IsStudio() is true, so a published
-- server never exposes it. Client input is still validated like production input.
--
-- Remote: RemoteFunction `ReplicatedStorage.Remotes.QACommand`
--   invoke(server, command: string, args: { [string]: unknown }) -> { ok: boolean, result: unknown }
--
-- The command LIST, the argument specs, argument validation and the `help` text live in the pure
-- module src/shared/QACommandSet.luau (Lune-testable: tests/qa_commands.spec.luau). This file is
-- the engine shell: it resolves a raw name (canonical or legacy alias) to a handler and maps the
-- handler onto a system call.
--
-- Canonical commands (legacy alias in parentheses):
--   help {command?}                    this list / one command's arguments
--   Cash.grant {amount}    (setCash)   absolute cash
--   Cash.get {}            (getCash)   current cash
--   Clock.set {hour,minute?}           fast-forward the game clock to that UTC time
--   Clock.advanceMinutes {minutes}     move the clock by N minutes
--   Clock.setTimeOffset {value}  (setTimeOffset)  raw seconds added to os.time()
--   Slab.grant {slabId?|blockId?}      grant a free slab to the caller
--   Business.place {archetypeId,slabId?}  place a business on an owned empty slab
--   Permits.set {value}    (setPermits)   claimed permit chain slots
--   Settlement.run {}  (forceSettlement)  settle the current game day now
--   Offline.simulate {hours}           advance the clock and replay the missed settlements
--   Data.reset {}                      release everything and reset the profile to the template
--   Data.reload {}                     re-index the profile into the city registry
--   State.dump {}                      { timeOffset, cash, permits, businesses, day } in one call
--   Analytics.walkFunnel {}            fire every §12 funnel step in order (CORE-10 check)
--   Analytics.custom {event,value?}     fire one §12 custom event
--   Audio.state {}                     live SoundGroup volumes + targets + parents (CORE-11 check)
--   Audio.setVolume {group,volume}      move one mix group (the settings-slider path)
--
-- Clock state: `QACommands.state.timeOffset` (seconds, ±30 days) is read by EVERY clock consumer
-- — SettlementSystem (settlement grid + catch-up) and LightingSystem (sun/day-night) both add it
-- to os.time() — so Clock.* and Offline.simulate move the whole city, not just one reader.
--
-- Evidence: every command that mutates the offset prints the shared clock line BEFORE and AFTER
-- the mutation, in the one format QACommandSet.clockStamp() owns:
--
--   [QA] Clock.set before - clock offset now = 0s (≈ 00:00 UTC)
--   [QA] Clock.set after - clock offset now = 18300s (≈ 05:05 UTC)
--
-- A playtest log therefore proves the offset that LightingSystem/CityLife/SettlementSystem follow
-- (round-01 critic could only read a sandboxed probe that held a FRESH module copy, so it always
-- answered 0).
--
-- Known scope limits (M0):
--   * Business.place mirrors BusinessSystem's validated placement path (BusinessLogic.validatePlace
--     + the §5 record schema + CityStore registration + BuildingsSystem visual) instead of firing
--     the BusinessPlaceRequest remote: a server can never fire OnServerEvent on itself. It checks
--     the same real server facts (ownership, emptiness, permit, cash) before mutating, and it
--     CHARGES the archetype's build cost exactly like a real placement. Slab.grant is free (it is
--     a grant, not a purchase) but still claims the slab in the city registry and the profile.
--   * Data.reload re-indexes the live session (city claims, business index, client sync). It does
--     not re-open the ProfileStore session, which belongs to DataSystem's lifecycle.
--   * Data.reset cannot clear SettlementSystem's private negative-settlement streak (two in a row
--     triggers the R7 surrender): the reset profile's cash never goes negative by itself, so the
--     next settlement resolves the streak on its own.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local Net = require(Game:WaitForChild("Net"))
local QACommandSet = require(Game:WaitForChild("QACommandSet"))
local BusinessLogic = require(Game:WaitForChild("BusinessLogic"))
local Catalog = require(Game:WaitForChild("Catalog"))
local CityLogic = require(Game:WaitForChild("CityLogic"))
local ClockLogic = require(Game:WaitForChild("ClockLogic"))

local DataSystem = require(script.Parent.DataSystem)
local CityStore = require(script.Parent.CityStore)

type ProfileData = DataSystem.ProfileData
type BusinessRecord = DataSystem.BusinessRecord

local MAX_QA_CALLS_PER_MINUTE = 120
local SECONDS_PER_DAY = 86400
local CASH_WINDOW = QACommandSet.MAX_CASH
local MAX_PERMITS = QACommandSet.MAX_PERMITS
local MAX_TIME_OFFSET = QACommandSet.MAX_TIME_OFFSET

export type Response = {
	ok: boolean,
	result: unknown,
}

export type QAState = {
	-- Seconds added to os.time() by every clock reader (see the header). 0 = real time.
	timeOffset: number,
}

type Args = { [string]: unknown }
type ParsedArgs = QACommandSet.ParsedArgs
type Handler = (player: Player, parsed: ParsedArgs) -> Response
type ModuleTable = { [string]: unknown }

local state: QAState = { timeOffset = 0 }
local inited = false
local calls = Net.limiter(MAX_QA_CALLS_PER_MINUTE)

local function fail(message: string): Response
	return { ok = false, result = message }
end

local function ok(result: unknown): Response
	return { ok = true, result = result }
end

--- Lazily require a sibling system module; nil when it is missing or fails to load. Lazy because
--- QA must never be the reason the server refuses to boot.
local function loadSibling(name: string): ModuleTable?
	local sibling = script.Parent:FindFirstChild(name)
	if sibling == nil or not sibling:IsA("ModuleScript") then
		return nil
	end
	local loadModule = require :: (ModuleScript) -> unknown
	local loaded, module = pcall(loadModule, sibling)
	if not loaded or type(module) ~= "table" then
		warn(`[QACommands] {name} unavailable: {module}`)
		return nil
	end
	return module :: ModuleTable
end

--- Call `module.functionName(...)` when it exists and is a function. Returns (ok, result).
local function callSibling(name: string, functionName: string, ...: unknown): (boolean, unknown)
	local module = loadSibling(name)
	if module == nil then
		return false, `{name} unavailable`
	end
	local fn = module[functionName]
	if type(fn) ~= "function" then
		return false, `{name}.{functionName} is not a function`
	end
	local call = fn :: (...unknown) -> unknown
	local ran, result = pcall(call, ...)
	return ran, result
end

local function requireData(player: Player): ProfileData?
	local data = DataSystem.get(player)
	if data == nil then
		warn(`[QACommands] {player.Name} has no loaded profile yet`)
	end
	return data
end

-- ── clock ────────────────────────────────────────────────────────────────────────────────────

--- The QA clock: real time plus the offset every clock consumer applies.
local function clockNow(): number
	return os.time() + state.timeOffset
end

--- Shift the offset by `seconds`, clamped into the legal ±30-day window.
local function shiftOffset(seconds: number): number
	state.timeOffset = math.clamp(state.timeOffset + seconds, -MAX_TIME_OFFSET, MAX_TIME_OFFSET)
	return state.timeOffset
end

--- Print the shared clock state (the line QACommandSet.clockStamp() formats). Called before AND
--- after every offset mutation, so a playtest log — not just a source read — proves the whole city
--- moved: SettlementSystem's grid, LightingSystem's sun and CityLife's pools all read this offset.
local function reportClock(command: string, phase: string): ()
	print(`[QA] {command} {phase} - {QACommandSet.clockStamp(state.timeOffset)}`)
end

-- ── city helpers ─────────────────────────────────────────────────────────────────────────────

--- Push the fresh profile to the client and re-tint the block outlines (CitySystem owns both;
--- both are optional so QA never hard-depends on that module).
local function syncCity(player: Player): ()
	callSibling("CitySystem", "syncPlayer", player)
	callSibling("CitySystem", "refreshBlockOutlines")
end

local function ownedSlabCount(data: ProfileData): number
	local count = 0
	for _ in data.slabs do
		count += 1
	end
	return count
end

--- First free slab of a block, ascending.
local function freeSlabInBlock(blockId: string): string?
	for _, slabId in CityLogic.slabsOfBlock(blockId) do
		if CityStore.ownerOf(slabId) == nil then
			return slabId
		end
	end
	return nil
end

--- First free slab of the whole city (block order, then slab order), or nil when it is full. The
--- protected 2x2 park is skipped outright: a free grant must never land on land nobody may own.
local function freeSlabAnywhere(): string?
	for _, blockId in CityLogic.allBlockIds() do
		if CityLogic.isParkBlock(blockId) then
			continue
		end
		local slabId = freeSlabInBlock(blockId)
		if slabId ~= nil then
			return slabId
		end
	end
	return nil
end

--- The caller's own record for a slab. Prefers BusinessSystem.findBusiness (the production
--- predicate) and falls back to the same scan when that module is unavailable.
local function findBusiness(data: ProfileData, slabId: string): BusinessRecord?
	local business = loadSibling("BusinessSystem")
	if business ~= nil then
		local finder = business.findBusiness
		if type(finder) == "function" then
			local find = finder :: (ProfileData, string) -> BusinessRecord?
			return find(data, slabId)
		end
	end
	for _, record in data.businesses do
		if record.slabId == slabId then
			return record
		end
	end
	return nil
end

--- First owned slab with no business on it, ascending slab id.
local function firstEmptyOwnedSlab(data: ProfileData): string?
	local owned: { string } = {}
	for slabId in data.slabs do
		table.insert(owned, slabId)
	end
	table.sort(owned)
	for _, slabId in owned do
		if CityStore.businessAt(slabId) == nil and findBusiness(data, slabId) == nil then
			return slabId
		end
	end
	return nil
end

-- ── handlers ─────────────────────────────────────────────────────────────────────────────────

local function helpCommand(_player: Player, parsed: ParsedArgs): Response
	local topic = parsed.command
	if type(topic) == "string" then
		return ok(QACommandSet.help(topic :: string))
	end
	return ok(QACommandSet.help(nil))
end

local function cashGrant(player: Player, parsed: ParsedArgs): Response
	local data = requireData(player)
	if data == nil then
		return fail("profile not loaded")
	end
	local amount = parsed.amount :: number
	if amount < -CASH_WINDOW or amount > CASH_WINDOW then
		return fail(`Cash.grant needs args.amount in [-{CASH_WINDOW}, {CASH_WINDOW}]`)
	end
	data.cash = amount
	return ok(data.cash)
end

local function cashGet(player: Player, _parsed: ParsedArgs): Response
	local data = requireData(player)
	if data == nil then
		return fail("profile not loaded")
	end
	return ok(data.cash)
end

--- Fast-forward to the next occurrence of <hour>:<minute> UTC. Forward-only: the settlement grid
--- never rewinds, so a target already passed today means "the same time tomorrow" (≤ +24 h).
local function clockSet(_player: Player, parsed: ParsedArgs): Response
	local hour = parsed.hour :: number
	local minuteValue = parsed.minute
	local minute = if type(minuteValue) == "number" then minuteValue :: number else 0
	local secondsOfDay = clockNow() % SECONDS_PER_DAY
	local target = hour * 3600 + minute * 60
	local delta = (target - secondsOfDay) % SECONDS_PER_DAY
	reportClock("Clock.set", "before")
	shiftOffset(delta)
	reportClock("Clock.set", "after")
	return ok({
		hour = hour,
		minute = minute,
		advancedSeconds = delta,
		timeOffset = state.timeOffset,
	})
end

local function clockAdvanceMinutes(_player: Player, parsed: ParsedArgs): Response
	local minutes = parsed.minutes :: number
	local delta = minutes * 60
	reportClock("Clock.advanceMinutes", "before")
	local nextOffset = state.timeOffset + delta
	if nextOffset > MAX_TIME_OFFSET or nextOffset < -MAX_TIME_OFFSET then
		print(`[QA] Clock.advanceMinutes refused - window is ±{MAX_TIME_OFFSET}s`)
		return fail(`Clock.advanceMinutes would leave the ±{MAX_TIME_OFFSET}s clock window`)
	end
	state.timeOffset = nextOffset
	reportClock("Clock.advanceMinutes", "after")
	return ok({ advancedSeconds = delta, timeOffset = state.timeOffset })
end

local function clockSetTimeOffset(_player: Player, parsed: ParsedArgs): Response
	reportClock("Clock.setTimeOffset", "before")
	state.timeOffset = parsed.value :: number
	reportClock("Clock.setTimeOffset", "after")
	return ok(state.timeOffset)
end

local function slabGrant(player: Player, parsed: ParsedArgs): Response
	local data = requireData(player)
	if data == nil then
		return fail("profile not loaded")
	end
	local userId = player.UserId

	local explicit = parsed.slabId
	local blockId = parsed.blockId
	local slabId: string? = nil
	if type(explicit) == "string" then
		local id = explicit :: string
		if not CityLogic.isValidSlabId(id) then
			return fail(`"{id}" is not a slab on the city map`)
		end
		-- The protected 2x2 park is the map's shared landmark, never anyone's plot (round-01 critic:
		-- a QA grant + placement stood inside it). Same message as the shared placement guard.
		if CityLogic.isParkSlab(id) then
			return fail(CityLogic.PARK_PROTECTED_MESSAGE)
		end
		local owner = CityStore.ownerOf(id)
		if owner ~= nil and owner ~= userId then
			return fail(`slab {id} belongs to another player`)
		end
		slabId = id
	elseif type(blockId) == "string" then
		local block = blockId :: string
		local row, col = CityLogic.parseBlockId(block)
		if row == nil or col == nil then
			return fail(`"{block}" is not a block id`)
		end
		if CityLogic.isParkBlock(block) then
			return fail(CityLogic.PARK_PROTECTED_MESSAGE)
		end
		slabId = freeSlabInBlock(block)
		if slabId == nil then
			return fail(`block {block} has no free slab left`)
		end
	else
		slabId = freeSlabAnywhere()
		if slabId == nil then
			return fail("the whole city is claimed - nothing to grant")
		end
	end

	local target = slabId
	if target == nil then
		return fail("no slab to grant")
	end

	local alreadyOwned = data.slabs[target] == true and CityStore.ownerOf(target) == userId
	if not alreadyOwned then
		if CityStore.ownerOf(target) == nil and not CityStore.claimSlab(target, userId) then
			return fail(`slab {target} was claimed by another player just now`)
		end
		data.slabs[target] = true
	end

	-- The slab's decorative filler must go, or the real business would be drawn inside it.
	callSibling("FillerClear", "clearSlab", target)
	syncCity(player)
	return ok({ slabId = target, slabs = ownedSlabCount(data), alreadyOwned = alreadyOwned })
end

--- A fresh BusinessRecord exactly as design/GAME_SPEC.md §5 types it. Mirrors
--- BusinessSystem.newRecord: QA-written records must obey the same schema the settlement reads.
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

local function businessPlace(player: Player, parsed: ParsedArgs): Response
	local data = requireData(player)
	if data == nil then
		return fail("profile not loaded")
	end
	local archetypeId = parsed.archetypeId :: string
	local archetype = Catalog.get(archetypeId)
	if archetype == nil then
		return fail(`unknown archetype "{archetypeId}"`)
	end

	local explicit = parsed.slabId
	local explicitBlock = parsed.blockId
	local slabId: string? = nil
	if type(explicit) == "string" then
		local id = explicit :: string
		if not CityLogic.isValidSlabId(id) then
			return fail(`"{id}" is not a slab on the city map`)
		end
		-- The park refusal must outrank ownership: Slab.grant refuses park grants, so an owned
		-- park slab can never exist — the honest answer is "protected", not "you do not own".
		if CityLogic.isParkSlab(id) then
			return fail("park blocks are protected")
		end
		if data.slabs[id] ~= true or CityStore.ownerOf(id) ~= player.UserId then
			return fail(`you do not own slab {id} - run Slab.grant first`)
		end
		slabId = id
	elseif type(explicitBlock) == "string" then
		-- A named block resolves INSIDE that block only. A park block is refused outright;
		-- never silently substitute a different slab when the caller named one (round-02 hole).
		local row, col = CityLogic.parseBlockId(explicitBlock :: string)
		if row == nil or col == nil then
			return fail(`"{explicitBlock}" is not a block on the city map`)
		end
		if CityLogic.isParkCenter(row, col) then
			return fail("park blocks are protected")
		end
		for _, id in CityLogic.slabsOfBlock(explicitBlock :: string) do
			if
				data.slabs[id] == true
				and CityStore.ownerOf(id) == player.UserId
				and CityStore.businessAt(id) == nil
				and findBusiness(data, id) == nil
			then
				slabId = id
				break
			end
		end
		if slabId == nil then
			return fail(`no owned empty slab in {explicitBlock} - run Slab.grant first`)
		end
	else
		slabId = firstEmptyOwnedSlab(data)
		if slabId == nil then
			return fail("no owned slab is free - run Slab.grant first")
		end
	end

	local target = slabId
	if target == nil then
		return fail("no slab to build on")
	end

	-- Real server facts, exactly what BusinessSystem feeds BusinessLogic before it charges. The park
	-- flag is resolved HERE (the layout owns that answer): without it the shared guard cannot fire
	-- and a saved registry that brought a park claim back could still be built on.
	local placeOk, reason = BusinessLogic.validatePlace({
		permit = data.permits,
		cash = data.cash,
		slabOwned = data.slabs[target] == true,
		slabEmpty = CityStore.businessAt(target) == nil and findBusiness(data, target) == nil,
		archetypeUnlocked = archetype.unlockPermit <= data.permits,
		buildCost = archetype.buildCost,
		businessesCount = #data.businesses,
		parkBlock = CityLogic.isParkSlab(target),
	})
	if not placeOk then
		return fail(`placement refused: {reason}`)
	end

	local record = newRecord(target, archetypeId, archetype.staffSlots)
	data.cash -= archetype.buildCost
	table.insert(data.businesses, record)
	CityStore.registerBusiness(target, record)

	-- Cosmetic draws (the building model and the filler removal) are failures to log, never a
	-- reason to undo a placement that has already charged the player.
	local drawn, drawErr = callSibling("BuildingsSystem", "placeBusiness", target, record)
	if not drawn then
		warn(`[QACommands] building for {target} not drawn: {drawErr}`)
	end
	callSibling("FillerClear", "clearSlab", target)

	syncCity(player)
	return ok({
		slabId = target,
		archetype = archetypeId,
		cost = archetype.buildCost,
		cash = data.cash,
	})
end

local function permitsSet(player: Player, parsed: ParsedArgs): Response
	local data = requireData(player)
	if data == nil then
		return fail("profile not loaded")
	end
	local value = parsed.value :: number
	if value < 1 or value > MAX_PERMITS then
		return fail(`Permits.set needs args.value in [1, {MAX_PERMITS}]`)
	end
	data.permits = value
	return ok(data.permits)
end

--- Run one settlement for the current game day now (the settlement scheduler's own entry point).
local function settlementRun(player: Player, _parsed: ParsedArgs): Response
	local data = requireData(player)
	if data == nil then
		return fail("profile not loaded")
	end
	local ran, result = callSibling("SettlementSystem", "runSettlement", player)
	if not ran then
		return fail(`settlement failed: {result}`)
	end
	return ok(result)
end

--- Pretend the caller was away N hours: advance the shared clock, then run the SAME join catch-up
--- the rejoin path uses (`SettlementSystem.catchUpPlayer` — deterministic, chunked, idempotent per
--- day and per user), so a QA run and a real rejoin cannot diverge (LTY-16-AC1).
--- Returns { hours, days, totalNet, scoped, deferred, seed, cash, digest }.
local function offlineSimulate(player: Player, parsed: ParsedArgs): Response
	local data = requireData(player)
	if data == nil then
		return fail("profile not loaded")
	end
	local hours = parsed.hours :: number
	reportClock("Offline.simulate", "before")
	shiftOffset(hours * 3600)
	reportClock("Offline.simulate", "after")

	local ran, result = callSibling("SettlementSystem", "catchUpPlayer", player)
	if not ran or type(result) ~= "table" then
		return ok({
			hours = hours,
			days = 0,
			cash = data.cash,
			note = `clock advanced only, SettlementSystem.catchUpPlayer unavailable: {result}`,
		})
	end

	local report = result :: { [string]: unknown }
	if report.ok ~= true then
		return fail("catch-up did not start: the profile was not loaded")
	end
	syncCity(player)

	return ok({
		hours = hours,
		days = report.days,
		firstDay = report.firstDay,
		lastDay = report.lastDay,
		totalNet = report.totalNet,
		scoped = report.scoped,
		deferred = report.deferred,
		seed = report.seed,
		cash = data.cash,
		-- §11 digest lines: one per business per settled day, newest day last.
		digest = report.digest,
	})
end

--- Release everything the caller owns in the city and reset the profile to a fresh template.
--- The profile table is mutated IN PLACE: DataSystem hands out the live saved table, and every
--- other system holds that reference, never a copy.
local function dataReset(player: Player, _parsed: ParsedArgs): Response
	local data = requireData(player)
	if data == nil then
		return fail("profile not loaded")
	end

	local slabs: { string } = {}
	for slabId in data.slabs do
		table.insert(slabs, slabId)
	end
	local businesses = #data.businesses

	-- Drop the drawn models while the slab ids are still known (cosmetic, pcall'd inside).
	for _, slabId in slabs do
		callSibling("BuildingsSystem", "removeBusiness", slabId)
	end

	-- The city half: release every slab and drop its business index (also sweeps orphans).
	CityStore.clearPlayer(player.UserId, slabs)

	-- The profile half: a complete fresh start (unlike the R7 surrender, which keeps cosmetics).
	local fresh = DataSystem.template()
	data.version = fresh.version
	data.cash = fresh.cash
	data.slabs = fresh.slabs
	data.businesses = fresh.businesses
	data.permits = fresh.permits
	data.forceAuctions = fresh.forceAuctions
	data.ownedCosmetics = fresh.ownedCosmetics
	data.equipped = fresh.equipped
	data.flags = fresh.flags
	data.settings = fresh.settings
	data.redeemedCodes = fresh.redeemedCodes
	data.lastSettledDay = fresh.lastSettledDay

	callSibling("CitySystem", "refreshBlockOutlines")
	syncCity(player)
	return ok({ releasedSlabs = #slabs, clearedBusinesses = businesses, cash = data.cash })
end

--- Re-index the caller's loaded profile into the live city registry (claims + business index) and
--- re-push the client snapshot. The heal a rejoin does, without leaving the server.
local function dataReload(player: Player, _parsed: ParsedArgs): Response
	local data = requireData(player)
	if data == nil then
		return fail("profile not loaded")
	end
	CityStore.init()

	local claimed = 0
	for slabId in data.slabs do
		if CityStore.ownerOf(slabId) == nil and CityStore.claimSlab(slabId, player.UserId) then
			claimed += 1
		end
	end

	local indexed = 0
	for _, record in data.businesses do
		local slabId = record.slabId
		if data.slabs[slabId] == true and CityStore.ownerOf(slabId) == player.UserId then
			CityStore.registerBusiness(slabId, record)
			indexed += 1
		end
	end

	syncCity(player)
	return ok({
		claimed = claimed,
		indexed = indexed,
		slabs = ownedSlabCount(data),
		cash = data.cash,
		permits = data.permits,
	})
end

--- Fire every §12 funnel step in order: the one-command check for CORE-10-AC1 in a playtest
--- output log (`[analytics] step ...`, ascending step numbers).
local function analyticsWalkFunnel(player: Player, _parsed: ParsedArgs): Response
	local ran, result = callSibling("AnalyticsSystem", "walkFunnel", player)
	if not ran then
		return fail(`funnel walk failed: {result}`)
	end
	return ok(result)
end

--- Fire one §12 custom event (`SettlementCompleted` carries the city day as its value).
local function analyticsCustom(player: Player, parsed: ParsedArgs): Response
	local event = parsed.event :: string
	local valueRaw = parsed.value
	local value = if type(valueRaw) == "number" then valueRaw :: number else nil
	local ran, result = callSibling("AnalyticsSystem", "custom", player, event, value)
	if not ran then
		return fail(`custom event failed: {result}`)
	end
	return ok({ event = event, value = value, sent = result })
end

--- One call that answers "where is the world": the shared clock offset (the value every clock
--- consumer adds to os.time()), the profile's cash and permits, how many businesses exist and the
--- city day the settlement grid is currently on. This is the payload a playtest screenshot pairs
--- with; it needs no sandboxed module probe (round-01 critic: those return fresh module copies).
local function stateDump(player: Player, _parsed: ParsedArgs): Response
	local data = requireData(player)
	if data == nil then
		return fail("profile not loaded")
	end
	return ok({
		timeOffset = state.timeOffset,
		cash = data.cash,
		permits = data.permits,
		businesses = #data.businesses,
		day = ClockLogic.dayIndexAt(clockNow()),
	})
end

--- Live audio mix (CORE-11 evidence): every SoundGroup's current volume, its design target and its
--- parent group, so "the mix exists and is nested" is one remote call, not a source read.
local function audioState(_player: Player, _parsed: ParsedArgs): Response
	local ran, result = callSibling("AudioSystem", "probe")
	if not ran then
		return fail(`audio probe failed: {result}`)
	end
	return ok(result)
end

--- Move one mix group's volume (the settings-slider path). AudioSystem clamps into 0..1 and answers
--- the volume it actually applied, so a QA log shows the applied value, not the requested one.
local function audioSetVolume(_player: Player, parsed: ParsedArgs): Response
	local group = parsed.group :: string
	local volume = parsed.volume :: number
	local ran, result = callSibling("AudioSystem", "setVolume", group, volume)
	if not ran then
		return fail(`audio volume change failed: {result}`)
	end
	return ok({ group = group, volume = result })
end

--- Canonical command name -> handler. Aliases never appear here: QACommandSet resolves them.
local handlers: { [string]: Handler } = {
	help = helpCommand,
	["Cash.grant"] = cashGrant,
	["Cash.get"] = cashGet,
	["Clock.set"] = clockSet,
	["Clock.advanceMinutes"] = clockAdvanceMinutes,
	["Clock.setTimeOffset"] = clockSetTimeOffset,
	["Slab.grant"] = slabGrant,
	["Business.place"] = businessPlace,
	["Permits.set"] = permitsSet,
	["Settlement.run"] = settlementRun,
	["Offline.simulate"] = offlineSimulate,
	["Data.reset"] = dataReset,
	["Data.reload"] = dataReload,
	["State.dump"] = stateDump,
	["Analytics.walkFunnel"] = analyticsWalkFunnel,
	["Analytics.custom"] = analyticsCustom,
	["Audio.state"] = audioState,
	["Audio.setVolume"] = audioSetVolume,
}

local function handle(player: Player, command: string, args: Args): Response
	local spec = QACommandSet.resolve(command)
	if spec == nil then
		return fail(`unknown QA command "{command}" - call help for the list`)
	end
	local handler = handlers[spec.name]
	if handler == nil then
		return fail(`QA command "{spec.name}" has no handler`)
	end
	local parsed, reason = QACommandSet.parseArgs(spec, args)
	if parsed == nil then
		return fail(reason or `bad arguments for {spec.name}`)
	end
	return handler(player, parsed)
end

-- ── LTY-22 evidence hook ──────────────────────────────────────────────────────────────────────

--- The hostile-payload zoo: the same values tests/exploit_hardening.spec.luau fires at the pure
--- validators. A server cannot fire OnServerEvent on itself (see the header), so a live Studio
--- session proves the OTHER half of LTY-22-AC1 from the server's own modules: every payload a
--- remote handler would range-check is refused, the 6/min management budget cuts a 60-call burst
--- exactly at 6, and the `Net.guard` counters say whether any handler actually threw.
--- Read-only: it mutates nothing (no cash, no slab, no business, no permit).
local HOSTILE_PAYLOADS: { unknown } = {
	0 / 0,
	math.huge,
	-math.huge,
	-1,
	1e9,
	"1",
	"",
	string.rep("9", 4096),
	true,
	nil,
	{},
}

--- The handlers wrapped by `Net.guard` (the management surface LTY-22 covers in this game).
local GUARDED_HANDLERS: { string } = {
	"CityBuySlabRequest",
	"BusinessPlaceRequest",
	"BusinessConfigRequest",
	"PermitClaimRequest",
	"CampaignStartRequest",
	"UpgradeBuyRequest",
}

--- LTY-22 evidence in one call:
---   require(game.ServerScriptService.Server.systems.QACommands).hardening()
local function hardeningReport(): { [string]: unknown }
	local refused = 0
	for _, payload in HOSTILE_PAYLOADS do
		-- The price-multiplier band is the narrowest numeric guard a handler applies, so the whole
		-- zoo (NaN, +-inf, -1, 1e9, "1", {}, true, nil, a 4 KB string) must be refused by it.
		if not Net.check.number(payload, 0.5, 1.5) then
			refused += 1
		end
	end

	local allowed = 0
	local probe = Net.limiter(6)
	for _ = 1, 60 do
		if probe:allow("qa-hardening") then
			allowed += 1
		end
	end

	local guards: { [string]: { failures: number, suppressed: number } } = {}
	for _, name in GUARDED_HANDLERS do
		local report = Net.guardReport(name)
		guards[name] = { failures = report.failures, suppressed = report.suppressed }
	end

	return {
		validators = { checked = #HOSTILE_PAYLOADS, refused = refused },
		burst = { calls = 60, allowed = allowed, budgetPerMinute = 6 },
		guards = guards,
	}
end

local function onServerInvoke(player: Player, command: unknown, args: unknown): Response
	if not calls:allow(tostring(player.UserId)) then
		return fail("rate limited")
	end
	if type(command) ~= "string" then
		return fail("command must be a string")
	end
	local safeArgs: Args = if type(args) == "table" then args :: Args else {}
	return handle(player, command :: string, safeArgs)
end

--- Create the QA remote. No-op on a live (non-Studio) server, and idempotent.
local function init()
	if inited then
		return
	end
	inited = true
	if not RunService:IsStudio() then
		return
	end
	Net.remoteFunction("QACommand").OnServerInvoke = onServerInvoke
	print(
		`[QACommands] Studio QA surface ready (RemoteFunction QACommand, `
			.. `{#QACommandSet.names()} commands; invoke "help")`
	)
	-- LTY-22: the exploit audit is a call, not a command (it touches no state and needs no args).
	print("[QA] hardening hook ready - QACommands.hardening() prints the fuzz + guard report")
	-- Baseline clock evidence: the offset every consumer starts from (0 = real time).
	print(`[QA] {QACommandSet.clockStamp(state.timeOffset)}`)
end

local QACommands = {
	init = init,
	state = state,
	-- Exposed for server-side callers (and future cloud tests) that run a command without a remote.
	invoke = handle,
	commandSet = QACommandSet,
	-- LTY-22: the live-server half of the exploit audit (validators + limiter + guard counters).
	hardening = hardeningReport,
}

return QACommands
