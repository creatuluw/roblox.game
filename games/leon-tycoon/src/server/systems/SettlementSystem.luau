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
--      package restored). One negative day is only a WARNING — ADR-007's surrender window.
--   5. §12 telemetry: `DecliningEntered` (per business that flips this day) and `Insolvency` (per
--      surrender) go through a pcall'd AnalyticsSystem, so analytics can never break a settlement.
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
-- Offline catch-up (ADR-002 / LTY-16): `profile.lastSettledDay` holds the game DAY INDEX last
-- settled for that player. On join `catchUpPlayer` replays every missed day through the SAME
-- `runSettlement` path a live 06:00 settlement uses (no special-case maths), one day per heartbeat
-- (ADR-002 ≤ 8 ms/frame), up to `SettlementLogic.CATCH_UP_MAX_DAYS` days, and never past the 2 s
-- wall budget — past that the remaining days continue in a background task, still chunked.
--
-- One settlement settles the WHOLE city, so "this day is already settled" is tracked per day AND
-- per user (`citySettledDays` / `settledFor`): a day the city already settled while a player was
-- offline is replayed for THAT PLAYER ONLY (market captured from the whole city, writes limited to
-- his records, cash credited to him), so he is neither double-charged nor robbed of a day. A day
-- nobody has settled yet is settled city-wide, which includes him.
--
-- LTY-22 (duplicate triggers): the two markers above are written at the END of a pass, so they only
-- stop a SECOND trigger after the first finished. `settling` covers the in-flight case (a QA
-- `Settlement.run {}` racing the scheduler or a catch-up): the pass is synchronous, so the marker
-- set before the first mutation and cleared on return makes a day settle exactly once.
--
-- R8 rent routing: after each settled day the pass calls `CitySystem.settleBlockRent(day)` (pcall'd,
-- never fatal). It is idempotent per day, so a scoped replay of an already-routed day changes
-- nothing; the consequence — a returning player's own rent for an already-routed day is not
-- re-routed — is documented and costs him nothing but a landlord exemption no one else can claim.
--
-- Settlement digest (§11 / LTY-16): `digestForPlayer` reads each business's PERSISTED ledger line,
-- so the digest is derived, never a second copy of the money. It is pushed on join through the
-- `SettlementDigest` RemoteEvent (`{lastSettledDay, cash, days, settlements, totalNet, streaks}`),
-- fired on every join (nothing replayed included: §11 "every join shows yesterday's summary"),
-- again when a background continuation finishes, and — round-06 — to every affected online owner
-- right after a settlement writes a day. That last push is what makes the HUD streak chip move
-- while a player is standing in the city: before it, a settlement changed the streak in the profile
-- and told nobody, so the chip showed whatever the client had guessed.
-- The client binds both that remote and the CitySync `streaks` map; this module only sends.
--
-- LTY-28 settlement toast: a live 06:00 pass now also fires `SettlementToast` to every affected
-- online owner — the juice card the client draws (`{day, net, lines, cash, juice}`). It is not a
-- second digest: the join summary stays `SettlementDigest` (§11), and the toast exists because a
-- player standing in the city at 06:00 has no join to hang the summary on. `lines` are the SAME
-- persisted ledger lines the digest renders (SettlementLogic.digestFor over the owner's sources),
-- so the card can never quote a number the ledger does not contain, and `juice` is the §5 master
-- toggle (default true) the client layer obeys.
--
-- Not here yet (M2): MemoryStore/cross-server single-authority settlement.
--
-- Permit chain (R4/ADR-006): a settlement writes each business's `streak` / `decliningDays`
-- (SettlementLogic.settleBusiness) and then advances the chain of every owner whose gating business
-- has earned it (`advancePermits`, same pure rule as BusinessSystem's PermitClaimRequest). The
-- ledger therefore stays the single source of truth for the gate, this file the single source of
-- truth for the net line, and an offline player still comes back to the permits they earned (R16).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local Net = require(Game:WaitForChild("Net"))
local CityLogic = require(Game:WaitForChild("CityLogic"))
local Catalog = require(Game:WaitForChild("Catalog"))
local ClockLogic = require(Game:WaitForChild("ClockLogic"))
local MarketLogic = require(Game:WaitForChild("MarketLogic"))
local BusinessLogic = require(Game:WaitForChild("BusinessLogic"))
local SettlementLogic = require(Game:WaitForChild("SettlementLogic"))
-- ROUND-06: the `streaks` half of the digest payload, built by the same pure view-model function the
-- client reads it with (ManageViewModel.streakEntryForRecord), so the wire and the chip cannot drift.
local ManageViewModel = require(Game:WaitForChild("ManageViewModel"))
-- LTY-28: the §5 master juice toggle read (default true) that rides on the toast payload.
local JuicePlan = require(Game:WaitForChild("JuicePlan"))

local DataSystem = require(script.Parent.DataSystem)
local CityStore = require(script.Parent.CityStore)

type ProfileData = DataSystem.ProfileData
type Archetype = Catalog.Archetype
type CityEntry = CityStore.BusinessEntry

-- Bound on the offline replay: more missed days than this collapse to the most recent window
-- (the pure rule lives in SettlementLogic.catchUpWindow, so a spec can prove the window).
local MAX_CATCH_UP_DAYS = SettlementLogic.CATCH_UP_MAX_DAYS
-- ADR-002 frame budget: a catch-up settles one day, then yields to the next heartbeat.
local DAYS_PER_HEARTBEAT = 1
-- ADR-002 wall budget: past this the remaining days continue in a background task.
local CATCH_UP_WALL_SECONDS = SettlementLogic.CATCH_UP_WALL_SECONDS
-- Days in the join digest (the ledger ring is its backing store).
local DIGEST_DAYS = SettlementLogic.DIGEST_DAYS
local PROFILE_WAIT_SECONDS = 10
-- A join waits this long for BusinessSystem to index the player's businesses before settling (the
-- two PlayerAdded handlers race; settling before the index lands would silently skip his day).
local INDEX_WAIT_SECONDS = 2
-- Grace before a deferred catch-up continues, so the join itself is never held up.
local BACKGROUND_CONTINUE_SECONDS = 1

export type SettlementReport = {
	-- Game day index that was settled.
	day: number,
	-- Businesses that were settled this pass.
	businesses: number,
	-- Distinct owners credited.
	owners: number,
	-- Owners that hit the R7 surrender this pass.
	insolvent: number,
	-- Owners that ended the day with negative cash but are inside ADR-007's two-settlement window.
	warnings: number,
	-- Businesses that entered the declining state on this settlement (ADR-007 / LTY-12).
	declining: number,
	-- Sum of every settled net (the city's day result).
	totalNet: number,
	-- "city" for a normal pass, "player" for an offline catch-up scoped to one returning player.
	scope: "city" | "player",
	-- true when the day (and, in player scope, that player's day) was already settled: nothing ran.
	alreadySettled: boolean,
}

--- Options for one settlement pass. Nil/empty = the normal whole-city pass.
export type SettleOptions = {
	-- Offline catch-up: settle ONLY this user's businesses (demand is still captured for the whole
	-- city, so his share is measured against the real competition) and credit his profile. Used for
	-- a day the city already settled while he was away.
	onlyUserId: number?,
	-- The profile to credit in scoped mode (his session profile, which catch-up already waited for).
	profile: ProfileData?,
}

--- One returning player's catch-up (LTY-16). `days` is the number of settlements applied to him by
--- this call; `deferred` is what the background continuation still owes.
export type CatchUpReport = {
	ok: boolean,
	-- Deterministic seed of the replayed window (ADR-002). Recorded, never drawn from (see
	-- SettlementLogic.catchUpSeed).
	seed: number,
	-- The true gap between his last settled day and today, and how many of the oldest days the cap
	-- dropped.
	missed: number,
	collapsed: number,
	firstDay: number,
	lastDay: number,
	days: number,
	-- Of `days`, how many were replays scoped to this player (day already settled city-wide).
	scoped: number,
	totalNet: number,
	deferred: number,
	cash: number,
	-- The digest pushed to the client (also returned so QA can assert on it).
	digest: SettlementLogic.Digest,
}

type MarketStatic = {
	pops: { [string]: number },
	bandMixes: { [string]: MarketLogic.BandMix },
	centers: { [string]: { row: number, col: number } },
}

type Prepared = {
	-- Index into the pooled market array (captureFor keys its results by it).
	index: number,
	entry: CityEntry,
	archetype: Archetype,
	stars: number,
}

type DayResult = {
	ok: boolean,
	report: SettlementReport?,
	-- The day (for this player) had already been settled, so nothing ran.
	already: boolean,
	-- true when this pass was scoped to the returning player.
	scoped: boolean,
	error: string?,
}

type SettlementSystemModule = {
	init: () -> (),
	runSettlement: (dayOrPlayer: number | Player, options: SettleOptions?) -> SettlementReport,
	-- LTY-16: replay every day this player missed through `runSettlement`, chunked and budgeted.
	-- Idempotent per (day, user), so a double call (or a QA call racing the join) is safe.
	catchUpPlayer: (player: Player) -> CatchUpReport,
	-- The digest for one player (§11), from his persisted ledger lines.
	digestForPlayer: (player: Player) -> SettlementLogic.Digest?,
	-- The day index the scheduler last settled in this server run (-1 before the first pass).
	lastSettledDay: () -> number,
	-- Bound on the offline replay: more missed days collapse to the most recent window.
	MAX_CATCH_UP_DAYS: number,
	-- R7 warning state: consecutive negative-cash settlements for one user (0, 1, then surrender).
	negativeStreakOf: (userId: number) -> number,
}

-- Negative-settlement counters per owner (R7: two in a row and the assets are surrendered).
local negativeStreaks: { [number]: number } = {}
-- Last day index the loop settled, so a re-entrant timer can never double-settle a day.
local lastSettledDay = -1
-- day -> true once ANY pass settled that day city-wide. A day in here is never re-settled city-wide
-- (that would double-charge every business on it); a returning player gets a scoped replay instead.
local citySettledDays: { [number]: boolean } = {}
-- day -> userId -> true once that user's businesses were settled for that day (city-wide pass or
-- scoped replay). The per-user half of the idempotency rule above.
local settledFor: { [number]: { [number]: boolean } } = {}
-- LTY-22: the IN-FLIGHT half of "a day settles exactly once". `citySettledDays` / `settledFor` are
-- written at the END of a pass, so they cannot stop a second trigger that starts while the first is
-- still running (QA `Settlement.run {}` racing the 06:00 scheduler, or two catch-ups for one day).
-- The key is set before the first mutation and cleared when the pass returns; the pass contains no
-- `task.wait`, so set-then-write is atomic with respect to any other trigger.
local settling: { [string]: boolean } = {}
local staticCache: MarketStatic? = nil
local digestRemote: RemoteEvent? = nil
-- LTY-28: the settlement toast (see the header). Fired next to `SettlementDigest`.
local toastRemote: RemoteEvent? = nil
local inited = false

--- ROUND-06 forward declaration: the settlement pass below pushes a fresh digest to each affected
--- owner, and `deliverDigest` is defined further down (it needs buildDigest, which needs the
--- profile readers). Declared here so the pass can call it without moving either function.
local deliverDigest: (player: Player, data: ProfileData) -> SettlementLogic.Digest

--- LTY-28 forward declaration: the toast payload is built from the same digest sources the §11
--- summary uses, and both live further down (they need the profile readers).
local toastForOwner: (player: Player, data: ProfileData, day: number) -> ()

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

--- Restore the starter package (ADR-012 / R7) while keeping everything the player EARNED that is
--- not a business asset. ADR-007's surrender is a financial reset, not a wipe: cosmetics, equipped
--- items, settings, flags and the settlement marker all survive (LTY-13-AC1).
--- Waived: slabs, businesses, cash and permits (back to slot 1).
local function resetProfile(data: ProfileData, starterCash: number, starterPermits: number): ()
	local fresh = DataSystem.template()
	data.version = fresh.version
	data.cash = starterCash
	data.slabs = fresh.slabs
	data.businesses = fresh.businesses
	data.permits = starterPermits
	-- `ownedCosmetics`, `equipped`, `flags`, `settings`, `forceAuctions`, `redeemedCodes` and
	-- `lastSettledDay` are deliberately left untouched: the player keeps what they bought, their
	-- tutorial state, their single-use code history and their forced-auction cooldowns. Resetting
	-- the cooldowns would make bankruptcy a way to launder them (R9).
end

--- Destroy the drawn building models of a surrendered player (cosmetic). Wrapped: a missing
--- BuildingSystem (or a half-destroyed city) must never block the financial reset below.
local function clearBuildingModels(slabs: { string }): ()
	local sibling = script.Parent:FindFirstChild("BuildingsSystem")
	if sibling == nil or not sibling:IsA("ModuleScript") then
		return
	end
	local loaded, module = pcall(require, sibling :: ModuleScript)
	if not loaded or type(module) ~= "table" then
		return
	end
	local remove = (module :: { [string]: unknown }).removeBusiness
	if type(remove) ~= "function" then
		return
	end
	local remover = remove :: (slabId: string) -> boolean
	for _, slabId in slabs do
		pcall(remover, slabId)
	end
end

--- Fire a §12 custom analytics event when AnalyticsSystem is present. Never fatal: analytics must
--- not be the reason a settlement (or a surrender) fails.
local function analyticsCustom(player: Player, event: string, value: number?): ()
	local sibling = script.Parent:FindFirstChild("AnalyticsSystem")
	if sibling == nil or not sibling:IsA("ModuleScript") then
		return
	end
	local loaded, module = pcall(require, sibling :: ModuleScript)
	if not loaded or type(module) ~= "table" then
		return
	end
	local send = (module :: { [string]: unknown }).custom
	if type(send) ~= "function" then
		return
	end
	pcall(send :: (Player, string, number?) -> boolean, player, event, value)
end

--- §12 funnel step, fired through AnalyticsSystem when present. pcall'd like analyticsCustom.
local function analyticsFunnel(player: Player, step: string): ()
	local sibling = script.Parent:FindFirstChild("AnalyticsSystem")
	if sibling == nil or not sibling:IsA("ModuleScript") then
		return
	end
	local loaded, module = pcall(require, sibling :: ModuleScript)
	if not loaded or type(module) ~= "table" then
		return
	end
	local send = (module :: { [string]: unknown }).funnel
	if type(send) ~= "function" then
		return
	end
	pcall(send :: (Player, string) -> boolean, player, step)
end

--- Advance the permit chain one rung for a loaded profile (R4 / ADR-006). The business standing on
--- slot `permits` gates slot `permits + 1`: once its streak reaches 3 profitable settlements the
--- slot is unlocked. Same pure judgement as BusinessSystem's PermitClaimRequest, so a claim and a
--- settlement can never disagree — whichever runs first wins and the other finds nothing to do.
---
--- One rung per settlement on purpose: the next rung needs its own 3 profitable days anyway. The
--- server-side advance is what makes the ladder work offline (R16) and without a client claim UI.
local function advancePermits(player: Player, data: ProfileData): boolean
	local gating = data.businesses[data.permits]
	if gating == nil then
		return false
	end
	local result = BusinessLogic.claimPermit({
		permits = data.permits,
		slot = data.permits + 1,
		streak = gating.streak,
		slabId = gating.slabId,
	})
	if not result.ok then
		return false
	end
	data.permits = result.permits
	print(
		`[SettlementSystem] {player.Name} unlocked permit slot {result.permits} `
			.. `(business {gating.slabId} streak {gating.streak}/{result.required}, ADR-006)`
	)
	if result.permits == 2 then
		analyticsFunnel(player, "PermitUnlocked2")
	end
	return true
end

--- ADR-012's starter-slab entitlement: after a surrender the player owns a free slab in ★1 (Docks)
--- land again. This is not a handout to a working empire — it is the difference between "restart
--- with 500 cash and no land" and ADR-012's "no acquisition cost can sink the first business".
--- Deterministic: block order, then slab order inside the block; nil when the ★1 blocks are full.
local function grantStarterSlab(player: Player, data: ProfileData): string?
	for _, blockId in CityLogic.allBlockIds() do
		if CityLogic.isParkBlock(blockId) then
			continue
		end
		if CityLogic.blockStars(blockId) > SettlementLogic.STARTER_SLAB_STARS then
			continue
		end
		for _, slabId in CityLogic.slabsOfBlock(blockId) do
			if CityStore.ownerOf(slabId) == nil and data.slabs[slabId] ~= true then
				if CityStore.claimSlab(slabId, player.UserId) then
					data.slabs[slabId] = true
					return slabId
				end
			end
		end
	end
	return nil
end

--- The R7 forced-loss event: relist slabs, clear businesses + their models, restart with the
--- starter package (ADR-012: cash 500, permit slot 1, a free ★1 slab entitlement).
local function surrender(player: Player, data: ProfileData): ()
	local slabs: { string } = {}
	for slabId in data.slabs do
		table.insert(slabs, slabId)
	end
	local businessCount = #data.businesses

	local outcome = SettlementLogic.surrenderValue({ slabs = #slabs, businesses = businessCount })
	-- Cosmetic first: the models are keyed by slab id, so they must go while the ids are known.
	clearBuildingModels(slabs)
	CityStore.clearPlayer(player.UserId, slabs)
	resetProfile(data, outcome.cash, outcome.permits)
	local starterSlab = grantStarterSlab(player, data)
	negativeStreaks[player.UserId] = 0

	analyticsCustom(player, "Insolvency", 1)
	print(
		`[SettlementSystem] {player.Name} surrendered {#slabs} slabs and {businessCount} businesses `
			.. `(R7) - restart cash {outcome.cash}, permits {outcome.permits}, `
			.. `starter slab ★{outcome.starterSlabStars} = {if starterSlab ~= nil
				then starterSlab
				else "none free"}`
	)
end

--- Does his profile's business index match the live city index? Until it does, settling would skip
--- his shops and advance his marker anyway — the exact bug that loses an offline day on join.
local function fullyIndexed(data: ProfileData): boolean
	for _, record in data.businesses do
		if CityStore.businessAt(record.slabId) ~= record then
			return false
		end
	end
	return true
end

--- Record that `userId`'s businesses were settled for `day` (the per-user half of idempotency).
local function markSettledFor(day: number, userId: number): ()
	local users = settledFor[day]
	if users == nil then
		users = {}
		settledFor[day] = users
		-- Prune: only the catch-up window can ever be replayed, so older marks are dead weight.
		for oldDay in settledFor do
			if oldDay < day - MAX_CATCH_UP_DAYS then
				settledFor[oldDay] = nil
			end
		end
	end
	users[userId] = true
end

--- Was this user's day already settled in this server run (city-wide pass or scoped replay)?
local function wasSettledFor(day: number, userId: number): boolean
	local users = settledFor[day]
	if users == nil then
		return false
	end
	return users[userId] == true
end

--- Stamp a settled day on the loaded profiles it actually settled, so a later join never tries to
--- replay it (`profile.lastSettledDay` is the per-player catch-up marker, GAME_SPEC §4). A player
--- whose businesses were NOT indexed for the pass keeps his marker where it is: his own catch-up
--- then replays the day for him instead of silently losing it.
local function stampSettledDay(day: number, onlyUserId: number?): ()
	for _, player in Players:GetPlayers() do
		if onlyUserId ~= nil and player.UserId ~= onlyUserId then
			continue
		end
		local data = DataSystem.get(player)
		if data == nil then
			continue
		end
		if onlyUserId == nil and not fullyIndexed(data) then
			continue
		end
		if data.lastSettledDay < day then
			data.lastSettledDay = day
		end
	end
end

--- R8 / LTY-14: hand the settled day's rent to CitySystem (pcall'd: a missing or broken sibling
--- must never lose a settlement). It is idempotent per day, so a scoped replay of a day the city
--- already routed changes nothing.
local function routeRent(day: number): ()
	local sibling = script.Parent:FindFirstChild("CitySystem")
	if sibling == nil or not sibling:IsA("ModuleScript") then
		return
	end
	local loaded, module = pcall(require, sibling :: ModuleScript)
	if not loaded or type(module) ~= "table" then
		return
	end
	local settle = (module :: { [string]: unknown }).settleBlockRent
	if type(settle) ~= "function" then
		return
	end
	local ran, err = pcall(settle :: (number) -> unknown, day)
	if not ran then
		warn(`[SettlementSystem] rent routing for day {day} failed: {err}`)
	end
end

--- A report for a pass that did nothing because the day (or the player's day) was already settled.
local function alreadySettledReport(day: number, scope: "city" | "player"): SettlementReport
	return {
		day = day,
		businesses = 0,
		owners = 0,
		insolvent = 0,
		warnings = 0,
		declining = 0,
		totalNet = 0,
		scope = scope,
		alreadySettled = true,
	}
end

--- Settle one game day. `dayOrPlayer` accepts a day index (scheduler, catch-up) or a Player
--- (QACommands.forceSettlement, which settles the current day). `options` scopes the pass to one
--- returning player for the offline catch-up (LTY-16): demand is still captured for the WHOLE city,
--- so his share is measured against the real competition, but only his records are written and only
--- his cash is credited. Without options this is the normal whole-city pass.
---
--- Idempotent per day (and, in player scope, per player-day): a repeat call returns
--- `alreadySettled = true` and changes nothing, so the scheduler, a join catch-up and a QA call can
--- race safely.
local function runSettlement(
	dayOrPlayer: number | Player,
	options: SettleOptions?
): SettlementReport
	local day: number
	if type(dayOrPlayer) == "number" then
		day = dayOrPlayer
	else
		day = ClockLogic.dayIndexAt(nowSeconds())
	end

	local onlyUserId: number? = nil
	local providedProfile: ProfileData? = nil
	if options ~= nil then
		onlyUserId = options.onlyUserId
		providedProfile = options.profile
	end
	local scope: "city" | "player" = if onlyUserId ~= nil then "player" else "city"

	if onlyUserId ~= nil and wasSettledFor(day, onlyUserId) then
		return alreadySettledReport(day, scope)
	end
	if onlyUserId == nil and citySettledDays[day] == true then
		return alreadySettledReport(day, scope)
	end

	-- LTY-22 (d): duplicate settlement triggers are idempotent per day index, including the one case
	-- the settled-markers cannot see — a second trigger arriving while this pass is still running.
	-- One console line names the day, so a playtest can prove the duplicate was refused.
	local key = if onlyUserId ~= nil then `player:{day}:{onlyUserId}` else `city:{day}`
	if settling[key] == true then
		print(
			`[SettlementSystem] day {day} is already settling - duplicate trigger ignored `
				.. `(idempotent per day index)`
		)
		return alreadySettledReport(day, scope)
	end
	settling[key] = true

	local static = marketStatic()
	local entries = CityStore.allBusinesses()
	local now = os.time()

	-- 1. market view of the whole city (pooled demand), settle list scoped when asked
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

		local decline = SettlementLogic.decliningFactor(record.decliningDays)

		table.insert(market, {
			index = #market + 1,
			commodity = archetype.commodity,
			window = archetype.window,
			suggestedPrice = archetype.suggestedPrice,
			priceMult = record.priceMult,
			-- ADR-007's two consequences of the declining state, both on the SAME compounding
			-- curve: the quality score decays (demand share) and the business serves fewer units
			-- (traffic). `effectiveQuality` is the pure decay of the tier's score.
			qualityBonus = SettlementLogic.effectiveQuality(
				qualityBonus(record.quality),
				record.decliningDays
			),
			staff = record.staff,
			staffSlots = archetype.staffSlots,
			stockCap = archetype.stockCap,
			blockRow = row,
			blockCol = col,
			stars = stars,
			campaignActive = record.campaignUntil > now,
			decliningFactor = decline,
			-- Round-05: the archetype's own price sensitivity (Catalog.priceElasticity), so one shop in
			-- the city can be price-led without touching the commodity family's band entry for the rest.
			priceElasticity = archetype.priceElasticity,
		})
		table.insert(prepared, {
			index = #market,
			entry = entry,
			archetype = archetype,
			stars = stars,
		})
	end

	-- Scoped replay: the market still contains the whole city (so demand is split realistically),
	-- but only the returning player's businesses are settled and written.
	if onlyUserId ~= nil then
		local mine: { Prepared } = {}
		for _, item in prepared do
			if item.entry.ownerUserId == onlyUserId then
				table.insert(mine, item)
			end
		end
		prepared = mine
	end

	-- 2. one pooled capture pass for the whole city
	local captures = MarketLogic.captureFor(market, static.pops, static.bandMixes, static.centers)

	-- 3. per-business settlement, written straight back into the shared record
	local netsByOwner: { [number]: { number } } = {}
	local ownerOrder: { number } = {}
	local decliningEntries: { [number]: number } = {}
	local decliningCount = 0
	local totalNet = 0
	for _, item in prepared do
		local captured = captures[item.index]
		if captured == nil then
			continue
		end
		local record = item.entry.record
		local archetype = item.archetype
		local wasDeclining = SettlementLogic.isDeclining(record.decliningDays)
		-- Auto-stock (record.stockAuto, the v1 default): buy exactly what sold, capped by the
		-- archetype's daily stock cap. Manual ordering is v2 — the record already carries the flag.
		local stockUnits = math.min(captured.unitsSold, archetype.stockCap)
		-- Per-instance economics (ADR-002): the record's stamped modifiers, or — for a record written
		-- before this feature — the deterministic derivation from its identity. Both halves are pure
		-- BusinessLogic functions, so the settlement stays replayable bit for bit.
		local economics = BusinessLogic.economicsOf(record)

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
			charm = economics.charm,
			upkeepQuirk = economics.upkeepQuirk,
			ledger = record.ledger,
		})

		record.streak = result.streak
		record.decliningDays = result.decliningDays
		record.ledger = result.ledger

		-- ADR-007 / LTY-12: a losing business is NEVER removed from the city. Entering the declining
		-- state is counted once — on the settlement that crosses the 3-loss threshold — not on every
		-- further loss day.
		if result.declining and not wasDeclining then
			decliningCount += 1
			decliningEntries[item.entry.ownerUserId] = (
				decliningEntries[item.entry.ownerUserId] or 0
			) + 1
		end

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
	local warningCount = 0
	for _, userId in ownerOrder do
		local player = Players:GetPlayerByUserId(userId)
		local data: ProfileData? = nil
		if providedProfile ~= nil and userId == onlyUserId then
			data = providedProfile
		elseif player ~= nil then
			data = DataSystem.get(player)
		end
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
		elseif cashResult.negativeStreak > 0 then
			-- ADR-007 window: one negative settlement is the warning, the second is the surrender.
			warningCount += 1
			print(
				`[SettlementSystem] {player.Name} insolvency warning `
					.. `{cashResult.negativeStreak}/{SettlementLogic.INSOLVENCY_CONSECUTIVE} `
					.. `(cash {cashResult.cash})`
			)
		end
		local entered = decliningEntries[userId]
		if entered ~= nil and entered > 0 then
			analyticsCustom(player, "DecliningEntered", entered)
		end

		-- R4/ADR-006: the chain advances on the settlement that earned it (and not after a
		-- surrender in this same pass, where there is no business left to gate the next slot).
		advancePermits(player, data)
	end

	-- 5. bookkeeping: this day (and every owner it settled) can never be settled again, and rent goes
	-- where the block's lease says it goes.
	if onlyUserId ~= nil then
		markSettledFor(day, onlyUserId)
		stampSettledDay(day, onlyUserId)
	else
		citySettledDays[day] = true
		for oldDay in citySettledDays do
			if oldDay < day - MAX_CATCH_UP_DAYS then
				citySettledDays[oldDay] = nil
			end
		end
		for _, userId in ownerOrder do
			markSettledFor(day, userId)
		end
		stampSettledDay(day, nil)
		lastSettledDay = math.max(lastSettledDay, day)
	end

	-- R8 / LTY-14: route the rent this day charged (after the ledger lines exist, per the contract).
	if #prepared > 0 then
		routeRent(day)
	end

	-- ROUND-06: a settlement is the ONLY thing that writes a streak, so without this push the HUD
	-- chips would keep rendering whatever the client guessed at join time. One digest per affected
	-- online owner, carrying the fresh `streaks` map and the new cash — fired AFTER the cash and the
	-- permit chain are written, so a player never sees a streak newer than his balance.
	-- Scoped passes skip it: catchUpPlayer delivers its own digest when the replay ends.
	if onlyUserId == nil then
		for _, userId in ownerOrder do
			local owner = Players:GetPlayerByUserId(userId)
			if owner == nil then
				continue
			end
			local ownerData = DataSystem.get(owner)
			if ownerData ~= nil then
				deliverDigest(owner, ownerData)
				-- LTY-28: the juice card for the day that just landed (same ledger lines).
				toastForOwner(owner, ownerData, day)
			end
		end
	end

	settling[key] = nil

	return {
		day = day,
		businesses = #prepared,
		owners = #ownerOrder,
		insolvent = insolventCount,
		warnings = warningCount,
		declining = decliningCount,
		totalNet = totalNet,
		scope = scope,
		alreadySettled = false,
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

--- Wait (bounded) until BusinessSystem has indexed this player's businesses into the city registry.
--- Both modules start on PlayerAdded, so a catch-up that runs first would settle a city that does
--- not contain his shops yet and then advance his marker past that day.
local function awaitBusinessIndex(data: ProfileData): boolean
	local deadline = os.clock() + INDEX_WAIT_SECONDS
	while true do
		local pending = 0
		for _, record in data.businesses do
			if
				data.slabs[record.slabId] == true
				and CityStore.businessAt(record.slabId) ~= record
			then
				pending += 1
			end
		end
		if pending == 0 then
			return true
		end
		if os.clock() >= deadline then
			return false
		end
		task.wait(0.05)
	end
end

--- Has this day already been settled for the city — by this run's scheduler, or by an earlier run
--- (a server restart mid-day)? A loaded profile whose marker reached the day is the evidence: if
--- anyone already has it, a second city-wide pass would charge HIS businesses twice.
local function cityAlreadySettled(day: number): boolean
	if citySettledDays[day] == true then
		return true
	end
	for _, player in Players:GetPlayers() do
		local data = DataSystem.get(player)
		if data ~= nil and data.lastSettledDay >= day then
			return true
		end
	end
	return false
end

--- One missed day for one returning player: the city-wide pass when nobody settled the day yet, else
--- a player-scoped replay of the same maths. Never a second charge for anyone else.
local function settleCatchUpDay(day: number, player: Player, data: ProfileData): DayResult
	if cityAlreadySettled(day) then
		if wasSettledFor(day, player.UserId) then
			return { ok = true, already = true, scoped = true }
		end
		local ran, result =
			pcall(runSettlement, day, { onlyUserId = player.UserId, profile = data })
		if not ran then
			return { ok = false, already = false, scoped = true, error = tostring(result) }
		end
		return {
			ok = true,
			already = (result :: SettlementReport).alreadySettled,
			scoped = true,
			report = result :: SettlementReport,
		}
	end

	local ran, result = pcall(runSettlement, day)
	if not ran then
		return { ok = false, already = false, scoped = false, error = tostring(result) }
	end
	return {
		ok = true,
		already = (result :: SettlementReport).alreadySettled,
		scoped = false,
		report = result :: SettlementReport,
	}
end

type Tally = {
	applied: number,
	scoped: number,
	totalNet: number,
}

--- Apply `days` for one player, one day per heartbeat. Returns the index of the first day the wall
--- budget did not allow (so the caller can hand the rest to a background continuation).
local function applyDays(
	player: Player,
	data: ProfileData,
	days: { number },
	startedAt: number,
	tally: Tally
): number
	local seen = 0
	for _, chunk in SettlementLogic.chunkDays(days, DAYS_PER_HEARTBEAT) do
		for _, day in chunk do
			seen += 1
			local result = settleCatchUpDay(day, player, data)
			if not result.ok then
				warn(
					`[SettlementSystem] catch-up of day {day} for {player.Name} failed: `
						.. `{result.error}`
				)
				return seen
			end
			if not result.already then
				tally.applied += 1
				if result.scoped then
					tally.scoped += 1
				end
				if result.report ~= nil then
					tally.totalNet =
						SettlementLogic.quantize(tally.totalNet + result.report.totalNet)
				end
			end
			if data.lastSettledDay < day then
				data.lastSettledDay = day
			end
		end
		if
			seen < #days
			and SettlementLogic.catchUpExhausted(os.clock() - startedAt, CATCH_UP_WALL_SECONDS)
		then
			return seen + 1
		end
		-- ADR-002: yield the frame after each chunk instead of settling a long absence in one tick.
		task.wait()
	end
	return #days + 1
end

--- The digest sources of one profile: its own business records (the ledger rings are persisted
--- with the profile, so the digest survives a restart and is never a second copy of the money).
local function digestSources(data: ProfileData): { SettlementLogic.DigestSource }
	local sources: { SettlementLogic.DigestSource } = {}
	for _, record in data.businesses do
		-- Per-instance economics: the digest line states the adjustment this business trades with, so a
		-- net the raw catalogue arithmetic cannot reproduce is never left unexplained.
		local economics = BusinessLogic.economicsOf(record)
		table.insert(sources, {
			slabId = record.slabId,
			archetype = record.archetype,
			ledger = record.ledger,
			streak = record.streak,
			decliningDays = record.decliningDays,
			charm = economics.charm,
			upkeepQuirk = economics.upkeepQuirk,
		})
	end
	return sources
end

--- Build one profile's digest from its persisted ledger lines (newest `DIGEST_DAYS` settled days).
local function buildDigest(data: ProfileData): SettlementLogic.Digest
	local sources = digestSources(data)
	return SettlementLogic.digestFor(
		SettlementLogic.recentLedgerDays(sources, DIGEST_DAYS),
		sources
	)
end

--- ROUND-06: this profile's streak truth, slab id -> StreakEntry. Built record by record because
--- Luau array types are invariant on their element type (a `{BusinessRecord}` cannot flow into an
--- array- or dictionary-shaped helper without an adapter that duplicates the healing rule).
local function streaksFor(data: ProfileData): { [string]: ManageViewModel.StreakEntry }
	local streaks: { [string]: ManageViewModel.StreakEntry } = {}
	for _, record in data.businesses do
		streaks[record.slabId] = ManageViewModel.streakEntryForRecord(record)
	end
	return streaks
end

--- Push the digest to the client (§11: every join shows it, catch-up or not) and print one line of
--- evidence for a playtest log.
function deliverDigest(player: Player, data: ProfileData): SettlementLogic.Digest
	local digest = buildDigest(data)
	local event = digestRemote
	if event ~= nil then
		event:FireClient(player, {
			lastSettledDay = data.lastSettledDay,
			cash = data.cash,
			days = digest.days,
			settlements = digest.settlements,
			totalNet = digest.totalNet,
			-- ROUND-06: the streak truth the HUD chip renders. Derived from the persisted ledger on
			-- this send, like every other field of this payload.
			streaks = streaksFor(data),
		})
	end
	print(
		`[SettlementSystem] digest for {player.Name}: {digest.settlements} settlement line(s) over `
			.. `{#digest.days} day(s), net {digest.totalNet}`
	)
	return digest
end

--- LTY-28: the settlement toast for one owner and one just-settled day. Built through
--- `SettlementLogic.digestFor` so the card, the §11 digest and the Manage panel read ONE set of
--- numbers; `juice` carries §5's master toggle (absence is default-on, see JuicePlan).
function toastForOwner(player: Player, data: ProfileData, day: number): ()
	local event = toastRemote
	if event == nil then
		return
	end
	local digest = SettlementLogic.digestFor({ day }, digestSources(data))
	local settled = digest.days[1]
	if settled == nil then
		-- Nothing of this player's was settled that day (a late joiner): no card, no invented numbers.
		return
	end
	event:FireClient(player, {
		day = day,
		net = settled.net,
		profitable = settled.profitable,
		lines = settled.lines,
		cash = data.cash,
		juice = JuicePlan.juiceEnabled(data.settings),
	})
end

--- The join catch-up (LTY-16 / ADR-002): replay every day this player missed through the SAME
--- `runSettlement` path a live 06:00 settlement uses. Deterministic, chunked one day per heartbeat,
--- and bounded twice: `CATCH_UP_MAX_DAYS` days at most, and `CATCH_UP_WALL_SECONDS` of wall clock
--- before the rest continues in a background task (still one day per heartbeat). Always ends by
--- pushing the digest, so the join shows what happened while he was away.
---
--- Per-day choice: a day the city has NOT settled yet is settled city-wide (that pass includes this
--- player, whose businesses are indexed by now); a day the city already settled while he was away
--- is replayed for him alone, so he is paid for it without re-charging anyone else.
local function catchUpPlayer(player: Player): CatchUpReport
	local report: CatchUpReport = {
		ok = false,
		seed = 0,
		missed = 0,
		collapsed = 0,
		firstDay = 0,
		lastDay = 0,
		days = 0,
		scoped = 0,
		totalNet = 0,
		deferred = 0,
		cash = 0,
		digest = { days = {}, settlements = 0, totalNet = 0 },
	}

	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		return report
	end
	report.ok = true
	report.cash = data.cash

	-- His shops must exist in the city index before a day is settled for him.
	awaitBusinessIndex(data)

	local currentDay = ClockLogic.dayIndexAt(nowSeconds())
	local plan = SettlementLogic.catchUpWindow(data.lastSettledDay, currentDay, MAX_CATCH_UP_DAYS)
	report.seed = SettlementLogic.catchUpSeed(player.UserId, plan.firstDay, plan.lastDay)
	report.missed = plan.missed
	report.collapsed = plan.collapsed
	report.firstDay = plan.firstDay
	report.lastDay = plan.lastDay

	if #plan.days == 0 then
		-- First session, or already settled: nothing to replay, but the digest always goes out.
		if data.lastSettledDay < currentDay then
			data.lastSettledDay = currentDay
		end
		report.digest = deliverDigest(player, data)
		report.cash = data.cash
		return report
	end

	local tally: Tally = { applied = 0, scoped = 0, totalNet = 0 }
	local startedAt = os.clock()
	local nextIndex = applyDays(player, data, plan.days, startedAt, tally)

	if nextIndex <= #plan.days then
		local rest: { number } = {}
		for index = nextIndex, #plan.days do
			table.insert(rest, plan.days[index])
		end
		report.deferred = #rest
		local deferredRest = rest
		task.spawn(function()
			-- ADR-002 wall budget: finish the replay in the background, still one day per heartbeat.
			task.wait(BACKGROUND_CONTINUE_SECONDS)
			if player.Parent == nil then
				-- He left before the continuation: his marker already covers what was settled, so the
				-- rest replays on his next join (nothing is lost, nothing is paid twice).
				return
			end
			local more: Tally = { applied = 0, scoped = 0, totalNet = 0 }
			applyDays(player, data, deferredRest, os.clock(), more)
			if more.applied > 0 then
				print(
					`[SettlementSystem] finished the deferred catch-up for {player.Name}: `
						.. `{more.applied} more settlement day(s)`
				)
			end
			deliverDigest(player, data)
		end)
	end

	report.days = tally.applied
	report.scoped = tally.scoped
	report.totalNet = tally.totalNet

	local digest = deliverDigest(player, data)
	report.digest = digest
	report.cash = data.cash

	print(
		`[SettlementSystem] catch-up for {player.Name}: {report.days}/{#plan.days} day(s) replayed `
			.. `({report.scoped} scoped, seed {report.seed}), net {report.totalNet}, `
			.. `{report.deferred} deferred, cash {report.cash} (ADR-002)`
	)
	return report
end

--- Start the scheduler and the join catch-up. Idempotent.
local function init(): ()
	if inited then
		return
	end
	inited = true

	-- Settlement reads the city registry; load it first (idempotent, CitySystem normally does it).
	CityStore.init()

	digestRemote = Net.remote("SettlementDigest")
	toastRemote = Net.remote("SettlementToast")

	task.spawn(loop)

	local function onPlayerAdded(player: Player)
		task.spawn(catchUpPlayer, player)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	local now = nowSeconds()
	local nextAt = ClockLogic.nextSettlementAt(now)
	print(
		`[SettlementSystem] ready - next settlement (day {ClockLogic.dayIndexAt(nextAt)}) in `
			.. `{ClockLogic.formatCountdown(nextAt - now)} (catch-up + SettlementDigest)`
	)
end

--- The day index the scheduler last settled in this server run (-1 before the first pass). Offline
--- catch-up advances forward from here, so a later chain step can ask "what is already settled?".
local function settledDay(): number
	return lastSettledDay
end

--- ADR-007 warning state for one user: 0 = fine, 1 = one negative settlement (a warning), 2 =
--- surrender happened and the counter was cleared by surrender().
local function negativeStreakOf(userId: number): number
	return negativeStreaks[userId] or 0
end

--- One player's join digest (§11 / LTY-16), read straight from his persisted ledger lines.
local function digestForPlayer(player: Player): SettlementLogic.Digest?
	local data = DataSystem.get(player)
	if data == nil then
		return nil
	end
	return buildDigest(data)
end

local SettlementSystem: SettlementSystemModule = {
	init = init,
	runSettlement = runSettlement,
	catchUpPlayer = catchUpPlayer,
	digestForPlayer = digestForPlayer,
	lastSettledDay = settledDay,
	MAX_CATCH_UP_DAYS = MAX_CATCH_UP_DAYS,
	negativeStreakOf = negativeStreakOf,
}

return SettlementSystem
