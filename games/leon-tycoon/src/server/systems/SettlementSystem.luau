--!strict
-- src/server/systems/SettlementSystem.luau
-- The 06:00 settlement for the whole shared city (GAME_SPEC §4 SettlementSystem, R5/R6/R7/R8/R10).
--
-- One pass per game day, in this order:
--   1. index every business in the city (CityStore) and build the MarketLogic business array
--      from its record + Catalog row + the block's district stars (CityLogic);
--   2. run MarketLogic.captureFor once for the whole city — pooled demand, so shops compete;
--   3. settle each business with SettlementLogic.settleBusiness (stock, wages, utilities, rent,
--      spoilage, ledger ring, streak / declining counters) and write the result back into the
--      record (the record IS the profile's table, shared by reference — no copy step);
--   4. per OWNER: sum the day's nets and apply SettlementLogic.settleCash; two consecutive
--      negative settlements trigger the R7 surrender (slabs relist, businesses cleared, starter
--      package restored).
--
-- Determinism (ADR-002): every input is either state or a pure function of state — no RNG, no
-- clock read inside the maths — so replaying a past day index produces the same ledger.
--
-- Clock: `nowSeconds()` is `os.time()` plus the Studio QA offset. QACommands exposes
-- `setTimeOffset` (shifts the whole day grid, so a tester can fast-forward to 06:00) and
-- `forceSettlement`, which calls `runSettlement(player, profile)` here and settles the current
-- game day immediately. The offset is read through `state.timeOffset` on every clock read, and
-- a missing QACommands (production) simply means offset 0.
--
-- Offline catch-up (v1 minimal): `profile.lastSettledDay` holds the game DAY INDEX last settled
-- for that player. On join we replay each missed day index up to today, capped at
-- MAX_CATCH_UP_DAYS (older days collapse: only the most recent window is replayed, because a
-- month of missed days would otherwise be a multi-second stall). One settlement settles the
-- WHOLE city, so the replay shares the scheduler's `lastSettledDay` guard: a day index is never
-- settled twice in one server run (that would double-charge wages/rent on every player who is
-- online). Consequence, documented: a player who reconnects after a day was already replayed by
-- someone else skips those days — M2 makes settlement an offline authority instead.
-- Business records are advanced in place for every indexed business; a player with no loaded
-- profile (offline) has his cash settled on his next join.
--
-- Not here yet (M2): chunked/frame-budgeted catch-up (ADR-002 ≤ 8 ms/frame), MemoryStore/cross-
-- server single-authority settlement, permit-chain advancement (PermitSystem), analytics events,
-- and the settlement digest remote.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local CityLogic = require(Game:WaitForChild("CityLogic"))
local Catalog = require(Game:WaitForChild("Catalog"))
local ClockLogic = require(Game:WaitForChild("ClockLogic"))
local MarketLogic = require(Game:WaitForChild("MarketLogic"))
local SettlementLogic = require(Game:WaitForChild("SettlementLogic"))

local DataSystem = require(script.Parent.DataSystem)
local CityStore = require(script.Parent.CityStore)

type ProfileData = DataSystem.ProfileData
type Archetype = Catalog.Archetype
type CityEntry = CityStore.BusinessEntry

-- Bound on the offline replay: more missed days than this collapse to the most recent window.
local MAX_CATCH_UP_DAYS = 30
local PROFILE_WAIT_SECONDS = 10

export type SettlementReport = {
	-- Game day index that was settled.
	day: number,
	-- Businesses that were settled this pass.
	businesses: number,
	-- Distinct owners credited.
	owners: number,
	-- Owners that hit the R7 surrender this pass.
	insolvent: number,
	-- Sum of every settled net (the city's day result).
	totalNet: number,
}

type MarketStatic = {
	pops: { [string]: number },
	bandMixes: { [string]: MarketLogic.BandMix },
	centers: { [string]: { row: number, col: number } },
}

type Prepared = {
	entry: CityEntry,
	archetype: Archetype,
	stars: number,
}

type SettlementSystemModule = {
	init: () -> (),
	runSettlement: (dayOrPlayer: number | Player, profileData: ProfileData?) -> SettlementReport,
}

-- Negative-settlement counters per owner (R7: two in a row and the assets are surrendered).
local negativeStreaks: { [number]: number } = {}
-- Last day index the loop settled, so a re-entrant timer can never double-settle a day.
local lastSettledDay = -1
local staticCache: MarketStatic? = nil
local inited = false

--- Seconds added to os.time() by Studio QA (QACommands.state.timeOffset); 0 when absent.
local function qaTimeOffset(): number
	local sibling = script.Parent:FindFirstChild("QACommands")
	if sibling == nil or not sibling:IsA("ModuleScript") then
		return 0
	end
	local loaded, module = pcall(require, sibling :: ModuleScript)
	if not loaded or type(module) ~= "table" then
		return 0
	end
	local qaState = (module :: { [string]: unknown }).state
	if type(qaState) ~= "table" then
		return 0
	end
	local offset = (qaState :: { [string]: unknown }).timeOffset
	if type(offset) ~= "number" then
		return 0
	end
	return offset
end

--- The settlement clock: real time plus the Studio QA offset (QA only ever accelerates).
local function nowSeconds(): number
	return os.time() + qaTimeOffset()
end

--- Representative block of every district: the block nearest that district's block centroid
--- (deterministic; ties keep the first block in row-major order). MarketLogic measures travel
--- distance from it.
local function districtCenters(): { [string]: { row: number, col: number } }
	local blocksByDistrict: { [string]: { { row: number, col: number } } } = {}
	for row = 1, CityLogic.BLOCKS_H do
		for col = 1, CityLogic.BLOCKS_W do
			local districtId = CityLogic.districtForBlock(row, col)
			local blocks = blocksByDistrict[districtId]
			if blocks == nil then
				blocks = {}
				blocksByDistrict[districtId] = blocks
			end
			table.insert(blocks, { row = row, col = col })
		end
	end

	local centers: { [string]: { row: number, col: number } } = {}
	for districtId, blocks in blocksByDistrict do
		local sumRow, sumCol = 0, 0
		for _, block in blocks do
			sumRow += block.row
			sumCol += block.col
		end
		local meanRow = sumRow / #blocks
		local meanCol = sumCol / #blocks
		local best = blocks[1]
		local bestDistance = math.huge
		for _, block in blocks do
			local distance = math.abs(block.row - meanRow) + math.abs(block.col - meanCol)
			if distance < bestDistance then
				bestDistance = distance
				best = block
			end
		end
		centers[districtId] = best
	end
	return centers
end

--- District populations / band mixes / centres: pure functions of the CityLogic content table,
--- so they are built once per server instead of once per settlement.
local function marketStatic(): MarketStatic
	local cached = staticCache
	if cached ~= nil then
		return cached
	end

	local pops = MarketLogic.populationByDistrict(CityLogic.districtCounts())
	local bandMixes: { [string]: MarketLogic.BandMix } = {}
	for _, districtId in CityLogic.districtOrder() do
		local district = CityLogic.districtData(districtId)
		if district ~= nil then
			bandMixes[districtId] = {
				low = district.bandMix.low,
				mid = district.bandMix.mid,
				high = district.bandMix.high,
			}
		end
	end

	local built: MarketStatic = {
		pops = pops,
		bandMixes = bandMixes,
		centers = districtCenters(),
	}
	staticCache = built
	return built
end

--- Quality tier -> demand score bonus (Q1 0, Q2 +25%, Q3 +50%), straight from the catalog.
local function qualityBonus(quality: number): number
	for _, tier in Catalog.qualityTiers do
		if tier.tier == quality then
			return tier.scoreBonus
		end
	end
	return 0
end

--- Restore the starter package (R7) while keeping the player's preferences. Only assets and
--- cash reset: cosmetics, settings and flags are progress the player keeps.
local function resetProfile(data: ProfileData, starterCash: number): ()
	local fresh = DataSystem.template()
	data.version = fresh.version
	data.cash = starterCash
	data.slabs = fresh.slabs
	data.businesses = fresh.businesses
	data.permits = fresh.permits
	data.forceAuctions = fresh.forceAuctions
	data.ownedCosmetics = fresh.ownedCosmetics
	data.equipped = fresh.equipped
	data.redeemedCodes = fresh.redeemedCodes
	-- `flags`, `settings` and `lastSettledDay` are deliberately left untouched.
end

--- The R7 forced-loss event: relist slabs, clear businesses, restart with STARTER_CASH.
local function surrender(player: Player, data: ProfileData): ()
	local slabs: { string } = {}
	for slabId in data.slabs do
		table.insert(slabs, slabId)
	end
	local businessCount = #data.businesses

	SettlementLogic.surrenderValue({ slabs = #slabs, businesses = businessCount })
	CityStore.clearPlayer(player.UserId, slabs)
	resetProfile(data, SettlementLogic.STARTER_CASH)
	negativeStreaks[player.UserId] = 0

	print(
		`[SettlementSystem] {player.Name} surrendered {#slabs} slabs and {businessCount} businesses (R7)`
	)
end

--- Stamp a settled day on every loaded profile, so a later join never tries to replay it
--- (`profile.lastSettledDay` is the per-player catch-up marker, GAME_SPEC §4 SettlementSystem).
local function stampSettledDay(day: number): ()
	for _, player in Players:GetPlayers() do
		local data = DataSystem.get(player)
		if data ~= nil and data.lastSettledDay < day then
			data.lastSettledDay = day
		end
	end
end

--- Settle one game day for the whole city. `dayOrPlayer` accepts a day index (scheduler,
--- catch-up) or a Player (QACommands.forceSettlement, which settles the current day).
local function runSettlement(
	dayOrPlayer: number | Player,
	_profileData: ProfileData?
): SettlementReport
	local day: number
	if type(dayOrPlayer) == "number" then
		day = dayOrPlayer
	else
		day = ClockLogic.dayIndexAt(nowSeconds())
	end

	local static = marketStatic()
	local entries = CityStore.allBusinesses()
	local now = os.time()

	-- 1. market view of the city
	local market: { MarketLogic.Business } = {}
	local prepared: { Prepared } = {}
	for _, entry in entries do
		local record = entry.record
		local archetype = Catalog.get(record.archetype)
		if archetype == nil then
			warn(`[SettlementSystem] unknown archetype "{record.archetype}" on {entry.slabId}`)
			continue
		end
		local row, col = CityLogic.parseSlabId(entry.slabId)
		if row == nil or col == nil then
			warn(`[SettlementSystem] malformed slab id "{entry.slabId}"`)
			continue
		end
		local district = CityLogic.districtData(CityLogic.districtForBlock(row, col))
		local stars = if district ~= nil then district.stars else 1

		table.insert(market, {
			index = #market + 1,
			commodity = archetype.commodity,
			window = archetype.window,
			suggestedPrice = archetype.suggestedPrice,
			priceMult = record.priceMult,
			qualityBonus = qualityBonus(record.quality),
			staff = record.staff,
			staffSlots = archetype.staffSlots,
			stockCap = archetype.stockCap,
			blockRow = row,
			blockCol = col,
			stars = stars,
			campaignActive = record.campaignUntil > now,
			decliningFactor = SettlementLogic.decliningFactor(record.decliningDays),
		})
		table.insert(prepared, { entry = entry, archetype = archetype, stars = stars })
	end

	-- 2. one pooled capture pass for the whole city
	local captures = MarketLogic.captureFor(market, static.pops, static.bandMixes, static.centers)

	-- 3. per-business settlement, written straight back into the shared record
	local netsByOwner: { [number]: { number } } = {}
	local ownerOrder: { number } = {}
	local totalNet = 0
	for index, item in prepared do
		local captured = captures[index]
		if captured == nil then
			continue
		end
		local record = item.entry.record
		local archetype = item.archetype
		-- Auto-stock (record.stockAuto, the v1 default): buy exactly what sold, capped by the
		-- archetype's daily stock cap. Manual ordering is v2 — the record already carries the flag.
		local stockUnits = math.min(captured.unitsSold, archetype.stockCap)

		local result = SettlementLogic.settleBusiness({
			day = day,
			revenue = captured.revenue,
			effectivePrice = archetype.suggestedPrice * record.priceMult,
			unitsSold = captured.unitsSold,
			stockUnits = stockUnits,
			stockCap = archetype.stockCap,
			wholesale = archetype.wholesale,
			staff = record.staff,
			wagePerStaff = archetype.wagePerStaff,
			utilityPerDay = archetype.utilityPerDay,
			upgrades = record.upgrades,
			manager = record.manager,
			districtStars = item.stars,
			streak = record.streak,
			decliningDays = record.decliningDays,
			ledger = record.ledger,
		})

		record.streak = result.streak
		record.decliningDays = result.decliningDays
		record.ledger = result.ledger

		local ownerId = item.entry.ownerUserId
		local ownerNets = netsByOwner[ownerId]
		if ownerNets == nil then
			ownerNets = {}
			netsByOwner[ownerId] = ownerNets
			table.insert(ownerOrder, ownerId)
		end
		table.insert(ownerNets, result.net)
		totalNet += result.net
	end

	-- 4. per-owner cash + insolvency (R7)
	local insolventCount = 0
	for _, userId in ownerOrder do
		local player = Players:GetPlayerByUserId(userId)
		local data = if player ~= nil then DataSystem.get(player) else nil
		if player == nil or data == nil then
			-- Offline/no session: the records advanced, the cash settles on the next join.
			warn(`[SettlementSystem] user {userId} has no loaded profile; cash deferred`)
			continue
		end
		local nets = netsByOwner[userId]
		local cashResult = SettlementLogic.settleCash(
			data.cash,
			if nets ~= nil then nets else {},
			negativeStreaks[userId]
		)
		data.cash = cashResult.cash
		negativeStreaks[userId] = cashResult.negativeStreak
		if cashResult.insolvent then
			surrender(player, data)
			insolventCount += 1
		end
	end

	stampSettledDay(day)

	return {
		day = day,
		businesses = #prepared,
		owners = #ownerOrder,
		insolvent = insolventCount,
		totalNet = totalNet,
	}
end

--- The settlement scheduler: sleep until the next settlement instant, settle that day, repeat.
local function loop(): ()
	while true do
		local now = nowSeconds()
		local target = ClockLogic.nextSettlementAt(now)
		task.wait(math.max(1, target - now))
		local day = ClockLogic.dayIndexAt(target)
		if day <= lastSettledDay then
			continue
		end
		lastSettledDay = day
		local ok, err = pcall(runSettlement, day)
		if not ok then
			warn(`[SettlementSystem] settlement of day {day} failed: {err}`)
		end
	end
end

--- Replay the days a player missed while away (v1 minimal: day indices, capped).
local function catchUp(player: Player): ()
	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		return
	end
	local currentDay = ClockLogic.dayIndexAt(nowSeconds())
	local lastDay = data.lastSettledDay
	data.lastSettledDay = currentDay
	if lastDay <= 0 or lastDay >= currentDay then
		-- First ever session, or already settled today: nothing to replay.
		return
	end

	local firstDay = math.max(lastDay + 1, currentDay - MAX_CATCH_UP_DAYS + 1)
	-- Never replay a day the city already settled in this server run (see the header note).
	if firstDay <= lastSettledDay then
		firstDay = lastSettledDay + 1
	end
	if firstDay > currentDay then
		return
	end

	local replayed = 0
	for day = firstDay, currentDay do
		local ok, err = pcall(runSettlement, day)
		if not ok then
			warn(`[SettlementSystem] catch-up of day {day} for {player.Name} failed: {err}`)
			break
		end
		replayed += 1
	end
	lastSettledDay = math.max(lastSettledDay, currentDay)
	if replayed > 0 then
		print(`[SettlementSystem] replayed {replayed} missed settlement days for {player.Name}`)
	end
end

--- Start the scheduler and the join catch-up. Idempotent.
local function init(): ()
	if inited then
		return
	end
	inited = true

	-- Settlement reads the city registry; load it first (idempotent, CitySystem normally does it).
	CityStore.init()

	task.spawn(loop)

	local function onPlayerAdded(player: Player)
		task.spawn(catchUp, player)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	local now = nowSeconds()
	local nextAt = ClockLogic.nextSettlementAt(now)
	print(
		`[SettlementSystem] ready - next settlement (day {ClockLogic.dayIndexAt(nextAt)}) in `
			.. `{ClockLogic.formatCountdown(nextAt - now)}`
	)
end

local SettlementSystem: SettlementSystemModule = {
	init = init,
	runSettlement = runSettlement,
}

return SettlementSystem
